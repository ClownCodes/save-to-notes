import AppKit
import CoreGraphics
import ScreenCaptureKit
import SaveToNotesKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsStore = SettingsStore()
    private let toolbar = ToolbarController()
    private let selectionOverlay = SelectionOverlayController()
    private let pickerCoordinator = CapturePickerCoordinator()
    private var setupController: SetupWindowController?
    private var behaviorReportController: BehaviorReportWindowController?
    private var sessionReviewController: SessionReviewWindowController?
    private var settings: AppSettings?
    private var captureFilter: SCContentFilter?
    private var sessionStore: SessionStore?
    private var currentSessionURL: URL?
    private var sessionStartedAt: Date?
    private var sessionFinalized = false
    private var isUITestToolbarMode: Bool { CommandLine.arguments.contains("--ui-test-toolbar") }
    private var isUITestOverlayMode: Bool { CommandLine.arguments.contains("--ui-test-overlay") }
    private var isUITestReviewMode: Bool { CommandLine.arguments.contains("--ui-test-review") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        toolbar.onCategory = { [weak self] category in self?.startCapture(category) }
        toolbar.onReport = { [weak self] in self?.showBehaviorReport() }
        toolbar.onFinish = { [weak self] in self?.showSessionReview() }
        if isUITestReviewMode {
            showReviewTestFixture()
        } else if isUITestOverlayMode, let screen = NSScreen.main ?? NSScreen.screens.first {
            selectionOverlay.select(in: screen.visibleFrame, completion: { _ in }, cancellation: {})
        } else if isUITestToolbarMode {
            toolbar.show()
        } else {
            showSettings()
        }
    }

    private func showReviewTestFixture() {
        Task {
            do {
                let root = FileManager.default.temporaryDirectory.appendingPathComponent("SaveToNotesReviewPreview", isDirectory: true)
                try? FileManager.default.removeItem(at: root)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                let store = try SessionStore(outputFolder: root, appVersion: "UI Test")
                for (index, category) in NoteCategory.allCases.enumerated() {
                    let image = NSImage(size: NSSize(width: 1280, height: 720))
                    image.lockFocus()
                    [NSColor.systemBlue, .systemRed, .systemGreen][index].setFill()
                    NSRect(origin: .zero, size: image.size).fill()
                    image.unlockFocus()
                    guard let tiff = image.tiffRepresentation,
                          let bitmap = NSBitmapImageRep(data: tiff),
                          let png = bitmap.representation(using: .png, properties: [:]) else { continue }
                    _ = try await store.save(pngData: png, category: category)
                }
                _ = try await store.updateComment(sequence: 1, comment: "Remember to explain why this is the key step before moving on.")
                let controller = SessionReviewWindowController(records: await store.captureRecords(), sessionURL: await store.sessionURL)
                sessionReviewController = controller
                controller.present()
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        bringActiveWindowToFront()
        return true
    }

    private func bringActiveWindowToFront() {
        if isUITestToolbarMode {
            toolbar.show()
            return
        }
        if let sessionReviewController {
            sessionReviewController.present()
        } else if let behaviorReportController {
            behaviorReportController.present()
        } else if let setupController {
            setupController.bringToFront()
        } else if settings != nil {
            toolbar.show()
        } else {
            showSettings()
        }
    }

    private func buildMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Save to Notes", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        let revealItem = NSMenuItem(title: "Show Current Session in Finder", action: #selector(revealSession), keyEquivalent: "")
        revealItem.target = self
        appMenu.addItem(revealItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Save to Notes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    @objc private func showSettingsAction() { showSettings() }

    private func showSettings() {
        toolbar.hide()
        let controller = SetupWindowController(settingsStore: settingsStore, pickerCoordinator: pickerCoordinator)
        setupController = controller
        controller.begin(existing: settingsStore.load()) { [weak self] newSettings, filter, startedAt in
            guard let self else { return }
            settings = newSettings
            captureFilter = filter
            sessionStartedAt = startedAt
            sessionStore = nil
            currentSessionURL = nil
            sessionFinalized = false
            setupController = nil
            toolbar.setStatus("Ready")
            toolbar.show()
        }
    }

    private func startCapture(_ category: NoteCategory) {
        guard settings != nil else { showSettings(); return }
        guard let captureFilter else { reselectSource(for: category); return }
        toolbar.setEnabled(false)
        toolbar.setStatus("Preparing capture…")
        Task {
            do {
                let frame = CaptureService.sourceFrame(for: captureFilter)
                guard frame.width > 0, frame.height > 0 else {
                    throw CaptureService.SourceUnavailable()
                }
                toolbar.hide()
                selectionOverlay.select(in: frame) { [weak self] selection in
                    guard let self else { return }
                    Task { await self.completeCapture(category: category, filter: captureFilter, selection: selection, overlaySize: frame.size) }
                } cancellation: { [weak self] in
                    self?.toolbar.setStatus("Capture cancelled")
                    self?.toolbar.setEnabled(true)
                    self?.toolbar.show()
                }
            } catch {
                fail(error)
            }
        }
    }

    private func reselectSource(for category: NoteCategory) {
        toolbar.setEnabled(false)
        toolbar.hide()
        pickerCoordinator.onSelection = { [weak self] filter in
            guard let self else { return }
            clearPickerCallbacks()
            captureFilter = filter
            if sessionFinalized {
                sessionStartedAt = Date()
                sessionStore = nil
                currentSessionURL = nil
                sessionFinalized = false
            }
            startCapture(category)
        }
        pickerCoordinator.onCancel = { [weak self] in
            guard let self else { return }
            clearPickerCallbacks()
            toolbar.setStatus("Source selection cancelled")
            toolbar.setEnabled(true)
            toolbar.show()
        }
        pickerCoordinator.onError = { [weak self] error in
            self?.clearPickerCallbacks()
            self?.fail(error)
        }
        pickerCoordinator.present()
    }

    private func clearPickerCallbacks() {
        pickerCoordinator.onSelection = nil
        pickerCoordinator.onCancel = nil
        pickerCoordinator.onError = nil
    }

    private func completeCapture(category: NoteCategory, filter: SCContentFilter, selection: CGRect?, overlaySize: CGSize) async {
        do {
            let data = try await CaptureService.capture(filter: filter, selection: selection, overlaySize: overlaySize)
            let store = try await ensureSessionStore()
            let outcome = try await store.save(pngData: data, category: category)
            switch outcome {
            case .saved(let record):
                toolbar.setStatus("Saved #\(record.sequence) to \(category.title)")
            case .duplicate(let existing):
                toolbar.setStatus("Duplicate skipped (matches #\(existing.sequence))")
            }
            toolbar.setEnabled(true)
            toolbar.show()
        } catch {
            fail(error)
        }
    }

    private func showBehaviorReport() {
        guard behaviorReportController == nil else {
            behaviorReportController?.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = BehaviorReportWindowController()
        behaviorReportController = controller
        toolbar.setEnabled(false)
        toolbar.hide()
        controller.onSave = { [weak self, weak controller] report in
            guard let self, let controller else { return }
            Task { await self.saveBehaviorReport(report, controller: controller) }
        }
        controller.onClose = { [weak self, weak controller] in
            guard let self, let controller, self.behaviorReportController === controller else { return }
            self.behaviorReportController = nil
            self.toolbar.setEnabled(true)
            self.toolbar.show()
        }
        controller.present()
    }

    private func showSessionReview() {
        guard sessionReviewController == nil else {
            sessionReviewController?.present()
            return
        }
        guard !sessionFinalized else { return }
        guard let store = sessionStore else {
            finishWithoutCaptures()
            return
        }
        toolbar.setEnabled(false)
        toolbar.setStatus("Loading session review…")
        Task {
            let records = await store.captureRecords()
            guard !records.isEmpty else {
                finishWithoutCaptures()
                return
            }
            let sessionURL = await store.sessionURL
            let controller = SessionReviewWindowController(records: records, sessionURL: sessionURL)
            sessionReviewController = controller
            controller.onCommentChanged = { [weak self, weak controller] sequence, comment in
                guard let self, let controller else { return }
                Task { await self.saveComment(sequence: sequence, comment: comment, controller: controller) }
            }
            controller.onFinish = { [weak self, weak controller] comments in
                guard let self, let controller else { return }
                Task { await self.finalizeSession(comments: comments, controller: controller) }
            }
            controller.onClose = { [weak self, weak controller] in
                guard let self, let controller, self.sessionReviewController === controller else { return }
                self.sessionReviewController = nil
                self.toolbar.setEnabled(true)
                self.toolbar.show()
            }
            toolbar.hide()
            controller.present()
        }
    }

    private func finishWithoutCaptures() {
        markSessionFinished(status: "Session finished without screenshots")
        toolbar.setEnabled(true)
        toolbar.show()
    }

    private func markSessionFinished(status: String) {
        sessionFinalized = true
        captureFilter = nil
        toolbar.setStatus("\(status). Pick a category to start a new session.")
    }

    private func saveComment(sequence: Int, comment: String, controller: SessionReviewWindowController) async {
        guard let store = sessionStore else { return }
        do {
            try await store.updateComment(sequence: sequence, comment: comment)
            controller.commentSaved(sequence: sequence)
        } catch {
            controller.commentSaveFailed(error.localizedDescription)
        }
    }

    private func finalizeSession(comments: [Int: String], controller: SessionReviewWindowController) async {
        guard let store = sessionStore else {
            controller.showSaveFailure("The active session is no longer available.")
            return
        }
        do {
            for (sequence, comment) in comments.sorted(by: { $0.key < $1.key }) {
                try await store.updateComment(sequence: sequence, comment: comment)
            }
            let pdfURL = try await store.finalizePDF()
            markSessionFinished(status: "Final PDF created with \(comments.count) screenshots")
            controller.finishSaving(pdfURL: pdfURL)
            NSWorkspace.shared.activateFileViewerSelecting([pdfURL])
        } catch {
            controller.showSaveFailure(error.localizedDescription)
        }
    }

    private func saveBehaviorReport(_ report: BehaviorReport, controller: BehaviorReportWindowController) async {
        do {
            let store = try await ensureSessionStore()
            let record = try await store.saveBehaviorReport(report)
            toolbar.setStatus("Saved behavior report #\(record.sequence) locally")
            controller.finishSaving()
        } catch {
            controller.showSaveFailure(error.localizedDescription)
            NSSound.beep()
        }
    }

    private func ensureSessionStore() async throws -> SessionStore {
        if let sessionStore { return sessionStore }
        guard let settings, let sessionStartedAt else {
            throw NSError(domain: "SaveToNotes.Settings", code: 4, userInfo: [NSLocalizedDescriptionKey: "Output settings are missing."])
        }
        let outputURL = settingsStore.resolveOutputURL(from: settings)
        let store = try SessionStore(
            outputFolder: outputURL,
            now: sessionStartedAt,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        )
        sessionStore = store
        currentSessionURL = await store.sessionURL
        return store
    }

    private func fail(_ error: Error) {
        if error is CaptureService.SourceUnavailable { captureFilter = nil }
        toolbar.setStatus(captureFilter == nil ? "Choose a category to select a tutoring view" : "Ready")
        let alert = NSAlert()
        alert.messageText = "Screenshot could not be saved"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        toolbar.setEnabled(true)
        toolbar.show()
    }

    @objc private func revealSession() {
        if let currentSessionURL {
            NSWorkspace.shared.activateFileViewerSelecting([currentSessionURL])
        } else if let settings {
            NSWorkspace.shared.open(settingsStore.resolveOutputURL(from: settings))
        }
    }
}

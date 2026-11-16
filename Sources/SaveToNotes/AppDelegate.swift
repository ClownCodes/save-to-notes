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
    private var settings: AppSettings?
    private var captureFilter: SCContentFilter?
    private var sessionStore: SessionStore?
    private var currentSessionURL: URL?
    private var isUITestToolbarMode: Bool { CommandLine.arguments.contains("--ui-test-toolbar") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        toolbar.onCategory = { [weak self] category in self?.startCapture(category) }
        toolbar.onReport = { [weak self] in self?.showBehaviorReport() }
        if isUITestToolbarMode {
            toolbar.show()
        } else {
            showSettings()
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
        if let behaviorReportController {
            behaviorReportController.present()
        } else if let setupController {
            setupController.bringToFront()
        } else if settings != nil, captureFilter != nil {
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
        controller.begin(existing: settingsStore.load()) { [weak self] newSettings, filter in
            guard let self else { return }
            settings = newSettings
            captureFilter = filter
            sessionStore = nil
            currentSessionURL = nil
            setupController = nil
            toolbar.setStatus("Ready")
            toolbar.show()
        }
    }

    private func startCapture(_ category: NoteCategory) {
        guard settings != nil, let captureFilter else { showSettings(); return }
        toolbar.setEnabled(false)
        toolbar.setStatus("Preparing capture…")
        Task {
            do {
                let frame = CaptureService.sourceFrame(for: captureFilter)
                guard frame.width > 0, frame.height > 0 else {
                    throw NSError(domain: "SaveToNotes.Source", code: 3, userInfo: [NSLocalizedDescriptionKey: "The tutoring view has no visible capture area."])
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

    private func saveBehaviorReport(_ report: BehaviorReport, controller: BehaviorReportWindowController) async {
        do {
            let store = try await ensureSessionStore()
            let record = try await store.saveBehaviorReport(report)
            toolbar.setStatus("Saved behavior report #\(record.sequence) locally")
            controller.finishSaving()
        } catch {
            controller.showSaveFailure(error.localizedDescription)
            toolbar.setStatus("Report not saved", isError: true)
            NSSound.beep()
        }
    }

    private func ensureSessionStore() async throws -> SessionStore {
        if let sessionStore { return sessionStore }
        guard let settings else {
            throw NSError(domain: "SaveToNotes.Settings", code: 4, userInfo: [NSLocalizedDescriptionKey: "Output settings are missing."])
        }
        let outputURL = settingsStore.resolveOutputURL(from: settings)
        let store = try SessionStore(outputFolder: outputURL, appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")
        sessionStore = store
        currentSessionURL = await store.sessionURL
        return store
    }

    private func fail(_ error: Error) {
        toolbar.setStatus("Not saved: \(error.localizedDescription)", isError: true)
        toolbar.setEnabled(true)
        toolbar.show()
        NSSound.beep()
    }

    @objc private func revealSession() {
        if let currentSessionURL {
            NSWorkspace.shared.activateFileViewerSelecting([currentSessionURL])
        } else if let settings {
            NSWorkspace.shared.open(settingsStore.resolveOutputURL(from: settings))
        }
    }
}

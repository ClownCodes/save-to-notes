import AppKit
import ScreenCaptureKit

@MainActor
final class SetupWindowController: NSObject {
    private let settingsStore: SettingsStore
    private let pickerCoordinator: CapturePickerCoordinator
    private let window: NSWindow
    private let sourceLabel = NSTextField(labelWithString: "No tutoring view selected")
    private let folderLabel = NSTextField(labelWithString: "No folder selected")
    private let saveButton = NSButton(title: "Save settings", target: nil, action: nil)
    private var selectedSource: (filter: SCContentFilter, selectedAt: Date)?
    private var outputURL: URL?
    private var completion: ((AppSettings, SCContentFilter, Date) -> Void)?

    init(settingsStore: SettingsStore, pickerCoordinator: CapturePickerCoordinator) {
        self.settingsStore = settingsStore
        self.pickerCoordinator = pickerCoordinator
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 590, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Set Up Save to Notes"
        window.center()
        window.isReleasedWhenClosed = false
        buildContent()
    }

    func begin(existing: AppSettings?, completion: @escaping (AppSettings, SCContentFilter, Date) -> Void) {
        self.completion = completion
        if let existing {
            outputURL = settingsStore.resolveOutputURL(from: existing)
            folderLabel.stringValue = outputURL?.path ?? existing.outputPath
        }
        pickerCoordinator.onSelection = { [weak self] filter in
            guard let self else { return }
            selectedSource = (filter, Date())
            let style = filter.style == .display ? "Display" : "Window"
            sourceLabel.stringValue = "\(style) selected · \(Int(filter.contentRect.width)) × \(Int(filter.contentRect.height)) points"
            sourceLabel.textColor = .systemGreen
            validate()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        pickerCoordinator.onCancel = { [weak self] in
            self?.sourceLabel.stringValue = "Selection cancelled"
            self?.window.makeKeyAndOrderFront(nil)
        }
        pickerCoordinator.onError = { [weak self] error in
            self?.sourceLabel.stringValue = "Picker failed: \(error.localizedDescription)"
            self?.sourceLabel.textColor = .systemRed
            self?.window.makeKeyAndOrderFront(nil)
        }
        validate()
        bringToFront()
    }

    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func buildContent() {
        let heading = NSTextField(labelWithString: "Choose what to capture and where notes are saved")
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        let explanation = NSTextField(wrappingLabelWithString: "Choose the tutoring window or display with Apple's secure system picker. This explicit choice authorizes capture for this app session without requiring Screen Recording permission in System Settings.")
        explanation.textColor = .secondaryLabelColor

        let chooseSourceButton = NSButton(title: "Choose Tutoring View…", target: self, action: #selector(chooseSource))
        let chooseFolderButton = NSButton(title: "Choose Output Folder…", target: self, action: #selector(chooseFolder))
        sourceLabel.textColor = .secondaryLabelColor
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.textColor = .secondaryLabelColor
        saveButton.target = self
        saveButton.action = #selector(save)
        saveButton.keyEquivalent = "\r"

        let sourceStack = NSStackView(views: [chooseSourceButton, sourceLabel])
        sourceStack.orientation = .horizontal
        sourceStack.spacing = 10
        let folderStack = NSStackView(views: [chooseFolderButton, folderLabel])
        folderStack.orientation = .horizontal
        folderStack.spacing = 10
        let sourceRow = labeledRow("Capture source", control: sourceStack)
        let folderRow = labeledRow("Output folder", control: folderStack)

        let stack = NSStackView(views: [heading, explanation, sourceRow, folderRow, saveButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        sourceLabel.widthAnchor.constraint(equalToConstant: 300).isActive = true
        folderLabel.widthAnchor.constraint(equalToConstant: 300).isActive = true
        explanation.widthAnchor.constraint(equalToConstant: 540).isActive = true
        window.contentView = stack
    }

    private func labeledRow(_ label: String, control: NSView) -> NSStackView {
        let field = NSTextField(labelWithString: label)
        field.font = .systemFont(ofSize: 13, weight: .medium)
        field.widthAnchor.constraint(equalToConstant: 100).isActive = true
        let row = NSStackView(views: [field, control])
        row.orientation = .horizontal
        row.spacing = 10
        return row
    }

    @objc private func chooseSource() {
        window.orderOut(nil)
        pickerCoordinator.present()
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose where Save to Notes creates session folders"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            outputURL = url
            folderLabel.stringValue = url.path
            validate()
        }
    }

    @objc private func save() {
        guard let selectedSource, let outputURL else { return }
        do {
            try settingsStore.save(outputURL: outputURL)
            guard let settings = settingsStore.load() else { return }
            window.orderOut(nil)
            completion?(settings, selectedSource.filter, selectedSource.selectedAt)
            completion = nil
        } catch {
            NSApp.presentError(error)
        }
    }

    private func validate() {
        saveButton.isEnabled = selectedSource != nil && outputURL != nil
    }
}

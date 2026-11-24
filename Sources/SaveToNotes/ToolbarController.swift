import AppKit
import SaveToNotesKit

@MainActor
final class ToolbarController: NSObject {
    let panel: NSPanel
    var onCategory: ((NoteCategory) -> Void)?
    var onReport: (() -> Void)?
    var onFinish: (() -> Void)?
    private let statusLabel = NSTextField(labelWithString: "Ready")
    private var categoryButtons: [NSButton] = []
    private let reportButton = NSButton()
    private let finishButton = NSButton()

    override init() {
        panel = NSPanel(
            contentRect: NSRect(x: 240, y: 720, width: 730, height: 60),
            styleMask: [.titled, .utilityWindow, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.title = "Save to Notes"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.standardWindowButton(.closeButton)?.isHidden = false
        panel.standardWindowButton(.closeButton)?.isEnabled = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = false
        panel.standardWindowButton(.miniaturizeButton)?.isEnabled = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        buildContent()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func show() {
        if panel.isMiniaturized {
            panel.deminiaturize(nil)
        }
        positionAtTopCenter()
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }

    func setStatus(_ text: String, isError: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
    }

    func setEnabled(_ enabled: Bool) {
        categoryButtons.forEach { $0.isEnabled = enabled }
        reportButton.isEnabled = enabled
        finishButton.isEnabled = enabled
    }

    private func buildContent() {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 4
        root.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 7, right: 10)

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        for category in NoteCategory.allCases {
            let button = NSButton(title: "\(category.symbol) \(category.title)", target: self, action: #selector(categoryClicked(_:)))
            button.bezelStyle = .rounded
            button.identifier = NSUserInterfaceItemIdentifier(category.rawValue)
            categoryButtons.append(button)
            buttons.addArrangedSubview(button)
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        buttons.addArrangedSubview(spacer)
        reportButton.title = "⚑ Report behavior"
        reportButton.target = self
        reportButton.action = #selector(reportClicked)
        reportButton.bezelStyle = .rounded
        reportButton.contentTintColor = .systemOrange
        buttons.addArrangedSubview(reportButton)
        finishButton.title = "Finish session"
        finishButton.target = self
        finishButton.action = #selector(finishClicked)
        finishButton.bezelStyle = .rounded
        buttons.addArrangedSubview(finishButton)
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        root.addArrangedSubview(buttons)
        buttons.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -20).isActive = true
        spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 16).isActive = true
        root.addArrangedSubview(statusLabel)
        panel.contentView = root
    }

    private func positionAtTopCenter() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visibleFrame = screen.visibleFrame
        let topInset: CGFloat = 12
        let unclampedX = visibleFrame.midX - panel.frame.width / 2
        let x = min(max(unclampedX, visibleFrame.minX), visibleFrame.maxX - panel.frame.width)
        let y = visibleFrame.maxY - panel.frame.height - topInset
        panel.setFrameOrigin(NSPoint(x: floor(x), y: floor(y)))
    }

    @objc private func screenParametersChanged() {
        guard panel.isVisible else { return }
        positionAtTopCenter()
    }

    @objc private func categoryClicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let category = NoteCategory(rawValue: raw) else { return }
        onCategory?(category)
    }

    @objc private func reportClicked() {
        onReport?()
    }

    @objc private func finishClicked() {
        onFinish?()
    }
}

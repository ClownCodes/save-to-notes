import AppKit
import SaveToNotesKit

@MainActor
final class ToolbarController: NSObject {
    let panel: NSPanel
    var onCategory: ((NoteCategory) -> Void)?
    var onReport: (() -> Void)?
    private let statusLabel = NSTextField(labelWithString: "Ready")
    private var categoryButtons: [NSButton] = []
    private let reportButton = NSButton()

    override init() {
        panel = NSPanel(
            contentRect: NSRect(x: 240, y: 720, width: 730, height: 60),
            styleMask: [.titled, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.title = "Save to Notes"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        buildContent()
    }

    func show() { panel.orderFrontRegardless() }
    func hide() { panel.orderOut(nil) }

    func setStatus(_ text: String, isError: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
    }

    func setEnabled(_ enabled: Bool) {
        categoryButtons.forEach { $0.isEnabled = enabled }
        reportButton.isEnabled = enabled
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
        reportButton.title = "⚑ Report behavior"
        reportButton.target = self
        reportButton.action = #selector(reportClicked)
        reportButton.bezelStyle = .rounded
        reportButton.contentTintColor = .systemOrange
        buttons.addArrangedSubview(reportButton)
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        root.addArrangedSubview(buttons)
        root.addArrangedSubview(statusLabel)
        panel.contentView = root
    }

    @objc private func categoryClicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let category = NoteCategory(rawValue: raw) else { return }
        onCategory?(category)
    }

    @objc private func reportClicked() {
        onReport?()
    }
}

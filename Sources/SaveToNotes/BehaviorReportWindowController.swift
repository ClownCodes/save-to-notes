import AppKit
import SaveToNotesKit

@MainActor
final class BehaviorReportWindowController: NSWindowController, NSWindowDelegate {
    var onSave: ((BehaviorReport) -> Void)?
    var onClose: (() -> Void)?

    private var concernButtons: [(BehaviorConcern, NSButton)] = []
    private let urgencyPopup = NSPopUpButton()
    private let personField = NSTextField()
    private let detailsTextView = NSTextView()
    private let actionTextView = NSTextView()
    private let validationLabel = NSTextField(labelWithString: "")
    private let saveButton = NSButton(title: "Save report", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 690),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Report inappropriate behavior"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func showSaveFailure(_ message: String) {
        setFormEnabled(true)
        validationLabel.stringValue = "Not saved: \(message)"
        validationLabel.textColor = .systemRed
    }

    func finishSaving() {
        close()
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    private func buildContent(in window: NSWindow) {
        guard let content = window.contentView else { return }
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(root)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            root.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -18)
        ])

        let intro = NSTextField(wrappingLabelWithString: "Record a concern from this tutoring session. The report stays on this Mac and is not sent automatically.")
        intro.textColor = .secondaryLabelColor
        root.addArrangedSubview(intro)

        root.addArrangedSubview(questionLabel("1. What type of behavior occurred? Select all that apply."))
        let columns = NSStackView()
        columns.orientation = .horizontal
        columns.alignment = .top
        columns.spacing = 26
        let left = checkboxColumn()
        let right = checkboxColumn()
        for (index, concern) in BehaviorConcern.allCases.enumerated() {
            let button = NSButton(checkboxWithTitle: concern.title, target: nil, action: nil)
            concernButtons.append((concern, button))
            (index < 4 ? left : right).addArrangedSubview(button)
        }
        columns.addArrangedSubview(left)
        columns.addArrangedSubview(right)
        root.addArrangedSubview(columns)

        root.addArrangedSubview(questionLabel("2. How urgent is the concern?"))
        urgencyPopup.addItems(withTitles: BehaviorUrgency.allCases.map(\.title))
        urgencyPopup.selectItem(at: 1)
        root.addArrangedSubview(urgencyPopup)

        root.addArrangedSubview(questionLabel("3. Person involved (optional)"))
        personField.placeholderString = "Name, initials, or another local identifier"
        personField.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(personField)
        personField.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        root.addArrangedSubview(questionLabel("4. What happened? Include observable facts. Required."))
        root.addArrangedSubview(textArea(detailsTextView, height: 105))

        root.addArrangedSubview(questionLabel("5. What action has already been taken? (optional)"))
        root.addArrangedSubview(textArea(actionTextView, height: 75))

        let safety = NSTextField(wrappingLabelWithString: "If anyone is in immediate danger, contact the appropriate emergency or safeguarding service now; saving this form does not alert them.")
        safety.font = .systemFont(ofSize: 11)
        safety.textColor = .systemOrange
        root.addArrangedSubview(safety)

        validationLabel.font = .systemFont(ofSize: 11)
        validationLabel.textColor = .systemRed
        root.addArrangedSubview(validationLabel)

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        saveButton.target = self
        saveButton.action = #selector(saveClicked)
        saveButton.keyEquivalent = "\r"
        buttons.addArrangedSubview(cancelButton)
        buttons.addArrangedSubview(saveButton)
        root.addArrangedSubview(buttons)
    }

    private func questionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func checkboxColumn() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }

    private func textArea(_ textView: NSTextView, height: CGFloat) -> NSScrollView {
        textView.frame = NSRect(x: 0, y: 0, width: 574, height: height)
        textView.minSize = NSSize(width: 0, height: height)
        textView.maxSize = NSSize(width: 574, height: 10_000)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.font = .systemFont(ofSize: 13)
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = textView
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 576).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        return scroll
    }

    private func setFormEnabled(_ enabled: Bool) {
        concernButtons.forEach { $0.1.isEnabled = enabled }
        urgencyPopup.isEnabled = enabled
        personField.isEnabled = enabled
        detailsTextView.isEditable = enabled
        actionTextView.isEditable = enabled
        saveButton.isEnabled = enabled
        cancelButton.isEnabled = enabled
    }

    @objc private func saveClicked() {
        let concerns = concernButtons.compactMap { concern, button in button.state == .on ? concern : nil }
        let details = detailsTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !concerns.isEmpty else {
            validationLabel.stringValue = "Choose at least one behavior type."
            return
        }
        guard !details.isEmpty else {
            validationLabel.stringValue = "Describe what happened before saving the report."
            return
        }
        let urgency = BehaviorUrgency.allCases[urgencyPopup.indexOfSelectedItem]
        let report = BehaviorReport(
            concerns: concerns,
            urgency: urgency,
            personInvolved: personField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            details: details,
            actionTaken: actionTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        validationLabel.stringValue = "Saving locally…"
        validationLabel.textColor = .secondaryLabelColor
        setFormEnabled(false)
        onSave?(report)
    }

    @objc private func cancelClicked() {
        close()
    }
}

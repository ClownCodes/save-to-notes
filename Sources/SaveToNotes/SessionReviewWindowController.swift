import AppKit
import SaveToNotesKit

@MainActor
final class SessionReviewWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    var onCommentChanged: ((Int, String) -> Void)?
    var onFinish: (([Int: String]) -> Void)?
    var onClose: (() -> Void)?

    private let records: [CaptureRecord]
    private let sessionURL: URL
    private let statusLabel = NSTextField(labelWithString: "Comments save automatically")
    private let finishButton = NSButton()
    private var textViewsBySequence: [Int: NSTextView] = [:]
    private var isCompleting = false

    init(records: [CaptureRecord], sessionURL: URL) {
        self.records = records
        self.sessionURL = sessionURL
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 650),
            styleMask: [.titled, .utilityWindow, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.title = "Review Session Notes"
        window.isFloatingPanel = true
        window.minSize = NSSize(width: 760, height: 500)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        buildContent()
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        guard let window else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if CommandLine.arguments.contains("--ui-test-review"), let content = window.contentView {
            window.displayIfNeeded()
            content.layoutSubtreeIfNeeded()
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
            content.cacheDisplay(in: content.bounds, to: bitmap)
            if let png = bitmap.representation(using: .png, properties: [:]) {
                try? png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("SaveToNotesReviewPreview.png"), options: .atomic)
            }
        }
    }

    func showSaveFailure(_ message: String) {
        isCompleting = false
        finishButton.isEnabled = true
        statusLabel.stringValue = "PDF not created: \(message)"
        statusLabel.textColor = .systemRed
        NSSound.beep()
    }

    func finishSaving(pdfURL: URL) {
        isCompleting = true
        statusLabel.stringValue = "Created \(pdfURL.lastPathComponent)"
        statusLabel.textColor = .systemGreen
        window?.performClose(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        onClose?()
    }

    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              let sequence = textViewsBySequence.first(where: { $0.value === textView })?.key else { return }
        if textView.string.count > 750 {
            textView.string = String(textView.string.prefix(750))
            NSSound.beep()
        }
        statusLabel.stringValue = "Saving comment for capture #\(sequence)…"
        statusLabel.textColor = .secondaryLabelColor
        onCommentChanged?(sequence, textView.string)
    }

    func commentSaved(sequence: Int) {
        guard !isCompleting else { return }
        statusLabel.stringValue = "Comments saved automatically"
        statusLabel.textColor = .secondaryLabelColor
    }

    func commentSaveFailed(_ message: String) {
        guard !isCompleting else { return }
        statusLabel.stringValue = "Comment not saved: \(message)"
        statusLabel.textColor = .systemRed
    }

    private func buildContent() {
        guard let content = window?.contentView else { return }
        let preferredWidth = content.widthAnchor.constraint(equalToConstant: 820)
        preferredWidth.priority = NSLayoutConstraint.Priority(749)
        let preferredHeight = content.heightAnchor.constraint(equalToConstant: 650)
        preferredHeight.priority = NSLayoutConstraint.Priority(749)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(greaterThanOrEqualToConstant: 760),
            content.heightAnchor.constraint(greaterThanOrEqualToConstant: 500),
            preferredWidth,
            preferredHeight
        ])
        let heading = NSTextField(labelWithString: "Add optional notes to each screenshot")
        heading.font = .systemFont(ofSize: 20, weight: .bold)
        let help = NSTextField(wrappingLabelWithString: "Screenshots are grouped by category. Leave any field empty if no comment is needed, then create the final categorized PDF.")
        help.textColor = .secondaryLabelColor

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let document = FlippedReviewView()
        document.translatesAutoresizingMaskIntoConstraints = false
        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 12
        list.edgeInsets = NSEdgeInsets(top: 8, left: 4, bottom: 12, right: 12)
        list.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(list)
        scroll.documentView = document
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            list.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            list.topAnchor.constraint(equalTo: document.topAnchor),
            list.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])

        for category in NoteCategory.allCases {
            let categoryRecords = records.filter { $0.category == category }.sorted { $0.sequence < $1.sequence }
            guard !categoryRecords.isEmpty else { continue }
            let section = NSTextField(labelWithString: "\(category.symbol) \(category.sectionTitle)")
            section.font = .systemFont(ofSize: 16, weight: .semibold)
            section.textColor = .controlAccentColor
            list.addArrangedSubview(section)
            categoryRecords.forEach {
                let row = makeCaptureRow($0)
                list.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: list.widthAnchor, constant: -16).isActive = true
            }
        }

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 10
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        footer.addArrangedSubview(statusLabel)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footer.addArrangedSubview(spacer)
        let continueButton = NSButton(title: "Continue capturing", target: self, action: #selector(closeReview))
        continueButton.bezelStyle = .rounded
        footer.addArrangedSubview(continueButton)
        finishButton.title = "Finish & Create PDF"
        finishButton.target = self
        finishButton.action = #selector(finishClicked)
        finishButton.bezelStyle = .rounded
        finishButton.keyEquivalent = "\r"
        footer.addArrangedSubview(finishButton)

        [heading, help, scroll, footer].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview($0)
        }
        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            heading.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -18),
            heading.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),

            help.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            help.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            help.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 6),

            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            scroll.topAnchor.constraint(equalTo: help.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

            footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            footer.heightAnchor.constraint(greaterThanOrEqualToConstant: 30)
        ])
    }

    private func makeCaptureRow(_ record: CaptureRecord) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 14
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        row.layer?.cornerRadius = 8
        row.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.05).cgColor
        imageView.layer?.cornerRadius = 5
        imageView.image = NSImage(contentsOf: sessionURL.appendingPathComponent(record.imageFilename))
        row.addArrangedSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 280),
            imageView.heightAnchor.constraint(equalToConstant: 184)
        ])

        let details = NSStackView()
        details.orientation = .vertical
        details.alignment = .leading
        details.spacing = 6
        let label = NSTextField(labelWithString: "Capture #\(record.sequence) · \(record.capturedAt.formatted(date: .abbreviated, time: .shortened))")
        label.font = .systemFont(ofSize: 12, weight: .medium)
        details.addArrangedSubview(label)
        let noteLabel = NSTextField(labelWithString: "Optional notes/comments (750 characters maximum)")
        noteLabel.font = .systemFont(ofSize: 11)
        noteLabel.textColor = .secondaryLabelColor
        details.addArrangedSubview(noteLabel)
        let editorScroll = NSScrollView()
        editorScroll.hasVerticalScroller = true
        editorScroll.borderType = .bezelBorder
        let editor = NSTextView()
        editor.isRichText = false
        editor.allowsUndo = true
        editor.font = .systemFont(ofSize: 12)
        editor.textContainerInset = NSSize(width: 6, height: 6)
        editor.string = record.comment ?? ""
        editor.delegate = self
        editorScroll.documentView = editor
        textViewsBySequence[record.sequence] = editor
        details.addArrangedSubview(editorScroll)
        editorScroll.heightAnchor.constraint(equalToConstant: 102).isActive = true
        row.addArrangedSubview(details)
        details.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
        return row
    }

    @objc private func closeReview() { window?.performClose(nil) }

    @objc private func finishClicked() {
        isCompleting = true
        finishButton.isEnabled = false
        statusLabel.stringValue = "Creating final categorized PDF…"
        statusLabel.textColor = .secondaryLabelColor
        onFinish?(Dictionary(uniqueKeysWithValues: textViewsBySequence.map { ($0.key, $0.value.string) }))
    }
}

private final class FlippedReviewView: NSView {
    override var isFlipped: Bool { true }
}

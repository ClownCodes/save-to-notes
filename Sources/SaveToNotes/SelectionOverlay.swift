import AppKit

@MainActor
final class SelectionOverlayController: NSObject {
    private var window: NSWindow?
    private var completion: ((CGRect?) -> Void)?
    private var cancellation: (() -> Void)?

    func select(in frame: CGRect, completion: @escaping (CGRect?) -> Void, cancellation: @escaping () -> Void) {
        self.completion = completion
        self.cancellation = cancellation
        let view = SelectionView(frame: CGRect(origin: .zero, size: frame.size))
        view.onComplete = { [weak self] selection in self?.finish(selection) }
        view.onCancel = { [weak self] in self?.cancel() }

        let panel = SelectionPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        // Modern macOS can suppress app-owned screen-saver-level panels even
        // when ordered front. Floating is sufficient because the toolbar is
        // hidden while selecting and it remains above normal tutoring windows.
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        panel.ignoresMouseEvents = false
        window = panel
        NSApp.activate(ignoringOtherApps: true)
        // LSUIElement panels can be assigned to the app's previous Space even after
        // activation. Force the overlay onto the current Space, as the floating
        // toolbar does, before making it the keyboard target for Escape.
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(view)
    }

    private func finish(_ selection: CGRect?) {
        window?.orderOut(nil)
        window = nil
        let callback = completion
        completion = nil
        cancellation = nil
        callback?(selection)
    }

    private func cancel() {
        window?.orderOut(nil)
        window = nil
        completion = nil
        let callback = cancellation
        cancellation = nil
        callback?()
    }
}

private final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class SelectionView: NSView {
    var onComplete: ((CGRect?) -> Void)?
    var onCancel: (() -> Void)?
    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?

    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        let rect = selectionRect
        onComplete?((rect.width < 3 || rect.height < 3) ? nil : rect)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.18).setFill()
        bounds.fill()
        let rect = selectionRect
        guard rect.width > 0, rect.height > 0 else {
            let help = "Drag to select · click for entire tutoring view · Esc to cancel"
            help.draw(at: CGPoint(x: 24, y: bounds.height - 42), withAttributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: NSColor.white
            ])
            return
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        NSColor.clear.setFill()
        rect.fill(using: .copy)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.systemBlue.setStroke()
        let border = NSBezierPath(rect: rect)
        border.lineWidth = 2
        border.stroke()
    }

    private var selectionRect: CGRect {
        guard let a = startPoint, let b = currentPoint else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(bounds)
    }
}

import AppKit
import SnapCore
import SwiftUI

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(frame: CGRect, content: NSView) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hasShadow = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        contentView = content
        setFrame(frame, display: false)
    }
}

/// The Frozen Screen on every display, from selecting to editing in place.
final class Overlay {
    /// Takes a Selection and returns the session that edits it. Nil keeps the overlay in selecting.
    var onSelect: (FrozenDisplay, CGRect) -> EditSession? = { _, _ in nil }
    var onCancel: () -> Void = {}
    /// Enter or the copy button.
    var onDone: () -> Void = {}
    var onEscape: () -> Void = {}

    private(set) var views: [OverlayView] = []
    private var panels: [OverlayPanel] = []
    private(set) var session: EditSession?
    private(set) var canvas: CanvasView?

    init(_ displays: [FrozenDisplay]) {
        for display in displays {
            let view = OverlayView(display: display)
            view.overlay = self
            views.append(view)
            panels.append(OverlayPanel(frame: display.frame, content: view))
        }
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        for panel in panels { panel.orderFrontRegardless() }
        let key = panels.first { $0.frame.contains(mouse) } ?? panels.first
        key?.makeKey()
        for (panel, view) in zip(panels, views) {
            panel.makeFirstResponder(view)
            if panel === key { view.hover(view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)) }
        }
    }

    func close() {
        canvas?.endText()
        for panel in panels { panel.orderOut(nil) }
        panels = []
        views = []
    }

    var frames: [CGRect] { views.map(\.display.frame) }

    fileprivate func select(_ rect: CGRect, in view: OverlayView) {
        guard session == nil, rect.width >= 1, rect.height >= 1, let session = onSelect(view.display, rect) else { return }
        self.session = session
        for other in views where other !== view { other.stopSelecting() }
        canvas = view.edit(session, at: rect)
        view.window?.makeKey()
        view.window?.makeFirstResponder(canvas)
    }

    fileprivate func selectScreen() {
        let mouse = NSEvent.mouseLocation
        guard let view = views.first(where: { $0.display.frame.contains(mouse) }) ?? views.first else { return }
        select(view.bounds, in: view)
    }

    func showToast(_ text: String, isError: Bool = false) {
        views.first { $0.isEditing }?.showToast(Toast(text: text, isError: isError))
    }
}

final class OverlayView: NSView {
    let display: FrozenDisplay
    weak var overlay: Overlay?
    private(set) var isEditing = false
    private var isSelecting = true
    private var start: CGPoint?
    private var isDragging = false
    private(set) var highlighted: CGRect?

    private let dim = CAShapeLayer()
    private let border = CAShapeLayer()
    private let sizeLabel = HostView(rootView: SizeLabel(text: ""))
    private var hint: NSView
    private var toolbar: NSView?
    private var toast: NSView?

    init(display: FrozenDisplay) {
        self.display = display
        hint = HostView(rootView: HintBar.selecting)
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))
        wantsLayer = true
        layer?.contents = display.image
        layer?.contentsGravity = .resize
        dim.fillRule = .evenOdd
        dim.fillColor = CGColor(gray: 0, alpha: Style.dim)
        border.fillColor = nil
        for shape in [dim, border] {
            shape.frame = bounds
            shape.actions = ["path": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(shape)
        }
        sizeLabel.isHidden = true
        addSubview(sizeLabel)
        addSubview(hint)
        placeHint()
        cut(nil)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { if isSelecting { addCursorRect(bounds, cursor: .crosshair) } }

    /// Dims everything except `hole`.
    private func cut(_ hole: CGRect?) {
        let path = CGMutablePath()
        path.addRect(bounds)
        if let hole { path.addRect(hole) }
        dim.path = path
    }

    private func placeHint() {
        hint.frame = CGRect(origin: CGPoint(x: bounds.midX - hint.fittingSize.width / 2, y: bounds.maxY - 30 - 44), size: hint.fittingSize)
    }

    // MARK: Selecting

    func hover(_ p: CGPoint) {
        guard isSelecting, start == nil else { return }
        highlighted = display.windows.first { $0.contains(p) }
        cut(highlighted)
        border.path = highlighted.map { CGPath(roundedRect: $0.insetBy(dx: 1.5, dy: 1.5), cornerWidth: min(10, $0.width / 2 - 1.5), cornerHeight: min(10, $0.height / 2 - 1.5), transform: nil) }
        border.strokeColor = .hex(0xF17035)
        border.lineWidth = 3
        showSize(highlighted, at: p)
    }

    private func showSize(_ rect: CGRect?, at p: CGPoint) {
        sizeLabel.isHidden = rect == nil
        guard let rect else { return }
        let pixels = Geometry.pixels(rect, scale: display.scale, image: CGSize(width: display.image.width, height: display.image.height))
        sizeLabel.rootView = SizeLabel(text: "\(Int(pixels.width)) × \(Int(pixels.height))")
        let size = sizeLabel.fittingSize
        var origin = CGPoint(x: p.x + 14, y: p.y + 14)
        if origin.x + size.width > bounds.maxX - 4 { origin.x = p.x - 14 - size.width }
        if origin.y + size.height > bounds.maxY - 4 { origin.y = p.y - 14 - size.height }
        sizeLabel.frame = CGRect(origin: origin, size: size)
    }

    override func mouseEntered(with event: NSEvent) {
        if isSelecting { window?.makeKey() }
    }

    override func mouseExited(with event: NSEvent) {
        guard isSelecting, start == nil else { return }
        highlighted = nil
        border.path = nil
        sizeLabel.isHidden = true
        cut(nil)
    }

    override func mouseMoved(with event: NSEvent) { hover(convert(event.locationInWindow, from: nil)) }

    override func mouseDown(with event: NSEvent) {
        guard isSelecting else { return }
        start = convert(event.locationInWindow, from: nil)
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard isSelecting, let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        if !isDragging && Geometry.isClick(from: start, to: p) { return }
        isDragging = true
        hint.isHidden = true
        let rect = Geometry.rect(from: start, to: p, in: bounds)
        cut(rect)
        border.path = CGPath(rect: rect, transform: nil)
        border.strokeColor = .white
        border.lineWidth = 1
        showSize(rect, at: Geometry.clamp(p, to: bounds))
    }

    override func mouseUp(with event: NSEvent) {
        guard isSelecting, let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        self.start = nil
        if isDragging {
            let rect = Geometry.rect(from: start, to: p, in: bounds)
            if rect.width >= 1, rect.height >= 1 { overlay?.select(rect, in: self) }
        } else if let window = display.windows.first(where: { $0.contains(start) }) {
            overlay?.select(window, in: self)
        }
        if isSelecting {
            hint.isHidden = false
            hover(p)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard start == nil || Int(event.keyCode) == Key.escape else { return }
        switch Int(event.keyCode) {
        case Key.escape: isSelecting ? overlay?.onCancel() : overlay?.onEscape()
        case Key.return, Key.enter: isSelecting ? overlay?.selectScreen() : overlay?.onDone()
        default: break
        }
    }

    func stopSelecting() {
        isSelecting = false
        start = nil
        highlighted = nil
        border.path = nil
        sizeLabel.isHidden = true
        hint.isHidden = true
        cut(nil)
        window?.invalidateCursorRects(for: self)
    }

    // MARK: Editing

    func edit(_ session: EditSession, at rect: CGRect) -> CanvasView {
        stopSelecting()
        isEditing = true
        let hole = CGRect(
            x: rect.minX, y: rect.minY, width: session.imageSize.width / session.scale, height: session.imageSize.height / session.scale
        )
        // Snap to the captured pixels, so annotations land exactly where they are saved.
        let pixels = Geometry.pixels(rect, scale: display.scale, image: CGSize(width: display.image.width, height: display.image.height))
        let frame = CGRect(origin: CGPoint(x: pixels.minX / display.scale, y: pixels.minY / display.scale), size: hole.size)
        cut(frame)

        let canvas = CanvasView(session: session, mode: .inPlace)
        canvas.frame = frame.insetBy(dx: -CanvasView.margin, dy: -CanvasView.margin)
        canvas.onEnter = { [weak self] in self?.overlay?.onDone() }
        canvas.onEscape = { [weak self] in self?.overlay?.onEscape() }
        addSubview(canvas)

        let bar = HostView(rootView: ToolbarView(
            session: session,
            willAct: { [weak canvas] in canvas?.endText() },
            didAct: { [weak canvas] in canvas?.refresh() },
            onCopy: { [weak self] in self?.overlay?.onDone() }
        ))
        addSubview(bar)
        toolbar = bar

        hint.removeFromSuperview()
        hint = HostView(rootView: HintBar.editing)
        addSubview(hint)
        placeHint()
        follow(session, frame: frame)
        return canvas
    }

    /// Keeps the toolbar under the crop as it changes.
    private func follow(_ session: EditSession, frame: CGRect) {
        withObservationTracking {
            let crop = session.crop
            let shown = CGRect(
                x: frame.minX + crop.minX / session.scale, y: frame.minY + crop.minY / session.scale,
                width: crop.width / session.scale, height: crop.height / session.scale
            )
            guard let toolbar else { return }
            let size = toolbar.fittingSize
            toolbar.frame = CGRect(origin: Geometry.toolbarOrigin(size: size, selection: shown, bounds: bounds, gap: 16), size: size)
            hint.isHidden = hint.frame.insetBy(dx: -8, dy: -8).intersects(toolbar.frame) || hint.frame.intersects(shown)
        } onChange: { [weak self, weak session] in
            Task { @MainActor in
                guard let self, let session else { return }
                self.follow(session, frame: frame)
            }
        }
    }

    func showToast(_ view: Toast) {
        toast?.removeFromSuperview()
        let host = HostView(rootView: view)
        let size = host.fittingSize
        var y: CGFloat = 56
        if let toolbar, CGRect(x: bounds.midX - size.width / 2, y: y, width: size.width, height: size.height).intersects(toolbar.frame) {
            y = toolbar.frame.maxY + 16
        }
        host.frame = CGRect(origin: CGPoint(x: bounds.midX - size.width / 2, y: y), size: size)
        addSubview(host)
        toast = host
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: view.text])
        DispatchQueue.main.asyncAfter(deadline: .now() + (view.isError ? 6 : 2.5)) { [weak host] in host?.removeFromSuperview() }
    }
}

struct SizeLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.pill, in: .rect(cornerRadius: 6))
            .fixedSize()
    }
}

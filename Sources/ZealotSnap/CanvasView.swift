import AppKit
import SnapCore

/// Draws and edits one Capture. Used over the Frozen Screen and in the Editor.
final class CanvasView: NSView, NSTextFieldDelegate {
    enum Mode {
        /// Sits on the Frozen Screen at 1:1. The crop frame is always shown.
        case inPlace
        /// Fits the Capture in a window. The crop frame is shown only with the Crop tool.
        case window
    }

    let session: EditSession
    let mode: Mode
    var onEnter: () -> Void = {}
    var onEscape: () -> Void = {}
    var onRefresh: () -> Void = {}

    /// Where the whole image goes when in place, in view points.
    static let margin: CGFloat = 20

    private enum Drag {
        case draw(Tool, from: CGPoint)
        case pen([CGPoint])
        case move(Annotation, from: CGPoint)
        case handle(Annotation, Int)
        case cropHandle(Int)
        case crop(from: CGPoint)
        /// In window points, as this view moves with the frame.
        case frame(from: CGPoint, by: CGSize)
    }

    private var drag: Drag?
    private var dragStart = CGPoint.zero
    private var passedSlop = false
    private var preview: Edits?
    private var field: NSTextField?
    private var editingText: (id: UUID?, origin: CGPoint, ink: Ink)?

    init(session: EditSession, mode: Mode) {
        self.session = session
        self.mode = mode
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Capture")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Geometry

    private var edits: Edits { preview ?? session.edits }
    private var showsCropFrame: Bool { mode == .inPlace || session.tool == .crop }

    /// The part of the image on view, in pixels.
    private var visible: CGRect {
        mode == .window && session.tool != .crop ? session.crop : session.bounds
    }

    private var zoom: CGFloat {
        if mode == .inPlace { return 1 / session.scale }
        let room = CGSize(width: max(bounds.width - 96, 1), height: max(bounds.height - 180, 1))
        return min(1 / session.scale, room.width / visible.width, room.height / visible.height)
    }

    private var origin: CGPoint {
        if mode == .inPlace { return CGPoint(x: Self.margin, y: Self.margin) }
        let size = CGSize(width: visible.width * zoom, height: visible.height * zoom)
        return CGPoint(x: (bounds.midX - size.width / 2).rounded(), y: max(40, ((bounds.height - 100 - size.height) / 2).rounded()))
    }

    func toPixels(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / zoom + visible.minX, y: (p.y - origin.y) / zoom + visible.minY)
    }

    func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - visible.minX) * zoom + origin.x, y: (p.y - visible.minY) * zoom + origin.y)
    }

    private func toView(_ r: CGRect) -> CGRect {
        CGRect(origin: toView(r.origin), size: CGSize(width: r.width * zoom, height: r.height * zoom))
    }

    // MARK: Drawing

    override func updateLayer() {}
    override var wantsUpdateLayer: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Reading these here makes AppKit redraw when they change.
        let edits = edits, image = session.imageSize, crop = Renderer.cropRect(edits, image: image)

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: zoom, y: zoom)
        ctx.translateBy(x: -visible.minX, y: -visible.minY)
        ctx.clip(to: visible)
        if mode == .window {
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.translateBy(x: 0, y: image.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(session.image, in: session.bounds)
            ctx.restoreGState()
        }
        ctx.saveGState()
        if !showsCropFrame || mode == .inPlace { ctx.clip(to: crop) }
        Renderer.draw(edits, image: image, scale: session.scale, in: ctx, hiding: editingText?.id)
        ctx.restoreGState()
        if crop != session.bounds && showsCropFrame {
            ctx.addRect(session.bounds)
            ctx.addRect(crop)
            ctx.setFillColor(CGColor(gray: 0, alpha: Style.dim))
            ctx.fillPath(using: .evenOdd)
        }
        ctx.restoreGState()

        if showsCropFrame {
            let frame = toView(crop)
            ctx.setStrokeColor(.white)
            ctx.setLineWidth(1.5)
            ctx.stroke(frame.insetBy(dx: -0.75, dy: -0.75))
            ctx.setFillColor(.white)
            for p in Geometry.handles(of: frame) { ctx.fill(CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)) }
        }
        if editingText == nil, let selected = edits.annotations.first(where: { $0.id == session.selectedID }) {
            drawSelection(of: selected, in: ctx)
        }
    }

    private func drawSelection(of annotation: Annotation, in ctx: CGContext) {
        let handles = annotation.handles.map(toView)
        ctx.setLineWidth(1.5)
        if handles.isEmpty {
            ctx.setStrokeColor(.white)
            ctx.setShadow(offset: .zero, blur: 2, color: .black)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.stroke(toView(annotation.bounds(scale: session.scale)).insetBy(dx: -5, dy: -5))
            return
        }
        for p in handles {
            let dot = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
            ctx.setFillColor(.white)
            ctx.fillEllipse(in: dot)
            ctx.setStrokeColor(.hex(0x1A1817))
            ctx.strokeEllipse(in: dot)
        }
    }

    func refresh() {
        needsDisplay = true
        onRefresh()
        window?.invalidateCursorRects(for: self)
        // A color picked while typing applies to the open text.
        if let field, let editingText, editingText.ink != session.ink, editingText.id == nil {
            self.editingText?.ink = session.ink
            field.textColor = NSColor(cgColor: session.ink.cgColor)
        }
    }

    override func resetCursorRects() {
        let area = toView(visible).intersection(bounds)
        addCursorRect(area, cursor: session.tool == nil ? (mode == .inPlace ? .openHand : .arrow) : session.tool == .text ? .iBeam : .crosshair)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutField()
        refresh()
    }

    // MARK: Mouse

    private func index(of points: [CGPoint], near p: CGPoint, reach: CGFloat = 9) -> Int? {
        points.firstIndex { abs(toView($0).x - p.x) <= reach && abs(toView($0).y - p.y) <= reach }
    }

    private func annotation(at p: CGPoint) -> Annotation? {
        edits.annotations.last { $0.isHit(p, scale: session.scale, tolerance: 6 / zoom) }
    }

    override func mouseDown(with event: NSEvent) {
        if field != nil {
            endText()
            return
        }
        window?.makeFirstResponder(self)
        let at = convert(event.locationInWindow, from: nil)
        let p = toPixels(at)
        dragStart = at
        passedSlop = false

        if event.clickCount == 2, let hit = annotation(at: p), case .text = hit.shape {
            session.selectedID = hit.id
            beginText(hit)
            return
        }
        if let selected = session.selected {
            if let i = index(of: selected.handles, near: at) { drag = .handle(selected, i); return }
            if selected.isHit(p, scale: session.scale, tolerance: 6 / zoom) { drag = .move(selected, from: p); return }
        }
        if showsCropFrame, let i = index(of: Geometry.handles(of: session.crop), near: at, reach: 6) { drag = .cropHandle(i); return }
        guard session.crop.contains(p) || (session.tool == .crop && session.bounds.contains(p)) else {
            session.selectedID = nil
            refresh()
            return
        }
        switch session.tool {
        case .pen: drag = .pen([p])
        case .crop: drag = .crop(from: p)
        case let tool?: drag = .draw(tool, from: p)
        case nil:
            session.selectedID = annotation(at: p)?.id
            drag = session.selected.map { .move($0, from: p) } ?? (mode == .inPlace ? .frame(from: event.locationInWindow, by: .zero) : nil)
        }
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let at = convert(event.locationInWindow, from: nil)
        if !passedSlop && Geometry.isClick(from: dragStart, to: at) { return }
        passedSlop = true
        let p = Geometry.clamp(toPixels(at), to: session.bounds)
        let minimum = 8 * session.scale

        switch drag {
        case .draw(let tool, let start):
            guard let shape = shape(tool, from: start, to: p) else { return }
            session.selectedID = nil
            var next = session.edits
            next.annotations.append(Annotation(shape: shape, ink: session.ink))
            preview = next
        case .pen(var points):
            session.selectedID = nil
            points.append(p)
            self.drag = .pen(points)
            var next = session.edits
            next.annotations.append(Annotation(shape: .pen(points), ink: session.ink))
            preview = next
        case .move(let annotation, let start):
            preview = session.edits.replacing(annotation.moved(by: CGSize(width: p.x - start.x, height: p.y - start.y)))
        case .handle(let annotation, let i):
            preview = session.edits.replacing(annotation.movingHandle(i, to: p, in: session.bounds, minimum: minimum))
        case .cropHandle(let i):
            preview = session.edits.cropped(to: Geometry.resize(session.crop, handle: i, to: p, in: session.bounds, minimum: minimum), of: session.bounds)
        case .frame(let start, _):
            let now = event.locationInWindow
            let by = CGSize(width: (now.x - start.x) * session.scale, height: (start.y - now.y) * session.scale)
            self.drag = .frame(from: start, by: by)
            session.moveFrame(by: by, finished: false)
        case .crop(let start):
            let r = Geometry.rect(from: start, to: p, in: session.bounds)
            preview = r.width >= minimum && r.height >= minimum ? session.edits.cropped(to: r, of: session.bounds) : nil
        }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag else { return }
        let result = preview
        self.drag = nil
        preview = nil
        if case .frame(_, let by) = drag {
            session.moveFrame(by: by, finished: true)
        } else if let result {
            if result.crop != session.edits.crop { session.selectedID = nil }
            session.commit(result)
            if case .draw = drag { session.selectedID = result.annotations.last?.id }
        } else if !passedSlop {
            click(drag)
        }
        refresh()
    }

    private func shape(_ tool: Tool, from a: CGPoint, to b: CGPoint) -> Annotation.Shape? {
        let r = Geometry.rect(from: a, to: b, in: session.bounds)
        return switch tool {
        case .arrow: .arrow(from: a, to: b)
        case .box: .box(r)
        case .redaction: .redaction(r)
        case .spotlight: .spotlight(r)
        case .pen, .text, .step, .crop: nil
        }
    }

    private func click(_ drag: Drag) {
        switch drag {
        case .pen(let points):
            session.add(.pen(points))
            session.selectedID = nil
        case .draw(.step, let p):
            let hit = annotation(at: p)
            if case .step = hit?.shape { session.selectedID = hit?.id } else { session.add(.step(p)) }
        case .draw(.text, let p):
            if let hit = annotation(at: p), case .text = hit.shape {
                session.selectedID = hit.id
                beginText(hit)
            } else {
                session.selectedID = nil
                let height = Renderer.textSize("A", scale: session.scale).height
                beginText(nil, origin: CGPoint(x: p.x, y: p.y - height / 2))
            }
        case .draw(_, let p):
            session.selectedID = annotation(at: p)?.id
        case .move(let annotation, _) where session.tool == .text:
            if case .text = annotation.shape { beginText(annotation) }
        default:
            break
        }
    }

    // MARK: Text

    var isTyping: Bool { field != nil }

    private func beginText(_ annotation: Annotation?, origin: CGPoint = .zero) {
        var start = origin, string = "", ink = session.ink
        if let annotation, case .text(let o, let s) = annotation.shape { (start, string, ink) = (o, s, annotation.ink) }
        editingText = (annotation?.id, start, ink)
        let field = NSTextField(string: string)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = NSColor(cgColor: ink.cgColor)
        field.delegate = self
        field.cell?.usesSingleLineMode = false
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.setAccessibilityLabel("Text annotation")
        self.field = field
        addSubview(field)
        layoutField()
        window?.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = .white
        refresh()
    }

    private func layoutField() {
        guard let field, let editingText else { return }
        field.font = Renderer.font(scale: session.scale * zoom)
        let typed = field.currentEditor()?.string ?? field.stringValue
        let size = NSAttributedString(string: typed.isEmpty ? " " : typed, attributes: [.font: field.font!]).size()
        let at = toView(editingText.origin)
        field.frame = CGRect(x: at.x - 2, y: at.y, width: size.width + 40, height: size.height.rounded(.up) + 2)
    }

    func controlTextDidChange(_ obj: Notification) { layoutField() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            endText()
        case #selector(NSResponder.cancelOperation(_:)):
            onEscape()
        default:
            return false
        }
        return true
    }

    /// Keeps what was typed. Empty text removes the annotation.
    func endText() {
        guard let field, let editing = editingText else { return }
        field.validateEditing()
        let string = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        self.field = nil
        editingText = nil
        field.delegate = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        if let id = editing.id, var annotation = session.edits.annotations.first(where: { $0.id == id }) {
            if string.isEmpty {
                session.delete(id)
            } else {
                annotation.shape = .text(origin: editing.origin, string: string)
                session.replace(annotation)
            }
        } else if !string.isEmpty {
            session.add(.text(origin: editing.origin, string: string))
        }
        refresh()
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        if drag != nil { return }
        switch Int(event.keyCode) {
        case Key.return, Key.enter: onEnter()
        case Key.escape: onEscape()
        case Key.delete, Key.forwardDelete:
            if let id = session.selectedID { session.delete(id) }
            refresh()
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard window?.isKeyWindow != false, drag == nil, flags.contains(.command) else { return false }
        let key = Key.label(for: event.keyCode).lowercased()
        if let editor = field?.currentEditor() {
            // The app has no Edit menu while the overlay is up, so route these here.
            let action: Selector? = switch (key, flags) {
            case ("a", .command): #selector(NSText.selectAll(_:))
            case ("c", .command): #selector(NSText.copy(_:))
            case ("v", .command): #selector(NSText.paste(_:))
            case ("x", .command): #selector(NSText.cut(_:))
            case ("z", .command): Selector(("undo:"))
            case ("z", [.command, .shift]): Selector(("redo:"))
            default: nil
            }
            guard let action else { return false }
            return NSApp.sendAction(action, to: editor, from: self)
        }
        switch (key, flags) {
        case ("z", .command): session.undo()
        case ("z", [.command, .shift]): session.redo()
        default: return false
        }
        refresh()
        return true
    }
}

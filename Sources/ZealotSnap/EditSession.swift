import AppKit
import Observation
import SnapCore

enum Tool: CaseIterable {
    case arrow, pen, box, text, redaction, spotlight, step, crop

    var name: String {
        switch self {
        case .arrow: "Arrow"
        case .pen: "Pen"
        case .box: "Box"
        case .text: "Text"
        case .redaction: "Redaction"
        case .spotlight: "Spotlight"
        case .step: "Step"
        case .crop: "Crop"
        }
    }

    var symbol: String {
        switch self {
        case .arrow: "arrow.up.right"
        case .pen: "scribble.variable"
        case .box: "rectangle"
        case .text: "textformat"
        case .redaction: "eye.slash"
        case .spotlight: "rectangle.inset.filled"
        case .step: "1.circle"
        case .crop: "crop"
        }
    }
}

/// One open Capture: the part of `source` it shows, its edits with undo, and the tool in use.
@Observable
final class EditSession {
    /// `area` is the Capture in pixels of `source`. Edits are relative to it, so both always change together.
    struct State: Equatable {
        var area: CGRect
        var edits: Edits
    }

    let id: String
    let createdAt: Date
    let source: CGImage
    let scale: CGFloat
    private(set) var undoStack: UndoStack<State>
    /// Shown while the frame is being dragged.
    private var live: State?
    var tool: Tool? { didSet { if tool != nil { selectedID = nil } } }
    var selectedID: UUID?
    private(set) var ink: Ink
    /// Passes true when the frame moved, which changes the image too.
    @ObservationIgnored var onCommit: ((Bool) -> Void)?
    /// The edits in the image last put on the clipboard.
    @ObservationIgnored var copiedEdits = Edits()

    static let inkKey = "ink"

    init(id: String, createdAt: Date, source: CGImage, area: CGRect? = nil, scale: CGFloat, edits: Edits = Edits()) {
        self.id = id
        self.createdAt = createdAt
        self.source = source
        self.scale = scale
        undoStack = UndoStack(State(area: area ?? CGRect(x: 0, y: 0, width: source.width, height: source.height), edits: edits))
        ink = UserDefaults.standard.string(forKey: Self.inkKey).flatMap(Ink.init) ?? .orange
    }

    private var state: State { live ?? undoStack.current }
    var edits: Edits { state.edits }
    var area: CGRect { state.area }
    var image: CGImage { source.cropping(to: area) ?? source }
    var imageSize: CGSize { area.size }
    var bounds: CGRect { CGRect(origin: .zero, size: imageSize) }
    var crop: CGRect { Renderer.cropRect(edits, image: imageSize) }
    var selected: Annotation? { edits.annotations.first { $0.id == selectedID } }

    func commit(_ next: Edits) { change { $0.commit(State(area: $0.current.area, edits: next)) } }
    func undo() { change { $0.undo() } }
    func redo() { change { $0.redo() } }

    private func change(_ body: (inout UndoStack<State>) -> Void) {
        live = nil
        let before = state
        body(&undoStack)
        if selected == nil { selectedID = nil }
        if state != before { onCommit?(state.area != before.area) }
    }

    /// Moves the frame over `source`. Annotations stay on the content they mark. A crop becomes the new frame.
    func moveFrame(by d: CGSize, finished: Bool) {
        live = nil
        let shown = crop.offsetBy(dx: area.minX, dy: area.minY)
        let x = min(max((shown.minX + d.width).rounded(), 0), CGFloat(source.width) - shown.width)
        let y = min(max((shown.minY + d.height).rounded(), 0), CGFloat(source.height) - shown.height)
        guard CGPoint(x: x, y: y) != shown.origin else { return }
        let shift = CGSize(width: area.minX - x, height: area.minY - y)
        let next = State(area: CGRect(origin: CGPoint(x: x, y: y), size: shown.size), edits: Edits(annotations: edits.annotations.map { $0.moved(by: shift) }))
        if finished { change { $0.commit(next) } } else { live = next }
    }

    /// True when the clipboard shows something that is now redacted.
    var isClipboardMissingRedaction: Bool {
        edits.annotations.contains { if case .redaction = $0.shape { !copiedEdits.annotations.contains($0) } else { false } }
    }

    func add(_ shape: Annotation.Shape) {
        let annotation = Annotation(shape: shape, ink: ink)
        var next = edits
        next.annotations.append(annotation)
        commit(next)
        selectedID = annotation.id
    }

    func replace(_ annotation: Annotation) { commit(edits.replacing(annotation)) }

    func delete(_ id: UUID) {
        var next = edits
        next.annotations.removeAll { $0.id == id }
        commit(next)
    }

    func setCrop(_ rect: CGRect) { commit(edits.cropped(to: rect, of: bounds)) }

    /// Also recolors the selected annotation.
    func setInk(_ value: Ink) {
        ink = value
        UserDefaults.standard.set(value.rawValue, forKey: Self.inkKey)
        if var annotation = selected, annotation.usesInk {
            annotation.ink = value
            replace(annotation)
        }
    }
}

extension Edits {
    func replacing(_ annotation: Annotation) -> Edits {
        var copy = self
        if let i = annotations.firstIndex(where: { $0.id == annotation.id }) { copy.annotations[i] = annotation }
        return copy
    }

    func cropped(to rect: CGRect, of image: CGRect) -> Edits {
        var copy = self
        let whole = rect.integral.intersection(image)
        copy.crop = whole == image || whole.isEmpty ? nil : whole
        return copy
    }
}

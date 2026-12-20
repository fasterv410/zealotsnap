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

/// One open Capture: its image, its edits with undo, and the tool in use.
@Observable
final class EditSession {
    let id: String
    let createdAt: Date
    let image: CGImage
    let scale: CGFloat
    private(set) var undoStack: UndoStack<Edits>
    var tool: Tool? { didSet { if tool != nil { selectedID = nil } } }
    var selectedID: UUID?
    private(set) var ink: Ink
    @ObservationIgnored var onCommit: ((Edits) -> Void)?

    static let inkKey = "ink"

    init(id: String, createdAt: Date, image: CGImage, scale: CGFloat, edits: Edits = Edits()) {
        self.id = id
        self.createdAt = createdAt
        self.image = image
        self.scale = scale
        undoStack = UndoStack(edits)
        ink = UserDefaults.standard.string(forKey: Self.inkKey).flatMap(Ink.init) ?? .orange
    }

    var edits: Edits { undoStack.current }
    var imageSize: CGSize { CGSize(width: image.width, height: image.height) }
    var bounds: CGRect { CGRect(origin: .zero, size: imageSize) }
    var crop: CGRect { Renderer.cropRect(edits, image: imageSize) }
    var selected: Annotation? { edits.annotations.first { $0.id == selectedID } }

    func commit(_ next: Edits) { change { $0.commit(next) } }
    func undo() { change { $0.undo() } }
    func redo() { change { $0.redo() } }

    private func change(_ body: (inout UndoStack<Edits>) -> Void) {
        let before = edits
        body(&undoStack)
        if selected == nil { selectedID = nil }
        if edits != before { onCommit?(edits) }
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

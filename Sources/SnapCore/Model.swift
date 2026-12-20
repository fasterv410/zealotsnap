import CoreGraphics
import Foundation

/// All coordinates are pixels of the original image, origin at the top left.
public struct Annotation: Codable, Equatable, Identifiable, Sendable {
    public enum Shape: Codable, Equatable, Sendable {
        case arrow(from: CGPoint, to: CGPoint)
        case pen([CGPoint])
        case box(CGRect)
        case text(origin: CGPoint, string: String)
        case redaction(CGRect)
        case spotlight(CGRect)
        case step(CGPoint)
    }

    public var id: UUID
    public var shape: Shape
    public var ink: Ink

    public init(id: UUID = UUID(), shape: Shape, ink: Ink) {
        self.id = id
        self.shape = shape
        self.ink = ink
    }
}

public enum Ink: String, Codable, CaseIterable, Sendable {
    case orange, red, yellow, green, blue, white

    public var hex: UInt32 {
        switch self {
        case .orange: 0xF17035
        case .red: 0xE5484D
        case .yellow: 0xF9CF6B
        case .green: 0x4CC38A
        case .blue: 0x4A9EFF
        case .white: 0xFFFFFF
        }
    }

    public var cgColor: CGColor { .hex(hex) }
}

extension CGColor {
    public static func hex(_ value: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255,
            green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }
}

public struct Edits: Codable, Equatable, Sendable {
    public var annotations: [Annotation]
    public var crop: CGRect?

    public init(annotations: [Annotation] = [], crop: CGRect? = nil) {
        self.annotations = annotations
        self.crop = crop
    }

    public var isEmpty: Bool { annotations.isEmpty && crop == nil }

    /// Steps are numbered by order, so deleting one renumbers the rest.
    public func stepNumber(of id: UUID) -> Int? {
        var number = 0
        for annotation in annotations {
            guard case .step = annotation.shape else { continue }
            number += 1
            if annotation.id == id { return number }
        }
        return nil
    }
}

public struct UndoStack<Value: Equatable> {
    public private(set) var current: Value
    private var past: [Value] = []
    private var future: [Value] = []

    public init(_ value: Value) { current = value }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    public mutating func commit(_ value: Value) {
        guard value != current else { return }
        past.append(current)
        current = value
        future.removeAll()
    }

    public mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(current)
        current = previous
    }

    public mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
    }
}

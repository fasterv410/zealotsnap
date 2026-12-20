import CoreGraphics
import Foundation

public enum Geometry {
    /// A press that moves no further than this many points is a click.
    public static let clickSlop: CGFloat = 4

    public static func isClick(from a: CGPoint, to b: CGPoint) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= clickSlop
    }

    public static func rect(from a: CGPoint, to b: CGPoint, in bounds: CGRect) -> CGRect {
        let p = clamp(a, to: bounds), q = clamp(b, to: bounds)
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
    }

    public static func clamp(_ p: CGPoint, to r: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, r.minY), r.maxY))
    }

    /// Converts a rect in display points to whole pixels, at least 1 x 1 and inside the image.
    public static func pixels(_ r: CGRect, scale: CGFloat, image: CGSize) -> CGRect {
        func span(_ low: CGFloat, _ high: CGFloat, _ limit: CGFloat) -> (CGFloat, CGFloat) {
            let start = min(max((low * scale).rounded(), 0), limit - 1)
            let end = min(max((high * scale).rounded(), start + 1), limit)
            return (start, end - start)
        }
        let (x, w) = span(r.minX, r.maxX, image.width)
        let (y, h) = span(r.minY, r.maxY, image.height)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Below the selection, else above it, else inside its bottom edge. Never outside `bounds`.
    public static func toolbarOrigin(size: CGSize, selection: CGRect, bounds: CGRect, gap: CGFloat = 16, margin: CGFloat = 12) -> CGPoint {
        let safe = bounds.insetBy(dx: margin, dy: margin)
        var y = selection.maxY + gap
        if y + size.height > safe.maxY {
            y = selection.minY - gap - size.height
            if y < safe.minY { y = selection.maxY - gap - size.height }
        }
        y = max(min(y, safe.maxY - size.height), safe.minY)
        let x = max(min(selection.midX - size.width / 2, safe.maxX - size.width), safe.minX)
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// Corner and edge points, clockwise from the top left.
    public static func handles(of r: CGRect) -> [CGPoint] {
        [
            CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
            CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY),
        ]
    }

    public static func resize(_ r: CGRect, handle: Int, to point: CGPoint, in bounds: CGRect, minimum: CGFloat) -> CGRect {
        let p = clamp(point, to: bounds)
        var (left, top, right, bottom) = (r.minX, r.minY, r.maxX, r.maxY)
        if [0, 6, 7].contains(handle) { left = max(min(p.x, right - minimum), bounds.minX) }
        if [2, 3, 4].contains(handle) { right = min(max(p.x, left + minimum), bounds.maxX) }
        if [0, 1, 2].contains(handle) { top = max(min(p.y, bottom - minimum), bounds.minY) }
        if [4, 5, 6].contains(handle) { bottom = min(max(p.y, top + minimum), bounds.maxY) }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1)
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
}

extension Annotation {
    public func bounds(scale: CGFloat) -> CGRect {
        switch shape {
        case .arrow(let a, let b):
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        case .pen(let points):
            guard let first = points.first else { return .null }
            return points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        case .box(let r), .redaction(let r), .spotlight(let r):
            return r
        case .text(let origin, let string):
            return CGRect(origin: origin, size: Renderer.textSize(string, scale: scale))
        case .step(let c):
            let radius = Style.stepRadius * scale
            return CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
        }
    }

    public func isHit(_ p: CGPoint, scale: CGFloat, tolerance: CGFloat) -> Bool {
        let reach = tolerance + Style.line * scale / 2
        switch shape {
        case .arrow(let a, let b):
            return Geometry.distance(p, a, b) <= reach
        case .pen(let points):
            if points.count == 1 { return Geometry.distance(p, points[0], points[0]) <= reach }
            return zip(points, points.dropFirst()).contains { Geometry.distance(p, $0, $1) <= reach }
        case .box(let r), .spotlight(let r):
            let inner = r.insetBy(dx: min(reach, r.width / 2), dy: min(reach, r.height / 2))
            return r.insetBy(dx: -reach, dy: -reach).contains(p) && !inner.contains(p)
        case .redaction, .text:
            return bounds(scale: scale).insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        case .step(let c):
            return hypot(p.x - c.x, p.y - c.y) <= Style.stepRadius * scale
        }
    }

    public func moved(by d: CGSize) -> Annotation {
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + d.width, y: p.y + d.height) }
        func m(_ r: CGRect) -> CGRect { r.offsetBy(dx: d.width, dy: d.height) }
        var copy = self
        switch shape {
        case .arrow(let a, let b): copy.shape = .arrow(from: m(a), to: m(b))
        case .pen(let points): copy.shape = .pen(points.map { m($0) })
        case .box(let r): copy.shape = .box(m(r))
        case .text(let origin, let string): copy.shape = .text(origin: m(origin), string: string)
        case .redaction(let r): copy.shape = .redaction(m(r))
        case .spotlight(let r): copy.shape = .spotlight(m(r))
        case .step(let c): copy.shape = .step(m(c))
        }
        return copy
    }

    /// Points that can be dragged to reshape the annotation.
    public var handles: [CGPoint] {
        switch shape {
        case .arrow(let a, let b): [a, b]
        case .box(let r), .redaction(let r), .spotlight(let r): Geometry.handles(of: r)
        case .pen, .text, .step: []
        }
    }

    public func movingHandle(_ index: Int, to p: CGPoint, in bounds: CGRect, minimum: CGFloat) -> Annotation {
        var copy = self
        func resized(_ r: CGRect) -> CGRect { Geometry.resize(r, handle: index, to: p, in: bounds, minimum: minimum) }
        switch shape {
        case .arrow(let a, let b):
            let q = Geometry.clamp(p, to: bounds)
            copy.shape = index == 0 ? .arrow(from: q, to: b) : .arrow(from: a, to: q)
        case .box(let r): copy.shape = .box(resized(r))
        case .redaction(let r): copy.shape = .redaction(resized(r))
        case .spotlight(let r): copy.shape = .spotlight(resized(r))
        case .pen, .text, .step: break
        }
        return copy
    }

    public var usesInk: Bool {
        switch shape {
        case .redaction, .spotlight: false
        default: true
        }
    }
}

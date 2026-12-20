import AppKit

/// Sizes in points. Multiplied by the display scale when drawn.
public enum Style {
    public static let line: CGFloat = 5
    public static let boxLine: CGFloat = 4
    public static let boxRadius: CGFloat = 8
    public static let arrowHead: CGFloat = 18
    public static let textSize: CGFloat = 20
    public static let stepRadius: CGFloat = 16
    public static let dim: CGFloat = 0.55
}

public enum Renderer {
    public static func font(scale: CGFloat) -> NSFont { .systemFont(ofSize: Style.textSize * scale, weight: .bold) }

    public static func textSize(_ string: String, scale: CGFloat) -> CGSize {
        let size = NSAttributedString(string: string, attributes: [.font: font(scale: scale)]).size()
        return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    /// The crop in whole pixels, or the full image.
    public static func cropRect(_ edits: Edits, image: CGSize) -> CGRect {
        let full = CGRect(origin: .zero, size: image)
        guard let crop = edits.crop?.integral.intersection(full), crop.width >= 1, crop.height >= 1 else { return full }
        return crop
    }

    /// Flattens the image, crop and annotations. This is the only form that leaves the app.
    public static func render(_ image: CGImage, edits: Edits, scale: CGFloat, maxPixel: CGFloat? = nil) -> CGImage? {
        if edits.isEmpty && maxPixel == nil { return image }
        let size = CGSize(width: image.width, height: image.height)
        let crop = cropRect(edits, image: size)
        let zoom = min(1, (maxPixel ?? .infinity) / max(crop.width, crop.height))
        let width = max(1, Int((crop.width * zoom).rounded())), height = max(1, Int((crop.height * zoom).rounded()))
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = zoom == 1 ? .none : .high
        ctx.scaleBy(x: CGFloat(width) / crop.width, y: CGFloat(height) / crop.height)
        ctx.draw(image, in: CGRect(x: -crop.minX, y: crop.maxY - size.height, width: size.width, height: size.height))
        ctx.translateBy(x: 0, y: crop.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -crop.minX, y: -crop.minY)
        draw(edits, image: size, scale: scale, in: ctx)
        return ctx.makeImage()
    }

    /// Draws annotations into a context whose units are image pixels with a top left origin.
    public static func draw(_ edits: Edits, image: CGSize, scale: CGFloat, in ctx: CGContext, hiding hidden: UUID? = nil) {
        let full = CGRect(origin: .zero, size: image)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: full)

        let spots = edits.annotations.compactMap { if case .spotlight(let r) = $0.shape { r } else { nil } }
        if !spots.isEmpty {
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: Style.dim))
            ctx.fill(full)
            ctx.setBlendMode(.clear)
            ctx.fill(spots)
            ctx.endTransparencyLayer()
        }
        for annotation in edits.annotations where annotation.id != hidden {
            ctx.saveGState()
            draw(annotation, number: edits.stepNumber(of: annotation.id), scale: scale, in: ctx)
            ctx.restoreGState()
        }
    }

    private static func draw(_ annotation: Annotation, number: Int?, scale: CGFloat, in ctx: CGContext) {
        let color = annotation.ink.cgColor
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(Style.line * scale)

        switch annotation.shape {
        case .arrow(let a, let b):
            let length = hypot(b.x - a.x, b.y - a.y), angle = atan2(b.y - a.y, b.x - a.x)
            let head = min(Style.arrowHead * scale, length * 0.6)
            ctx.move(to: a)
            ctx.addLine(to: b)
            ctx.move(to: CGPoint(x: b.x - head * cos(angle - .pi / 4), y: b.y - head * sin(angle - .pi / 4)))
            ctx.addLine(to: b)
            ctx.addLine(to: CGPoint(x: b.x - head * cos(angle + .pi / 4), y: b.y - head * sin(angle + .pi / 4)))
            ctx.strokePath()
        case .pen(let points):
            guard let first = points.first else { return }
            ctx.move(to: first)
            if points.count == 1 { ctx.addLine(to: first) }
            for (p, q) in zip(points.dropFirst(), points.dropFirst(2)) {
                ctx.addQuadCurve(to: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2), control: p)
            }
            if let last = points.last, points.count > 1 { ctx.addLine(to: last) }
            ctx.strokePath()
        case .box(let r):
            let radius = min(Style.boxRadius * scale, r.width / 2, r.height / 2)
            ctx.setLineWidth(Style.boxLine * scale)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.strokePath()
        case .text(let origin, let string):
            text(string, at: origin, font: font(scale: scale), color: color, in: ctx)
        case .redaction(let r):
            // Whole pixels without antialiasing, so no edge pixel keeps a trace of the original.
            ctx.setShouldAntialias(false)
            ctx.setBlendMode(.copy)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(r.integral)
        case .spotlight:
            break
        case .step(let c):
            let radius = Style.stepRadius * scale
            let circle = CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: circle)
            ctx.setFillColor(annotation.ink == .white ? .hex(0x1A1817) : color)
            ctx.fillEllipse(in: circle.insetBy(dx: 2 * scale, dy: 2 * scale))
            if annotation.ink == .white {
                ctx.setFillColor(color)
                ctx.fillEllipse(in: circle.insetBy(dx: 4 * scale, dy: 4 * scale))
            }
            let label = String(number ?? 1)
            let font = NSFont.systemFont(ofSize: (label.count > 2 ? 11 : 16) * scale, weight: .bold)
            let size = NSAttributedString(string: label, attributes: [.font: font]).size()
            text(label, at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2), font: font, color: .hex(0x1A1817), in: ctx)
        }
    }

    private static func text(_ string: String, at origin: CGPoint, font: NSFont, color: CGColor, in ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color) ?? .black]).draw(at: origin)
    }
}

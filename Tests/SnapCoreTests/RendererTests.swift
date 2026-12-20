import CoreGraphics
import Foundation
import Testing
@testable import SnapCore

/// Every pixel differs from its neighbours, so a shifted or blended copy is caught.
func noise(_ w: Int, _ h: Int) -> CGImage {
    var bytes = [UInt8](repeating: 255, count: w * h * 4)
    for y in 0..<h { for x in 0..<w {
        let i = (y * w + x) * 4
        bytes[i] = UInt8(40 + (x * 37 + y * 11) % 200); bytes[i + 1] = UInt8(40 + (x * 5 + y * 71) % 200); bytes[i + 2] = UInt8(40 + (x + y) % 200)
    } }
    return CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
}

struct Pixels {
    let width: Int, height: Int
    private var bytes: [UInt8]
    init(_ image: CGImage) {
        width = image.width; height = image.height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: image.colorSpace!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    subscript(x: Int, y: Int) -> [UInt8] { Array(bytes[(y * width + x) * 4..<(y * width + x) * 4 + 3]) }
}

@Suite struct RendererTests {
    let image = noise(120, 80)

    @Test func noEditsIsTheOriginal() { #expect(Renderer.render(image, edits: Edits(), scale: 2) === image) }

    @Test func cropKeepsExactPixels() {
        let out = Pixels(Renderer.render(image, edits: Edits(crop: CGRect(x: 10, y: 20, width: 50, height: 30)), scale: 1)!)
        let src = Pixels(image)
        #expect(out.width == 50 && out.height == 30)
        for y in 0..<30 { for x in 0..<50 where out[x, y] != src[x + 10, y + 20] { Issue.record("pixel \(x),\(y)"); return } }
    }

    @Test func redactionLeavesNoOriginalPixel() {
        let r = CGRect(x: 10.4, y: 12.6, width: 30.3, height: 20.2)
        let spot = Annotation(shape: .spotlight(CGRect(x: 0, y: 0, width: 5, height: 5)), ink: .white)
        for extra in [[], [spot]] {
            let edits = Edits(annotations: [Annotation(shape: .redaction(r), ink: .red)] + extra)
            let out = Pixels(Renderer.render(image, edits: edits, scale: 2)!)
            for y in 12..<33 { for x in 10..<41 { #expect(out[x, y] == [0, 0, 0]) } }
            if extra.isEmpty {
                let src = Pixels(image)
                #expect(out[9, 20] == src[9, 20] && out[41, 20] == src[41, 20] && out[20, 11] == src[20, 11] && out[20, 33] == src[20, 33])
            }
        }
    }

    @Test func spotlightDimsOnlyOutsideEverySpot() {
        let spots = [CGRect(x: 10, y: 10, width: 30, height: 30), CGRect(x: 30, y: 30, width: 30, height: 30)]
        let out = Pixels(Renderer.render(image, edits: Edits(annotations: spots.map { Annotation(shape: .spotlight($0), ink: .red) }), scale: 1)!)
        let src = Pixels(image)
        #expect(out[15, 15] == src[15, 15] && out[35, 35] == src[35, 35] && out[55, 55] == src[55, 55])
        #expect(Int(out[100, 70][0]) < Int(src[100, 70][0]) * 6 / 10)
    }

    @Test func everyShapeDrawsWhereItIs() {
        let shapes: [(Annotation.Shape, (Int, Int))] = [
            (.arrow(from: CGPoint(x: 10, y: 40), to: CGPoint(x: 100, y: 40)), (50, 40)),
            (.pen([CGPoint(x: 10, y: 40), CGPoint(x: 50, y: 40), CGPoint(x: 100, y: 40)]), (70, 40)),
            (.pen([CGPoint(x: 60, y: 40)]), (60, 40)),
            (.box(CGRect(x: 20, y: 20, width: 80, height: 40)), (60, 20)),
            (.step(CGPoint(x: 60, y: 40)), (60, 29)),
        ]
        for (shape, at) in shapes {
            let out = Pixels(Renderer.render(image, edits: Edits(annotations: [Annotation(shape: shape, ink: .orange)]), scale: 1)!)
            #expect(out[at.0, at.1] == [0xF1, 0x70, 0x35], "\(shape)")
        }
    }

    @Test func textIsUprightAndInsideItsBounds() {
        let blank = Renderer.render(image, edits: Edits(annotations: [Annotation(shape: .redaction(CGRect(x: 0, y: 0, width: 120, height: 80)), ink: .red)]), scale: 1)!
        let a = Annotation(shape: .text(origin: CGPoint(x: 10, y: 10), string: "L"), ink: .white)
        let out = Pixels(Renderer.render(blank, edits: Edits(annotations: [a]), scale: 2)!)
        let b = a.bounds(scale: 2)
        var rows: [Int: Int] = [:]
        for y in 0..<80 { for x in 0..<120 where out[x, y][0] > 128 {
            #expect(b.contains(CGPoint(x: x, y: y)))
            rows[y, default: 0] += 1
        } }
        #expect(rows[rows.keys.max()!]! > rows[rows.keys.min()!]!, "the foot of an L is at the bottom")
    }

    @Test func thumbnailFitsAndKeepsShape() {
        let out = Renderer.render(image, edits: Edits(), scale: 1, maxPixel: 60)!
        #expect(out.width == 60 && out.height == 40)
    }

    @Test func pngRoundTripKeepsPixelsAndScale() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        for scale in [1.0, 2.0] {
            try PNG.encode(image, scale: scale)!.write(to: url)
            let back = try #require(PNG.decode(url))
            #expect(back.scale == scale && back.image.width == 120)
            #expect(Pixels(back.image)[33, 44] == Pixels(image)[33, 44])
        }
    }
}

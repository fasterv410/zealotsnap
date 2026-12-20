import CoreGraphics
import Foundation
import Testing
@testable import SnapCore

@Suite struct ModelTests {
    @Test func stepsRenumberWhenOneIsDeleted() {
        let s = (0..<3).map { Annotation(shape: .step(CGPoint(x: $0, y: 0)), ink: .red) }
        var edits = Edits(annotations: [s[0], Annotation(shape: .box(.zero), ink: .red), s[1], s[2]])
        #expect(s.map { edits.stepNumber(of: $0.id) } == [1, 2, 3])
        edits.annotations.removeAll { $0.id == s[1].id }
        #expect(edits.stepNumber(of: s[2].id) == 2)
    }

    @Test func undoRedo() {
        var u = UndoStack(0)
        u.commit(1); u.commit(1); u.commit(2)
        u.undo(); #expect(u.current == 1)
        u.redo(); #expect(u.current == 2)
        u.undo(); u.commit(5)
        #expect(u.current == 5 && !u.canRedo)
        u.undo(); u.undo(); u.undo()
        #expect(u.current == 0 && !u.canUndo)
    }

    @Test(arguments: [CGFloat(1), 2]) func selectionMapsToPixels(scale: CGFloat) {
        let image = CGSize(width: 1000 * scale, height: 600 * scale)
        #expect(Geometry.pixels(CGRect(x: 10, y: 20, width: 100, height: 50), scale: scale, image: image)
            == CGRect(x: 10 * scale, y: 20 * scale, width: 100 * scale, height: 50 * scale))
        #expect(Geometry.pixels(CGRect(x: 0, y: 0, width: 1000, height: 600), scale: scale, image: image) == CGRect(origin: .zero, size: image))
        #expect(Geometry.pixels(CGRect(x: 1000, y: 5, width: 0, height: 9), scale: scale, image: image).width == 1)
    }

    @Test func dragIsClampedToOneDisplay() {
        let b = CGRect(x: 0, y: 0, width: 100, height: 80)
        #expect(Geometry.rect(from: CGPoint(x: 90, y: 70), to: CGPoint(x: -30, y: 400), in: b) == CGRect(x: 0, y: 70, width: 90, height: 10))
        #expect(Geometry.isClick(from: .zero, to: CGPoint(x: 4, y: 0)) && !Geometry.isClick(from: .zero, to: CGPoint(x: 4, y: 1)))
    }

    @Test func toolbarStaysOnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900), size = CGSize(width: 520, height: 60)
        func at(_ s: CGRect) -> CGRect { CGRect(origin: Geometry.toolbarOrigin(size: size, selection: s, bounds: screen), size: size) }
        #expect(at(CGRect(x: 300, y: 100, width: 700, height: 400)).minY == 516)
        #expect(at(CGRect(x: 300, y: 400, width: 700, height: 480)).maxY == 384)
        #expect(at(screen).maxY == 884)
        for s in [screen, CGRect(x: 0, y: 0, width: 3, height: 3), CGRect(x: 1437, y: 897, width: 3, height: 3), CGRect(x: 0, y: 0, width: 5, height: 900)] {
            #expect(screen.contains(at(s)))
        }
    }

    @Test func handlesResizeWithinBoundsAndMinimum() {
        let b = CGRect(x: 0, y: 0, width: 100, height: 100), r = CGRect(x: 20, y: 20, width: 40, height: 40)
        #expect(Geometry.resize(r, handle: 0, to: CGPoint(x: -50, y: 10), in: b, minimum: 16) == CGRect(x: 0, y: 10, width: 60, height: 50))
        #expect(Geometry.resize(r, handle: 4, to: CGPoint(x: 0, y: 0), in: b, minimum: 16) == CGRect(x: 20, y: 20, width: 16, height: 16))
        #expect(Geometry.resize(r, handle: 3, to: CGPoint(x: 80, y: 0), in: b, minimum: 16) == CGRect(x: 20, y: 20, width: 60, height: 40))
    }

    @Test func hitTesting() {
        let arrow = Annotation(shape: .arrow(from: .zero, to: CGPoint(x: 100, y: 0)), ink: .red)
        #expect(arrow.isHit(CGPoint(x: 50, y: 5), scale: 1, tolerance: 4) && !arrow.isHit(CGPoint(x: 50, y: 20), scale: 1, tolerance: 4))
        let box = Annotation(shape: .box(CGRect(x: 0, y: 0, width: 100, height: 100)), ink: .red)
        #expect(box.isHit(CGPoint(x: 1, y: 50), scale: 1, tolerance: 4) && !box.isHit(CGPoint(x: 50, y: 50), scale: 1, tolerance: 4))
        let bar = Annotation(shape: .redaction(CGRect(x: 0, y: 0, width: 100, height: 100)), ink: .red)
        #expect(bar.isHit(CGPoint(x: 50, y: 50), scale: 1, tolerance: 4))
        #expect(arrow.moved(by: CGSize(width: 5, height: 6)).shape == .arrow(from: CGPoint(x: 5, y: 6), to: CGPoint(x: 105, y: 6)))
    }
}

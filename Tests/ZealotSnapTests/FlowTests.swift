import AppKit
import SnapCore
import Testing
@testable import ZealotSnap

/// Drives the real overlay and Editor views with mouse and key events on a made-up display.
@Suite(.serialized) final class FlowTests {
    static let size = CGSize(width: 800, height: 600)
    let base = FileManager.default.temporaryDirectory.appending(path: "zs-ui-\(UUID().uuidString)", directoryHint: .isDirectory)
    let pasteboard = NSPasteboard.withUniqueName()
    let model: AppModel
    let screen: CGImage

    init() {
        _ = NSApplication.shared
        UserDefaults.standard.removeObject(forKey: EditSession.inkKey)
        model = AppModel(store: HistoryStore(root: base.appending(path: "History", directoryHint: .isDirectory)), pasteboard: pasteboard)
        screen = Self.picture(scale: 2)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    /// Red and green hold the pixel position, so any crop can be checked against where it came from.
    static func picture(scale: Int) -> CGImage {
        let w = Int(size.width) * scale, h = Int(size.height) * scale
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            bytes[i] = UInt8(x % 251); bytes[i + 1] = UInt8(y % 241); bytes[i + 2] = UInt8((x / 251) * 16 + y / 241)
        } }
        return CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }

    func present(scale: CGFloat = 2, windows: [CGRect] = []) -> OverlayView {
        model.present([FrozenDisplay(id: 1, frame: CGRect(origin: .zero, size: Self.size), scale: scale,
                                     image: scale == 2 ? screen : Self.picture(scale: 1), windows: windows)])
        return model.overlay!.views[0]
    }

    func settle() async { await withCheckedContinuation { c in model.afterWork { DispatchQueue.main.async { c.resume() } } } }

    /// `p` is in the view's own points, top left origin.
    func mouse(_ type: NSEvent.EventType, _ p: CGPoint, in view: NSView, clicks: Int = 1) {
        let event = NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                                       windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        case .leftMouseUp: view.mouseUp(with: event)
        default: view.mouseMoved(with: event)
        }
    }

    func drag(_ a: CGPoint, _ b: CGPoint, in view: NSView) {
        mouse(.leftMouseDown, a, in: view)
        mouse(.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), in: view)
        mouse(.leftMouseDragged, b, in: view)
        mouse(.leftMouseUp, b, in: view)
    }

    func click(_ p: CGPoint, in view: NSView, clicks: Int = 1) {
        mouse(.leftMouseDown, p, in: view, clicks: clicks)
        mouse(.leftMouseUp, p, in: view, clicks: clicks)
    }

    func key(_ code: Int, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code))!
    }

    func pasted() -> CGImage? {
        pasteboard.data(forType: .png).flatMap { NSBitmapImageRep(data: $0)?.cgImage }
    }

    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
        var b = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &b, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return b.prefix(3).map(Int.init)
    }

    // MARK: Selecting

    @Test(arguments: [CGFloat(1), 2]) func dragCopiesExactlyThosePixels(scale: CGFloat) async throws {
        let view = present(scale: scale)
        drag(CGPoint(x: 400, y: 300), CGPoint(x: 100, y: 120), in: view)
        await settle()
        let image = try #require(pasted()), s = Int(scale)
        #expect(image.width == 300 * s && image.height == 180 * s)
        let (x, y) = (100 * s, 120 * s)
        #expect(pixel(image, 0, 0) == [x % 251, y % 241, (x / 251) * 16 + y / 241])
        let (x2, y2) = (400 * s - 1, 300 * s - 1)
        #expect(pixel(image, 300 * s - 1, 180 * s - 1) == [x2 % 251, y2 % 241, (x2 / 251) * 16 + y2 / 241])
        #expect(model.store.records().count == 1 && model.overlay != nil)
    }

    @Test func clickTakesTheFrontWindowClippedToTheScreen() async throws {
        let view = present(windows: [CGRect(x: 100, y: 100, width: 200, height: 150), CGRect(x: 50, y: 50, width: 600, height: 400)])
        mouse(.leftMouseDown, CGPoint(x: 150, y: 150), in: view)
        mouse(.leftMouseDragged, CGPoint(x: 153, y: 151), in: view)
        mouse(.leftMouseUp, CGPoint(x: 153, y: 151), in: view)
        await settle()
        #expect(pasted()?.width == 400 && pasted()?.height == 300)
    }

    @Test func clickOnNothingKeepsSelecting() async {
        let view = present(windows: [CGRect(x: 100, y: 100, width: 50, height: 50)])
        click(CGPoint(x: 500, y: 500), in: view)
        #expect(model.overlay?.session == nil && model.overlay != nil)
    }

    @Test func enterTakesTheWholeScreen() async {
        present().keyDown(with: key(Key.return))
        await settle()
        #expect(pasted()?.width == 1600 && pasted()?.height == 1200)
    }

    @Test func escapeWhileSelectingLeavesTheClipboardAlone() async {
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        let view = present()
        mouse(.leftMouseDown, CGPoint(x: 10, y: 10), in: view)
        mouse(.leftMouseDragged, CGPoint(x: 90, y: 90), in: view)
        view.keyDown(with: key(Key.escape))
        await settle()
        #expect(model.overlay == nil && pasteboard.string(forType: .string) == "before" && model.store.records().isEmpty)
    }

    @Test func dragNeverLeavesTheDisplay() async {
        drag(CGPoint(x: 700, y: 500), CGPoint(x: 5000, y: 5000), in: present())
        await settle()
        #expect(pasted()?.width == 200 && pasted()?.height == 200)
    }

    // MARK: Editing in place

    /// A 400 x 300 pt Capture. Points given to the canvas are Capture points.
    func editing() -> (EditSession, CanvasView) {
        drag(CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 400), in: present())
        return (model.overlay!.session!, model.overlay!.canvas!)
    }

    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x + CanvasView.margin, y: y + CanvasView.margin) }

    @Test func escapeRightAfterACaptureStillFillsTheClipboardFirst() async {
        let (_, canvas) = editing()
        canvas.keyDown(with: key(Key.escape))
        #expect(model.overlay != nil, "waits for the clipboard")
        await settle()
        #expect(model.overlay == nil && pasted()?.width == 800)
    }

    @Test func annotateThenEnterCopiesRenderedImage() async throws {
        let (session, canvas) = editing()
        session.tool = .redaction
        drag(at(50, 50), at(150, 100), in: canvas)
        #expect(session.edits.annotations.first?.shape == .redaction(CGRect(x: 100, y: 100, width: 200, height: 100)))
        canvas.keyDown(with: key(Key.return))
        await settle()
        let image = try #require(pasted())
        #expect(pixel(image, 100, 100) == [0, 0, 0] && pixel(image, 299, 199) == [0, 0, 0] && pixel(image, 300, 150) != [0, 0, 0])
        #expect(model.overlay == nil && model.store.records().first?.edits == session.edits)
        let original = try #require(model.store.original(session.id))
        #expect(pixel(original, 150, 150) != [0, 0, 0], "the original is kept")
    }

    @Test func escapeKeepsEditsButNotInTheClipboard() async {
        let (session, canvas) = editing()
        await settle()
        let count = pasteboard.changeCount
        session.tool = .box
        drag(at(10, 10), at(60, 60), in: canvas)
        canvas.keyDown(with: key(Key.escape))
        await settle()
        #expect(pasteboard.changeCount == count && model.store.records().first?.edits.annotations.count == 1)
    }

    @Test func everyDragToolDraws() {
        let (session, canvas) = editing()
        for tool in [Tool.arrow, .pen, .box, .redaction, .spotlight] {
            session.tool = tool
            let before = session.edits.annotations.count
            drag(at(40, 200), at(140, 260), in: canvas)
            #expect(session.edits.annotations.count == before + 1, "\(tool)")
        }
    }

    @Test func stepsNumberUndoAndDelete() {
        let (session, canvas) = editing()
        session.tool = .step
        for x in [50, 150, 250] { click(at(CGFloat(x), 50), in: canvas) }
        #expect(session.edits.annotations.count == 3)
        click(at(150, 50), in: canvas)
        #expect(session.edits.annotations.count == 3, "a click on a Step selects it")
        canvas.keyDown(with: key(Key.delete))
        #expect(session.edits.annotations.map { session.edits.stepNumber(of: $0.id) } == [1, 2])
        #expect(canvas.performKeyEquivalent(with: key(6, .command)))
        #expect(session.edits.annotations.count == 3)
        #expect(canvas.performKeyEquivalent(with: key(6, [.command, .shift])))
        #expect(session.edits.annotations.count == 2)
    }

    @Test func textEnterEndsTypingBeforeClosing() async {
        let (session, canvas) = editing()
        session.tool = .text
        click(at(100, 100), in: canvas)
        #expect(canvas.isTyping)
        let field = canvas.subviews.compactMap { $0 as? NSTextField }.first!
        field.stringValue = "กดตรงนี้"
        _ = canvas.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(!canvas.isTyping && model.overlay != nil)
        guard case .text(_, let string) = session.edits.annotations.first?.shape else { Issue.record("no text"); return }
        #expect(string == "กดตรงนี้")
        click(at(110, 100), in: canvas)
        #expect(canvas.isTyping, "a click on text opens it again")
        canvas.subviews.compactMap { $0 as? NSTextField }.first!.stringValue = ""
        canvas.endText()
        #expect(session.edits.annotations.isEmpty)
    }

    @Test func escapeWhileTypingKeepsTheText() async {
        let (session, canvas) = editing()
        session.tool = .text
        click(at(100, 100), in: canvas)
        let field = canvas.subviews.compactMap { $0 as? NSTextField }.first!
        field.stringValue = "note"
        _ = canvas.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
        await settle()
        #expect(model.overlay == nil && model.store.records().first?.edits == session.edits && session.edits.annotations.count == 1)
    }

    @Test func cropHandlesStayInsideTheCapture() async {
        let (session, canvas) = editing()
        drag(at(0, 0), at(100, 50), in: canvas)
        #expect(session.edits.crop == CGRect(x: 200, y: 100, width: 600, height: 500))
        drag(at(100, 50), at(-300, -300), in: canvas)
        #expect(session.edits.crop == nil, "back to the whole Capture")
        session.tool = .crop
        drag(at(50, 50), at(250, 150), in: canvas)
        canvas.keyDown(with: key(Key.return))
        await settle()
        #expect(pasted()?.width == 400 && pasted()?.height == 200)
    }

    @Test func moveAndReshapeSelected() {
        let (session, canvas) = editing()
        session.tool = .box
        drag(at(50, 50), at(150, 100), in: canvas)
        drag(at(100, 50), at(110, 70), in: canvas)
        #expect(session.selected?.shape == .box(CGRect(x: 100, y: 140, width: 200, height: 60)), "the top middle handle moves the top edge only")
        drag(at(50, 85), at(70, 95), in: canvas)
        #expect(session.selected?.shape == .box(CGRect(x: 140, y: 140, width: 160, height: 60)))
        click(at(60, 50), in: canvas)
        session.tool = nil
        drag(at(90, 70), at(100, 90), in: canvas)
        #expect(session.selected?.shape == .box(CGRect(x: 160, y: 180, width: 160, height: 60)), "dragging the line moves it")
    }

    @Test func clickOutsideDoesNothing() {
        _ = editing()
        click(CGPoint(x: 5, y: 590), in: model.overlay!.views[0])
        #expect(model.overlay != nil && model.store.records().count <= 1)
    }

    @Test func displayChangeCancelsOrCloses() async {
        _ = present()
        model.screensChanged(to: [CGRect(origin: .zero, size: Self.size)])
        #expect(model.overlay != nil, "the same displays change nothing")
        model.screensChanged(to: [])
        #expect(model.overlay == nil && pasteboard.data(forType: .png) == nil)
        _ = editing()
        model.screensChanged(to: [])
        await settle()
        #expect(model.overlay == nil && pasted() != nil && model.store.records().count == 1)
    }

    @Test func unwritableHistoryStillCopies() async throws {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try Data().write(to: base.appending(path: "History"))
        let (session, canvas) = editing()
        session.tool = .box
        drag(at(50, 50), at(150, 100), in: canvas)
        await settle()
        #expect(pasted()?.width == 800)
        canvas.keyDown(with: key(Key.return))
        await settle()
        #expect(model.overlay == nil && pasted() != nil)
    }

    // MARK: History and Editor

    @Test func reopenEditCopyDragAndDelete() async throws {
        let (session, canvas) = editing()
        session.tool = .redaction
        drag(at(10, 10), at(100, 100), in: canvas)
        canvas.keyDown(with: key(Key.escape))
        await settle()
        await settle()
        let record = try #require(model.records.first)
        let url = try #require(model.dragFile(record))
        let dragged = try #require(NSBitmapImageRep(data: Data(contentsOf: url))?.cgImage)
        #expect(pixel(dragged, 50, 50) == [0, 0, 0] && url.pathExtension == "png")
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())

        model.edit(record)
        let editor = try #require(model.editors[record.id])
        editor.layoutIfNeeded()
        editor.session.tool = .step
        click(editor.canvas.toView(CGPoint(x: 400, y: 300)), in: editor.canvas)
        #expect(editor.session.edits.annotations.last?.shape == .step(CGPoint(x: 400, y: 300)))
        editor.canvas.keyDown(with: key(Key.return))
        await settle()
        #expect(model.editors.isEmpty && model.store.records().first?.edits.annotations.count == 2)
        #expect(pixel(try #require(pasted()), 50, 50) == [0, 0, 0])

        model.delete(record)
        await settle()
        #expect(model.store.records().isEmpty)
    }

    // MARK: Small pieces

    @Test func shortcuts() {
        #expect(Shortcut.standard.title == "⇧⌘2" && !Shortcut.standard.isUsedByMacOS)
        #expect(Shortcut(event: key(0)) == nil && Shortcut(event: key(0, .shift)) == nil)
        #expect(Shortcut(event: key(0, .option))?.title == "⌥A")
        #expect(Shortcut(event: key(96))?.title == "F5")
    }

    @Test func historyLabels() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 15, minute: 42))!
        func label(_ day: Int, _ hour: Int) -> String {
            HistoryCell.label(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: 3)), now: now, calendar: calendar)
        }
        #expect([label(20, 9), label(19, 23), label(18, 1), label(12, 1)] == ["09:03", "Yesterday", "Fri", "12 Dec"])
    }
}

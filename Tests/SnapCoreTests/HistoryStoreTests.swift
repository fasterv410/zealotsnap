import CoreGraphics
import Foundation
import Testing
@testable import SnapCore

@Suite final class HistoryStoreTests {
    let base = FileManager.default.temporaryDirectory.appending(path: "zs-\(UUID().uuidString)", directoryHint: .isDirectory)
    @Test func standardFolderIsInPictures() {
        #expect(HistoryStore.standard().root.path == FileManager.default.homeDirectoryForCurrentUser.path + "/Pictures/ZealotSnap")
    }

    var store: HistoryStore { HistoryStore(root: base.appending(path: "History", directoryHint: .isDirectory)) }
    let day: TimeInterval = 86_400
    deinit { try? FileManager.default.removeItem(at: base) }

    @discardableResult func add(age: TimeInterval = 0, edits: Edits = Edits()) throws -> String {
        let date = Date().addingTimeInterval(-age), id = HistoryStore.newID(at: date)
        try store.add(id: id, png: PNG.encode(noise(20, 10), scale: 2)!, scale: 2, edits: edits, createdAt: date)
        return id
    }
    func sidecar(_ id: String) -> URL { store.root.appending(path: "\(id)/edits.json") }

    @Test func savesAndReopensEveryShape() throws {
        let p = CGPoint(x: 1.5, y: 2), r = CGRect(x: 1, y: 2, width: 3, height: 4)
        let shapes: [Annotation.Shape] = [.arrow(from: p, to: .zero), .pen([p, p]), .box(r), .text(origin: p, string: "ทดสอบ\n\"x\""), .redaction(r), .spotlight(r), .step(p)]
        let edits = Edits(annotations: shapes.map { Annotation(shape: $0, ink: .blue) }, crop: r)
        let id = try add()
        let before = try Data(contentsOf: store.root.appending(path: "\(id)/original.png"))
        try store.save(edits, to: id)
        let record = try #require(store.records().first)
        #expect(record.edits == edits && record.scale == 2 && record.id == id)
        #expect(try Data(contentsOf: store.root.appending(path: "\(id)/original.png")) == before)
    }

    @Test func newestFirst() throws {
        let old = try add(age: 5), new = try add()
        #expect(store.records().map(\.id) == [new, old])
    }

    @Test func purgeOnlyDeletesCapturesPastThirtyDays() throws {
        let young = try add(age: 29.9 * day), old = try add(age: 30.1 * day), open = try add(age: 40 * day), future = try add(age: -5 * day)
        let files = FileManager.default
        let outside = base.appending(path: "keep.txt"), stray = store.root.appending(path: "my notes", directoryHint: .isDirectory)
        try Data("x".utf8).write(to: outside)
        try files.createDirectory(at: stray, withIntermediateDirectories: true)
        // A link named like an expired Capture must not take its target with it.
        let target = base.appending(path: "target", directoryHint: .isDirectory)
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        try PNG.encode(noise(4, 4), scale: 1)!.write(to: target.appending(path: "original.png"))
        try files.createSymbolicLink(at: store.root.appending(path: HistoryStore.newID(at: Date(timeIntervalSinceNow: -60 * day))), withDestinationURL: target)

        let gone = store.purge(keeping: [open])
        #expect(gone.contains(old) && !gone.contains(young) && !gone.contains(open) && !gone.contains(future))
        #expect(Set(store.records().map(\.id)) == [young, open, future])
        #expect(files.fileExists(atPath: outside.path) && files.fileExists(atPath: stray.path))
        #expect(files.fileExists(atPath: target.appending(path: "original.png").path))
    }

    @Test func fileDatesDoNotMatter() throws {
        let id = try add()
        try FileManager.default.setAttributes([.creationDate: Date.distantPast, .modificationDate: Date.distantPast], ofItemAtPath: sidecar(id).path)
        #expect(store.purge().isEmpty)
    }

    @Test func damagedSidecarOpensFromOriginalAndIsKept() throws {
        let id = try add(age: 2 * day), broken = Data("{oops".utf8)
        try broken.write(to: sidecar(id))
        let record = try #require(store.records().first)
        #expect(record.edits.isEmpty && record.scale == 2)
        #expect(abs(record.createdAt!.timeIntervalSinceNow + 2 * day) < 5)
        #expect(store.purge().isEmpty)
        #expect(try Data(contentsOf: sidecar(id)) == broken)

        try store.save(Edits(crop: CGRect(x: 0, y: 0, width: 5, height: 5)), to: id)
        #expect(store.records().first?.edits.crop != nil)
        let kept = try FileManager.default.contentsOfDirectory(at: store.root.appending(path: id), includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("edits.damaged") }
        #expect(try Data(contentsOf: #require(kept)) == broken)
    }

    @Test func failedAddLeavesNothing() throws {
        try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: store.root.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: store.root.path) }
        #expect(throws: (any Error).self) { try self.add() }
        #expect(store.records().isEmpty)
    }

    @Test func clearAndUsage() throws {
        try add(); try add()
        #expect(store.usage().count == 2 && store.usage().bytes > 0)
        try store.clear()
        #expect(store.usage().count == 0)
    }

    @Test func historyIsPrivateToTheUser() throws {
        try add()
        let mode = try FileManager.default.attributesOfItem(atPath: store.root.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }
}

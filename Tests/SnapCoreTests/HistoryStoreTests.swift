import CoreGraphics
import Foundation
import Testing
@testable import SnapCore

@Suite final class HistoryStoreTests {
    let base = FileManager.default.temporaryDirectory.appending(path: "zs-\(UUID().uuidString)", directoryHint: .isDirectory)
    let files = FileManager.default
    let png = PNG.encode(noise(20, 10), scale: 2)!
    let day: TimeInterval = 86_400
    var store: HistoryStore { HistoryStore(root: base.appending(path: "History", directoryHint: .isDirectory)) }
    deinit { try? FileManager.default.removeItem(at: base) }

    @discardableResult func add(age: TimeInterval = 0) throws -> String {
        let date = Date().addingTimeInterval(-age), id = store.newID(at: date)
        try store.save(png, as: id, createdAt: date)
        return id
    }

    @Test func standardFolderIsInPictures() {
        #expect(HistoryStore.standard().root.path == files.homeDirectoryForCurrentUser.path + "/Pictures/ZealotSnap")
    }

    @Test func namesUseTheBuddhistYear() throws {
        let zone = TimeZone(identifier: "Asia/Bangkok")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func name(_ hour: Int) -> String {
            store.newID(at: calendar.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: hour, minute: 30, second: 23))!, timeZone: zone)
        }
        #expect(name(16) == "Screen Shot 2569-10-05 at 4.30.23 PM.png")
        #expect(name(0) == "Screen Shot 2569-10-05 at 12.30.23 AM.png")
        try store.save(png, as: name(16), createdAt: Date())
        #expect(name(16) == "Screen Shot 2569-10-05 at 4.30.23 PM 2.png")
    }

    @Test func theFolderHoldsOnlyTheImages() throws {
        let id = try add()
        try store.save(png, as: id, createdAt: Date())
        #expect(try files.contentsOfDirectory(atPath: store.root.path) == [id])
        #expect(PNG.decode(store.url(id))?.scale == 2)
    }

    @Test func newestFirst() throws {
        let old = try add(age: 5), new = try add()
        #expect(store.records().map(\.id) == [new, old])
    }

    @Test func purgeOnlyDeletesCapturesPastThirtyDays() throws {
        let young = try add(age: 29.9 * day), old = try add(age: 30.1 * day), open = try add(age: 40 * day), future = try add(age: -5 * day)
        #expect(store.purge(keeping: open) == [old])
        #expect(Set(store.records().map(\.id)) == [young, open, future])
    }

    @Test func filesOfTheUserAreNeverTouched() throws {
        try add(age: 40 * day)
        let mine = "Screen Shot 2560-10-05 at 4.30.23 PM.png"
        try png.write(to: store.url(mine))
        try files.setAttributes([.creationDate: Date.distantPast, .modificationDate: Date.distantPast], ofItemAtPath: store.url(mine).path)
        // A link to one of the app's files elsewhere must not count as the app's.
        let target = base.appending(path: "target.png")
        try files.copyItem(at: store.url(store.records()[0].id), to: target)
        try files.createSymbolicLink(at: store.url("link.png"), withDestinationURL: target)

        #expect(throws: (any Error).self) { try self.store.save(self.png, as: mine, createdAt: Date()) }
        try store.delete(mine)
        store.purge()
        try store.clear()
        #expect(store.records().isEmpty)
        #expect(Set(try files.contentsOfDirectory(atPath: store.root.path)) == [mine, "link.png"])
        #expect(files.fileExists(atPath: target.path))
    }

    @Test func fileDatesDoNotMatter() throws {
        let id = try add()
        try files.setAttributes([.creationDate: Date.distantPast, .modificationDate: Date.distantPast], ofItemAtPath: store.url(id).path)
        #expect(store.purge().isEmpty && store.records().map(\.id) == [id])
    }

    @Test func renamedAndDuplicatedCapturesAreKept() throws {
        let id = try add(age: 40 * day), kept: Set = ["ใบเสร็จ.png", "copy.png"]
        try files.copyItem(at: store.url(id), to: store.url("copy.png"))
        try files.copyItem(at: store.url(id), to: store.url("ใบเสร็จ.png"))
        #expect(store.purge() == [id])
        try store.clear()
        #expect(Set(try files.contentsOfDirectory(atPath: store.root.path)) == kept)
    }

    @Test func draftsLeftByACrashAreRemoved() throws {
        let id = try add(age: 2 * 3600)
        try files.copyItem(at: store.url(id), to: store.url(".draft-x.png"))
        store.purge()
        #expect(try files.contentsOfDirectory(atPath: store.root.path) == [id])
    }

    @Test func failedSaveLeavesNothing() throws {
        try files.createDirectory(at: store.root, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: store.root.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: store.root.path) }
        #expect(throws: (any Error).self) { try self.add() }
        #expect(store.records().isEmpty)
    }

    @Test func clearAndUsage() throws {
        try add(); try add(age: 60)
        #expect(store.usage().count == 2 && store.usage().bytes == png.count * 2)
        try store.clear()
        #expect(store.usage().count == 0)
    }

    @Test func historyIsPrivateToTheUser() throws {
        try add()
        #expect(try files.attributesOfItem(atPath: store.root.path)[.posixPermissions] as? Int == 0o700)
    }
}

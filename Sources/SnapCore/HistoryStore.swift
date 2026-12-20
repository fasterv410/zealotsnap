import Foundation

public struct CaptureRecord: Identifiable, Equatable, Sendable {
    /// The file name.
    public let id: String
    public let createdAt: Date
    public let modifiedAt: Date
}

/// A folder of flat PNG files. Files the app wrote carry their capture time and name in an extended
/// attribute, so anything else in the folder is never listed, replaced or deleted. That includes a capture the
/// user renamed or duplicated to keep.
public struct HistoryStore: Sendable {
    public static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    static let attribute = "com.nonserx.zealot-snap.captured"

    public let root: URL

    public init(root: URL) { self.root = root }

    public static func standard() -> HistoryStore {
        HistoryStore(root: .picturesDirectory.appending(path: "ZealotSnap", directoryHint: .isDirectory))
    }

    public func url(_ id: String) -> URL { root.appending(path: id, directoryHint: .notDirectory) }

    // MARK: Reading

    /// Newest first.
    public func records() -> [CaptureRecord] {
        names().filter { !$0.hasPrefix(".") }.compactMap { name in
            guard let created = Self.captured(url(name)) else { return nil }
            let modified = try? FileManager.default.attributesOfItem(atPath: url(name).path)[.modificationDate] as? Date
            return CaptureRecord(id: name, createdAt: created, modifiedAt: modified ?? created)
        }.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }

    public func usage() -> (count: Int, bytes: Int) {
        let records = records()
        return (records.count, records.reduce(0) { $0 + ((try? url($1.id).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) })
    }

    private func names() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] }

    // MARK: Writing

    /// Written to a hidden file and then renamed, so a crash never leaves half an image. Replaces an earlier save of the same Capture.
    public func save(_ png: Data, as id: String, createdAt: Date) throws {
        let files = FileManager.default, target = url(id)
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if files.fileExists(atPath: target.path), Self.captured(target) == nil { throw CocoaError(.fileWriteFileExists) }
        let draft = url(".draft-\(UUID().uuidString).png")
        do {
            try png.write(to: draft)
            try Self.mark(draft, createdAt, as: id)
            guard rename(draft.path, target.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } catch {
            try? files.removeItem(at: draft)
            throw error
        }
    }

    public func delete(_ id: String) throws {
        guard Self.captured(url(id)) != nil else { return }
        try FileManager.default.removeItem(at: url(id))
    }

    public func clear() throws {
        for record in records() { try delete(record.id) }
    }

    /// Deletes Captures older than 30 days and drafts left by a crash.
    @discardableResult
    public func purge(now: Date = Date(), keeping open: String? = nil) -> [String] {
        for name in names() where name.hasPrefix(".draft-") {
            if let date = Self.attribute(of: url(name))?.date, now.timeIntervalSince(date) > 3600 { try? FileManager.default.removeItem(at: url(name)) }
        }
        return records().filter { $0.id != open && now.timeIntervalSince($0.createdAt) > Self.lifetime }.map(\.id).filter { (try? delete($0)) != nil }
    }

    // MARK: Names

    /// "Screen Shot 2569-10-05 at 4.30.23 PM.png", with the Buddhist year. Adds a number when the name is taken.
    public func newID(at date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .buddhist)
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd 'at' h.mm.ss a"
        let name = "Screen Shot \(f.string(from: date))"
        var id = "\(name).png", number = 2
        while FileManager.default.fileExists(atPath: url(id).path) {
            id = "\(name) \(number).png"
            number += 1
        }
        return id
    }

    // MARK: Extended attribute

    private static func mark(_ url: URL, _ date: Date, as name: String) throws {
        let value = Data("\(date.timeIntervalSince1970)/\(name)".utf8)
        let status = value.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// When the app captured this file, or nil if the file is not the app's.
    static func captured(_ url: URL) -> Date? {
        attribute(of: url).flatMap { $0.name == url.lastPathComponent ? $0.date : nil }
    }

    private static func attribute(of url: URL) -> (date: Date, name: String)? {
        var buffer = [UInt8](repeating: 0, count: 512)
        let count = getxattr(url.path, attribute, &buffer, buffer.count, 0, XATTR_NOFOLLOW)
        guard count > 0 else { return nil }
        let parts = String(decoding: buffer.prefix(count), as: UTF8.self).split(separator: "/", maxSplits: 1)
        guard parts.count == 2, let time = Double(parts[0]) else { return nil }
        return (Date(timeIntervalSince1970: time), String(parts[1]))
    }
}

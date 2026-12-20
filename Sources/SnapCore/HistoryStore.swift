import CoreGraphics
import Foundation

public struct CaptureRecord: Identifiable, Equatable, Sendable {
    public let id: String
    public let createdAt: Date?
    public let scale: CGFloat
    public let edits: Edits
}

/// One folder per Capture: `original.png`, never changed, and `edits.json`.
public struct HistoryStore: Sendable {
    public static let lifetime: TimeInterval = 30 * 24 * 60 * 60

    struct Sidecar: Codable {
        var version = 1
        var createdAt: Date
        var scale: CGFloat
        var edits: Edits
    }

    public let root: URL

    public init(root: URL) { self.root = root }

    public static func standard() -> HistoryStore {
        HistoryStore(root: .picturesDirectory.appending(path: "ZealotSnap", directoryHint: .isDirectory))
    }

    // MARK: Reading

    public func records() -> [CaptureRecord] {
        ids().map { id in
            if let sidecar = sidecar(id) {
                return CaptureRecord(id: id, createdAt: sidecar.createdAt, scale: sidecar.scale, edits: sidecar.edits)
            }
            return CaptureRecord(id: id, createdAt: Self.date(of: id), scale: PNG.scale(of: originalURL(id)), edits: Edits())
        }
    }

    /// Newest first. Ignores anything in the folder that this app did not name.
    func ids() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter { Self.date(of: $0) != nil && FileManager.default.fileExists(atPath: originalURL($0).path) }.sorted(by: >)
    }

    public func original(_ id: String) -> CGImage? { PNG.decode(originalURL(id))?.image }

    public func usage() -> (count: Int, bytes: Int) {
        let ids = ids()
        let bytes = ids.reduce(0) { total, id in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder(id), includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return total + files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
        return (ids.count, bytes)
    }

    // MARK: Writing

    /// Written to a hidden folder and then renamed, so a crash never leaves half a Capture in History.
    /// A Capture with the same id is replaced whole, so its edits always match its original.
    public func add(id: String, png: Data, scale: CGFloat, edits: Edits, createdAt: Date) throws {
        let files = FileManager.default
        let owner: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: owner)
        let draft = root.appending(path: ".draft-\(id)", directoryHint: .isDirectory)
        do {
            try files.createDirectory(at: draft, withIntermediateDirectories: false, attributes: owner)
            try png.write(to: draft.appending(path: "original.png"))
            try Self.encode(Sidecar(createdAt: createdAt, scale: scale, edits: edits)).write(to: draft.appending(path: "edits.json"))
            if files.fileExists(atPath: folder(id).path) {
                _ = try files.replaceItemAt(folder(id), withItemAt: draft, options: .usingNewMetadataOnly)
            } else {
                try files.moveItem(at: draft, to: folder(id))
            }
        } catch {
            try? files.removeItem(at: draft)
            throw error
        }
    }

    /// A sidecar that cannot be read is kept beside the new one, never overwritten.
    public func save(_ edits: Edits, to id: String) throws {
        let url = sidecarURL(id)
        var next: Sidecar
        if let current = sidecar(id) {
            next = current
            next.edits = edits
        } else {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.moveItem(at: url, to: folder(id).appending(path: "edits.damaged-\(UUID().uuidString).json"))
            }
            next = Sidecar(createdAt: Self.date(of: id) ?? Date(), scale: PNG.scale(of: originalURL(id)), edits: edits)
        }
        try Self.encode(next).write(to: url, options: .atomic)
    }

    public func delete(_ id: String) throws {
        guard Self.date(of: id) != nil else { return }
        try FileManager.default.removeItem(at: folder(id))
    }

    public func clear() throws {
        for id in ids() { try delete(id) }
    }

    /// Deletes Captures older than 30 days and drafts left by a crash.
    @discardableResult
    public func purge(now: Date = Date(), keeping open: Set<String> = []) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in names where name.hasPrefix(".draft-") {
            guard let date = Self.date(of: String(name.dropFirst(7))), now.timeIntervalSince(date) > 3600 else { continue }
            try? FileManager.default.removeItem(at: root.appending(path: name))
        }
        let expired = ids().filter { id in
            guard !open.contains(id), let created = sidecar(id)?.createdAt ?? Self.date(of: id) else { return false }
            return now.timeIntervalSince(created) > Self.lifetime
        }
        return expired.filter { (try? delete($0)) != nil }
    }

    // MARK: Names

    /// Sortable UTC time plus a random suffix. Also dates a Capture whose sidecar is unreadable.
    public static func newID(at date: Date = Date()) -> String {
        formatter.string(from: date) + "-" + UUID().uuidString.prefix(8)
    }

    static func date(of id: String) -> Date? {
        guard id.wholeMatch(of: /\d{8}-\d{6}-\d{3}-[0-9A-F]{8}/) != nil else { return nil }
        return formatter.date(from: String(id.dropLast(9)))
    }

    /// DateFormatter is safe to share between threads once set up.
    private static let formatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f
    }()

    private func folder(_ id: String) -> URL { root.appending(path: id, directoryHint: .isDirectory) }
    private func originalURL(_ id: String) -> URL { folder(id).appending(path: "original.png") }
    private func sidecarURL(_ id: String) -> URL { folder(id).appending(path: "edits.json") }

    private func sidecar(_ id: String) -> Sidecar? {
        guard let data = try? Data(contentsOf: sidecarURL(id)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let value = try? decoder.decode(Sidecar.self, from: data), value.version == 1, value.scale > 0 else { return nil }
        return value
    }

    private static func encode(_ value: Sidecar) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }
}

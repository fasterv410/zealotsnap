import AppKit
import Observation
import os
import SnapCore
import SwiftUI

@Observable
final class AppModel {
    @ObservationIgnored let store: HistoryStore
    @ObservationIgnored private let pasteboard: NSPasteboard
    private(set) var records: [CaptureRecord] = []
    private(set) var thumbnails: [String: Thumbnail] = [:]
    private(set) var shortcut = Shortcut.load()
    private(set) var shortcutProblem: String?

    struct Thumbnail {
        let edits: Edits
        let image: CGImage
    }

    static let menuLimit = 12

    @ObservationIgnored private(set) var overlay: Overlay?
    @ObservationIgnored private(set) var editors: [String: EditorWindow] = [:]
    @ObservationIgnored private var freezeStart: ContinuousClock.Instant?
    @ObservationIgnored private var isClosing = false
    /// Captures that could not be written to History. Their edits have nowhere to go.
    @ObservationIgnored private var unsaved: Set<String> = []
    @ObservationIgnored private var hotKey: HotKey?
    /// Thumbnails on their way, so a reload does not start them again.
    @ObservationIgnored private var drawing: [String: Edits] = [:]
    @ObservationIgnored private var purgeTimer: Timer?
    @ObservationIgnored private let hud = HUD()
    @ObservationIgnored private var windows: [String: NSWindow] = [:]

    /// Everything that encodes or touches History runs here in order, so edits never land before their Capture
    /// and closing the overlay can wait for the clipboard.
    @ObservationIgnored private let work = DispatchQueue(label: "history", qos: .userInitiated)
    @ObservationIgnored private let thumbnailQueue = DispatchQueue(label: "thumbnails", qos: .utility)
    @ObservationIgnored private let log = Logger(subsystem: "com.nonserx.zealot-snap", category: "capture")

    init(store: HistoryStore = .standard(), pasteboard: NSPasteboard = .general) {
        self.store = store
        self.pasteboard = pasteboard
    }

    // MARK: Lifecycle

    func start() {
        try? FileManager.default.removeItem(at: Self.dragFolder)
        hotKey = HotKey { [weak self] in self?.capture() }
        activateShortcut()
        purge()
        purgeTimer = .scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.purge() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged(to: NSScreen.screens.map(\.frame)) }
        }
        if !ScreenFreezer.isAllowed { showPermission() } else if shortcutProblem != nil { showSettings() }
    }

    func stop() {
        overlay?.canvas?.endText()
        for editor in editors.values { editor.canvas.endText() }
        work.sync {}
    }

    /// Runs `body` on the main thread after all queued work, including its clipboard writes.
    func afterWork(_ body: @escaping @MainActor () -> Void) {
        work.async { DispatchQueue.main.async { body() } }
    }

    // MARK: Capture

    func capture() {
        let begin = ContinuousClock.now
        // A capture that macOS never answers must not block the shortcut for good.
        guard overlay == nil, freezeStart.map({ begin - $0 > .seconds(10) }) ?? true else { return }
        guard ScreenFreezer.isAllowed else { return showPermission() }
        freezeStart = begin
        Task {
            defer { if freezeStart == begin { freezeStart = nil } }
            do {
                let displays = try await ScreenFreezer.freeze()
                guard freezeStart == begin, overlay == nil else { return }
                let screens = NSScreen.screens.map(\.frame)
                guard displays.allSatisfy({ screens.contains($0.frame) }) else { return hud.show("Displays changed. Try again.", isError: true) }
                guard !displays.isEmpty else { return hud.show("No display to capture.", isError: true) }
                present(displays)
                log.notice("Overlay shown in \((ContinuousClock.now - begin) / .milliseconds(1), format: .fixed(precision: 0)) ms")
            } catch {
                log.error("Capture failed: \(error.localizedDescription)")
                hud.show("Could not capture the screen. \(error.localizedDescription)", isError: true)
            }
        }
    }

    func present(_ displays: [FrozenDisplay]) {
        let overlay = Overlay(displays)
        overlay.onSelect = { [weak self] in self?.take($1, from: $0) }
        overlay.onCancel = { [weak self] in self?.closeOverlay() }
        overlay.onEscape = { [weak self] in self?.finish() }
        overlay.onDone = { [weak self] in self?.copyAndFinish() }
        self.overlay = overlay
        isClosing = false
        overlay.show()
    }

    private func take(_ selection: CGRect, from display: FrozenDisplay) -> EditSession? {
        let size = CGSize(width: display.image.width, height: display.image.height)
        let now = Date()
        let session = EditSession(
            id: HistoryStore.newID(at: now), createdAt: now, source: display.image,
            area: Geometry.pixels(selection, scale: display.scale, image: size), scale: display.scale
        )
        saveOnCommit(session)
        keep(session)
        return session
    }

    /// Copies what the frame shows and writes it to History, after a Selection and each time the frame moves.
    private func keep(_ session: EditSession) {
        let store = store, id = session.id, scale = session.scale, createdAt = session.createdAt
        let image = session.image, edits = session.edits
        session.copiedEdits = edits
        work.async {
            guard let original = PNG.encode(image, scale: scale),
                  let copy = edits.isEmpty ? original : Self.png(image, edits: edits, scale: scale) else {
                return DispatchQueue.main.async { self.unsaved.insert(id); self.tell("Could not copy this capture.", isError: true) }
            }
            DispatchQueue.main.async {
                self.copy(copy)
                self.tell("Copied. Press esc, then paste")
            }
            do {
                try store.add(id: id, png: original, scale: scale, edits: edits, createdAt: createdAt)
                DispatchQueue.main.async { self.unsaved.remove(id) }
            } catch {
                // An older frame must not stay behind, as later edits would land in the wrong place on it.
                try? store.delete(id)
                let reason = Self.reason(error)
                DispatchQueue.main.async {
                    self.unsaved.insert(id)
                    self.tell("Copied, but not kept in History. \(reason)", isError: true)
                }
            }
            DispatchQueue.main.async { self.reload(redrawing: id) }
        }
    }

    /// Esc after a capture. Waits until the clipboard holds the image, so a paste right after always works.
    private func finish() {
        guard !isClosing else { return }
        isClosing = true
        overlay?.canvas?.endText()
        let isExposed = overlay?.session?.isClipboardMissingRedaction == true
        afterWork {
            self.closeOverlay()
            if isExposed { self.hud.show("The clipboard still has the image without redaction", isError: true) }
        }
    }

    private func copyAndFinish() {
        guard !isClosing, let session = overlay?.session else { return }
        isClosing = true
        overlay?.canvas?.endText()
        copyRendered(session) { self.closeOverlay() }
    }

    private func closeOverlay() {
        overlay?.close()
        overlay = nil
        isClosing = false
    }

    func screensChanged(to frames: [CGRect]) {
        guard let overlay, Set(overlay.frames.map(NSStringFromRect)) != Set(frames.map(NSStringFromRect)) else { return }
        overlay.session == nil ? closeOverlay() : finish()
    }

    // MARK: Rendered Image

    private func copy(_ png: Data) {
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
    }

    func copyRendered(_ session: EditSession, then done: @escaping @MainActor () -> Void = {}) {
        let image = session.image, edits = session.edits, scale = session.scale
        work.async {
            let png = Self.png(image, edits: edits, scale: scale)
            DispatchQueue.main.async {
                done()
                guard let png else { return self.tell("Could not copy this capture.", isError: true) }
                self.copy(png)
                self.tell(edits.isEmpty ? "Copied" : "Copied with edits")
            }
        }
    }

    func copyRendered(_ record: CaptureRecord) {
        let store = store
        work.async {
            let png = store.original(record.id).flatMap { Self.png($0, edits: record.edits, scale: record.scale) }
            DispatchQueue.main.async {
                guard let png else { return self.tell("Could not open this capture.", isError: true) }
                self.copy(png)
                self.tell(record.edits.isEmpty ? "Copied" : "Copied with edits")
            }
        }
    }

    nonisolated private static func png(_ image: CGImage, edits: Edits, scale: CGFloat) -> Data? {
        Renderer.render(image, edits: edits, scale: scale).flatMap { PNG.encode($0, scale: scale) }
    }

    static let dragFolder = FileManager.default.temporaryDirectory.appending(path: "Zealot Snap", directoryHint: .isDirectory)

    /// A PNG file to drag into another app. Files stay until the next launch, as the other app may still be reading.
    func dragFile(_ record: CaptureRecord) -> URL? {
        guard let image = store.original(record.id), let png = Self.png(image, edits: record.edits, scale: record.scale) else { return nil }
        let folder = Self.dragFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let url = folder.appending(path: Self.fileName(record.createdAt))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try png.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    static func fileName(_ date: Date?) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Zealot Snap \(f.string(from: date ?? Date())).png"
    }

    func export(_ session: EditSession, from window: NSWindow) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = Self.fileName(session.createdAt)
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            let image = session.image, edits = session.edits, scale = session.scale
            self.work.async {
                var problem: String?
                do {
                    guard let png = Self.png(image, edits: edits, scale: scale) else { throw CocoaError(.fileWriteUnknown) }
                    try png.write(to: url, options: .atomic)
                } catch { problem = Self.reason(error) }
                let message = problem.map { "Not exported. \($0)" } ?? "Exported"
                DispatchQueue.main.async { [problem] in self.tell(message, isError: problem != nil) }
            }
        }
    }

    // MARK: History

    private func saveOnCommit(_ session: EditSession) {
        let store = store, id = session.id
        session.onCommit = { [weak self, weak session] moved in
            guard let self, let session else { return }
            if moved { return keep(session) }
            let edits = session.edits
            work.async {
                do {
                    try store.save(edits, to: id)
                } catch {
                    let reason = Self.reason(error)
                    DispatchQueue.main.async {
                        if !self.unsaved.contains(id) { self.tell("Edits not kept in History. \(reason)", isError: true) }
                    }
                }
                DispatchQueue.main.async { self.reload() }
            }
        }
    }

    /// Pass `redrawing` when an original changed, as its thumbnail is then out of date even with the same edits.
    func reload(redrawing id: String? = nil) {
        let store = store
        work.async {
            let records = store.records()
            DispatchQueue.main.async {
                self.records = records
                if let id { self.thumbnails[id] = nil; self.drawing[id] = nil }
                let shown = records.prefix(Self.menuLimit)
                self.thumbnails = self.thumbnails.filter { key, _ in shown.contains { $0.id == key } }
                for record in shown where self.thumbnails[record.id]?.edits != record.edits && self.drawing[record.id] != record.edits { self.makeThumbnail(record) }
            }
        }
    }

    private func makeThumbnail(_ record: CaptureRecord) {
        let store = store
        drawing[record.id] = record.edits
        thumbnailQueue.async {
            let small = store.original(record.id).flatMap { Renderer.render($0, edits: record.edits, scale: record.scale, maxPixel: 480) }
            DispatchQueue.main.async {
                if self.drawing[record.id] == record.edits { self.drawing[record.id] = nil }
                guard let small, self.records.first(where: { $0.id == record.id })?.edits == record.edits else { return }
                self.thumbnails[record.id] = Thumbnail(edits: record.edits, image: small)
            }
        }
    }

    func purge() {
        let store = store, open = Set(editors.keys).union([overlay?.session?.id].compactMap { $0 })
        work.async { store.purge(keeping: open) }
        reload()
    }

    func delete(_ record: CaptureRecord) {
        editors[record.id]?.close()
        let store = store
        work.async {
            do { try store.delete(record.id) } catch {
                let reason = Self.reason(error)
                DispatchQueue.main.async { self.tell("Not deleted. \(reason)", isError: true) }
            }
        }
        reload()
    }

    func clearHistory() {
        for editor in editors.values { editor.close() }
        let store = store
        work.async {
            do { try store.clear() } catch {
                let reason = Self.reason(error)
                DispatchQueue.main.async { self.tell("Not cleared. \(reason)", isError: true) }
            }
        }
        reload()
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        NSWorkspace.shared.open(store.root)
    }

    nonisolated private static func reason(_ error: Error) -> String {
        (error as? CocoaError)?.code == .fileWriteOutOfSpace ? "Disk is full." : error.localizedDescription
    }

    // MARK: Shortcut

    func setShortcut(_ value: Shortcut) {
        shortcut = value
        value.save()
        activateShortcut()
    }

    func activateShortcut() { shortcutProblem = hotKey?.register(shortcut) }
    func pauseShortcut() { hotKey?.unregister() }

    // MARK: Windows

    func edit(_ record: CaptureRecord) {
        if let open = editors[record.id] { return show(open) }
        guard let image = store.original(record.id) else { return tell("Could not open this capture.", isError: true) }
        let session = EditSession(id: record.id, createdAt: record.createdAt ?? Date(), source: image, scale: record.scale, edits: record.edits)
        saveOnCommit(session)
        let window = EditorWindow(session: session, model: self)
        editors[record.id] = window
        window.onClose = { [weak self] in self?.editors[record.id] = nil }
        show(window)
        window.makeFirstResponder(window.canvas)
    }

    func showSettings() { showWindow("Settings", size: CGSize(width: 580, height: 374)) { SettingsView(model: self) } }
    func showPermission() { showWindow("Zealot Snap", size: CGSize(width: 480, height: 482)) { PermissionView(model: self) } }
    func closePermission() { windows["Zealot Snap"]?.close() }

    private func showWindow(_ title: String, size: CGSize, content: () -> some View) {
        let window = windows[title] ?? NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        if windows[title] == nil {
            window.darken(title: title)
            window.contentViewController = NSHostingController(rootView: content())
            window.center()
            windows[title] = window
        }
        show(window)
    }

    private func show(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Shows a message where the user is looking: the overlay, the Editor, or the top of the screen.
    private func tell(_ text: String, isError: Bool = false) {
        if let overlay, overlay.session != nil, !isClosing {
            overlay.showToast(text, isError: isError)
        } else {
            hud.show(text, isError: isError)
        }
    }
}

extension NSWindow {
    func darken(title: String) {
        self.title = title
        appearance = NSAppearance(named: .darkAqua)
        titlebarAppearsTransparent = true
        backgroundColor = NSColor(Color.panel)
        isReleasedWhenClosed = false
        collectionBehavior.insert(.moveToActiveSpace)
    }
}

/// A message at the top of the screen when no window of the app is there to show it.
final class HUD {
    private var panel: NSPanel?

    func show(_ text: String, isError: Bool = false) {
        panel?.orderOut(nil)
        let host = HostView(rootView: Toast(text: text, isError: isError))
        let size = host.fittingSize
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let frame = CGRect(x: (area.midX - size.width / 2).rounded(), y: area.maxY - size.height - 24, width: size.width, height: size.height)
        let panel = OverlayPanel(frame: frame, content: host)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text])
        self.panel = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 6 : 1.6)) { [weak self, weak panel] in
            panel?.orderOut(nil)
            if self?.panel === panel { self?.panel = nil }
        }
    }
}

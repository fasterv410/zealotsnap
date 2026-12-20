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
        let modifiedAt: Date
        let image: CGImage
    }

    /// Thumbnails kept ready, so the top of the menu shows at once.
    static let preloaded = 12

    @ObservationIgnored private(set) var overlay: Overlay?
    @ObservationIgnored private var freezeStart: ContinuousClock.Instant?
    @ObservationIgnored private var isClosing = false
    @ObservationIgnored private var hotKey: HotKey?
    /// Thumbnails on their way, so a reload does not start them again.
    @ObservationIgnored private var drawing: [String: Date] = [:]
    /// Captures scrolled into view in the menu.
    @ObservationIgnored private var visible: Set<String> = []
    @ObservationIgnored private var purgeTimer: Timer?
    @ObservationIgnored private let hud = HUD()
    @ObservationIgnored private var windows: [String: NSWindow] = [:]
    /// Set in `start`, so tests stay silent.
    @ObservationIgnored var playSound: () -> Void = {}
    /// Bluetooth headphones sleep when nothing plays and would swallow the short capture sound while waking up,
    /// so silence plays while the overlay is open.
    @ObservationIgnored var keepOutputAwake: (Bool) -> Void = { _ in }

    /// Everything that encodes or touches History runs here in order, so the last save of a Capture wins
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
        let sound = Self.captureSound()
        playSound = {
            sound?.stop()
            sound?.play()
        }
        let silence = Self.captureSound()
        silence?.volume = 0
        silence?.loops = true
        keepOutputAwake = { _ = $0 ? silence?.play() : silence?.stop() }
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
        if let session = overlay?.session {
            // The app is quitting, so this cannot wait for the queue as Esc does.
            if session.isClipboardMissingRedaction,
               let png = Renderer.render(session.image, edits: session.edits, scale: session.scale).flatMap({ PNG.encode($0, scale: session.scale) }) {
                copy(png)
            }
            save(session)
        }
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
        // After the overlay is on screen, as starting the output takes a moment.
        DispatchQueue.main.async { if self.overlay != nil, Self.isSoundOn { self.keepOutputAwake(true) } }
    }

    private func take(_ selection: CGRect, from display: FrozenDisplay) -> EditSession? {
        let size = CGSize(width: display.image.width, height: display.image.height)
        let now = Date()
        let session = EditSession(
            id: store.newID(at: now), createdAt: now, source: display.image,
            area: Geometry.pixels(selection, scale: display.scale, image: size), scale: display.scale
        )
        session.onMove = { [weak self, weak session] in
            guard let self, let session else { return }
            copy(session, message: Self.copied)
        }
        if Self.isSoundOn { playSound() }
        copy(session, message: Self.copied)
        return session
    }

    static let soundKey = "playsSound"

    private static var isSoundOn: Bool { UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true }

    /// The sound macOS plays for its own screenshots. The file is not a public API, so there is a fallback.
    static func captureSound() -> NSSound? {
        let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
        return NSSound(contentsOfFile: path, byReference: true) ?? NSSound(named: "Tink")
    }

    private static let copied = "Copied. Press esc, then paste"

    /// Copies the Rendered Image and keeps it in History.
    private func copy(_ session: EditSession, message: String, then done: @escaping @MainActor () -> Void = {}) {
        session.copiedEdits = session.edits
        write(session) { png in
            done()
            guard let png else { return self.tell("Could not copy this capture.", isError: true) }
            self.copy(png)
            self.tell(message)
        }
    }

    /// Keeps edits made since the last copy. The clipboard stays as it is.
    private func save(_ session: EditSession) {
        if session.edits != session.copiedEdits { write(session) }
    }

    /// Renders once, hands over the image, then replaces the file in History.
    private func write(_ session: EditSession, then use: @escaping @MainActor (Data?) -> Void = { _ in }) {
        let store = store, id = session.id, scale = session.scale, createdAt = session.createdAt
        let image = session.image, edits = session.edits
        work.async {
            let png = Renderer.render(image, edits: edits, scale: scale).flatMap { PNG.encode($0, scale: scale) }
            DispatchQueue.main.async { use(png) }
            guard let png else { return }
            do { try store.save(png, as: id, createdAt: createdAt) } catch {
                let reason = Self.reason(error)
                DispatchQueue.main.async { self.tell("Not kept in History. \(reason)", isError: true) }
            }
            DispatchQueue.main.async { self.reload() }
        }
    }

    /// Esc after a capture. Waits until the clipboard holds the image, so a paste right after always works.
    private func finish() {
        guard !isClosing else { return }
        isClosing = true
        overlay?.canvas?.endText()
        let session = overlay?.session
        // Something redacted must not be pasted in the clear, so this is the one case where Esc copies.
        if let session, session.isClipboardMissingRedaction {
            return copy(session, message: "Copied with redaction") { self.closeOverlay() }
        }
        afterWork {
            self.closeOverlay()
            if let session { self.save(session) }
        }
    }

    private func copyAndFinish() {
        guard !isClosing, let session = overlay?.session else { return }
        isClosing = true
        overlay?.canvas?.endText()
        copy(session, message: session.edits.isEmpty ? "Copied" : "Copied with edits") { self.closeOverlay() }
    }

    private func closeOverlay() {
        overlay?.close()
        overlay = nil
        keepOutputAwake(false)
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

    func copy(_ record: CaptureRecord) {
        guard let png = try? Data(contentsOf: store.url(record.id)) else { return tell("Could not open this capture.", isError: true) }
        copy(png)
        tell("Copied")
    }

    static let dragFolder = FileManager.default.temporaryDirectory.appending(path: "Zealot Snap", directoryHint: .isDirectory)

    /// A copy to drag into another app, so a move in Finder does not take the file out of History.
    /// Copies stay until the next launch, as the other app may still be reading.
    func dragFile(_ record: CaptureRecord) -> URL? {
        let folder = Self.dragFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let url = folder.appending(path: record.id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Data(contentsOf: store.url(record.id)).write(to: url)
            return url
        } catch {
            return nil
        }
    }

    // MARK: History

    func reload() {
        let store = store
        work.async {
            let records = store.records()
            DispatchQueue.main.async {
                self.records = records
                self.updateThumbnails()
            }
        }
    }

    /// Called as the menu scrolls. Thumbnails out of view are dropped, so a long History does not fill the memory.
    func setVisible(_ record: CaptureRecord, _ isVisible: Bool) {
        if isVisible { visible.insert(record.id) } else { visible.remove(record.id) }
        updateThumbnails()
    }

    private func updateThumbnails() {
        let shown = records.enumerated().filter { $0.offset < Self.preloaded || visible.contains($0.element.id) }.map(\.element)
        let ids = Set(shown.map(\.id))
        if thumbnails.keys.contains(where: { !ids.contains($0) }) { thumbnails = thumbnails.filter { ids.contains($0.key) } }
        drawing = drawing.filter { ids.contains($0.key) }
        for record in shown where thumbnails[record.id]?.modifiedAt != record.modifiedAt && drawing[record.id] != record.modifiedAt {
            makeThumbnail(record)
        }
    }

    private func makeThumbnail(_ record: CaptureRecord) {
        let url = store.url(record.id)
        drawing[record.id] = record.modifiedAt
        thumbnailQueue.async {
            // Scrolled past before its turn came.
            guard DispatchQueue.main.sync(execute: { self.drawing[record.id] == record.modifiedAt }) else { return }
            let small = PNG.decode(url).flatMap { Renderer.render($0.image, edits: Edits(), scale: $0.scale, maxPixel: 480) }
            DispatchQueue.main.async {
                guard self.drawing[record.id] == record.modifiedAt else { return }
                self.drawing[record.id] = nil
                guard let small, self.records.contains(record) else { return }
                self.thumbnails[record.id] = Thumbnail(modifiedAt: record.modifiedAt, image: small)
            }
        }
    }

    func purge() {
        let store = store, open = overlay?.session?.id
        work.async { store.purge(keeping: open) }
        reload()
    }

    func delete(_ record: CaptureRecord) {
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

    func showSettings() { showWindow("Settings", size: CGSize(width: 580, height: 424)) { SettingsView(model: self) } }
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

    /// Shows a message where the user is looking: the overlay or the top of the screen.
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

import SwiftUI

@main
struct ZealotSnapApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // An app needs a scene. This one stays closed, as Settings has a window of its own.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.model.showSettings() }.keyboardShortcut(",")
                }
            }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var menu: MenuBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu = MenuBarItem(model: model)
        model.start()
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }
}

/// The menu bar icon and the menu under it. NSPopover would do, but its corners cannot be changed.
final class MenuBarItem: NSObject {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private(set) var panel: OverlayPanel?
    private var monitors: [Any] = []

    init(model: AppModel) {
        self.model = model
        super.init()
        item.button?.image = NSImage(systemSymbolName: "dot.viewfinder", accessibilityDescription: "Zealot Snap")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    @objc func toggle() {
        guard panel == nil, let button = item.button, let icon = button.window?.frame, let screen = button.window?.screen else { return close() }
        let width = MenuBubble.size.width, margin = MenuBubble.margin
        let x = min(max(icon.midX - width / 2, screen.frame.minX + 8), screen.frame.maxX - width - 8)
        let top = icon.minY + margin
        // Built each time, so it opens at the newest capture.
        let host = HostView(rootView: MenuBubble(model: model, arrowX: icon.midX - x) { [weak self] in self?.close() } onResize: { [weak self] size in
            self?.panel?.setFrame(CGRect(x: x - margin, y: top - size.height, width: size.width, height: size.height), display: true)
        })
        host.sizingOptions = []
        let size = MenuBubble.size
        let panel = OverlayPanel(frame: CGRect(x: x - margin, y: top - size.height, width: size.width + margin * 2, height: size.height), content: host)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        closeOnClicksElsewhere()
        // The button clears its highlight when the click ends.
        DispatchQueue.main.async { [weak self] in button.highlight(self?.panel != nil) }
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel?.orderOut(nil)
        panel = nil
        item.button?.highlight(false)
    }

    private func closeOnClicksElsewhere() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let inOtherApps = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            guard let self, self.item.button?.window?.frame.contains(NSEvent.mouseLocation) != true else { return }
            self.close()
        }
        let inThisApp = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            let isInside = event.window == self.panel
            if event.type == .keyDown {
                guard isInside, event.keyCode == 53 else { return event }
                self.close()
                return nil
            }
            // The icon closes the menu by itself.
            if !isInside, event.window != self.item.button?.window { self.close() }
            return event
        }
        monitors = [inOtherApps, inThisApp].compactMap { $0 }
    }

    @objc private func appChanged() {
        if panel != nil, NSWorkspace.shared.frontmostApplication != .current { close() }
    }
}

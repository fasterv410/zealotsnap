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

/// The menu bar icon and its popover, which macOS draws in its own material (Liquid Glass from macOS 26).
final class MenuBarItem: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let popover = NSPopover()
    private var monitors: [Any] = []

    init(model: AppModel) {
        self.model = model
        super.init()
        item.button?.image = NSImage(systemSymbolName: "dot.viewfinder", accessibilityDescription: "Zealot Snap")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        // A transient popover closes as soon as it loses the keyboard, which can be right after it opens in a background app.
        popover.behavior = .applicationDefined
        popover.delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    @objc func toggle() {
        guard let button = item.button, !popover.isShown else { return popover.close() }
        // Built each time, so it opens at the newest capture.
        let content = NSHostingController(rootView: MenuView(model: model) { [weak self] in self?.popover.close() })
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        content.view.window?.makeKey()
        closeOnClicksElsewhere()
        // The button clears its highlight when the click ends.
        DispatchQueue.main.async { [popover] in button.highlight(popover.isShown) }
    }

    private func closeOnClicksElsewhere() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let inOtherApps = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            guard let self, self.item.button?.window?.frame.contains(NSEvent.mouseLocation) != true else { return }
            self.popover.close()
        }
        let inThisApp = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            let isInside = event.window == self.popover.contentViewController?.view.window
            if event.type == .keyDown {
                guard isInside, event.keyCode == 53 else { return event }
                self.popover.close()
                return nil
            }
            // The icon closes the popover by itself.
            if !isInside, event.window != self.item.button?.window { self.popover.close() }
            return event
        }
        monitors = [inOtherApps, inThisApp].compactMap { $0 }
    }

    @objc private func appChanged() {
        if popover.isShown, NSWorkspace.shared.frontmostApplication != .current { popover.close() }
    }

    func popoverWillClose(_ notification: Notification) {
        item.button?.highlight(false)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    func popoverDidClose(_ notification: Notification) {
        if !popover.isShown { popover.contentViewController = nil }
    }
}

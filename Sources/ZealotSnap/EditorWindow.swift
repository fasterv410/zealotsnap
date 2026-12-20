import AppKit
import SnapCore
import SwiftUI

final class EditorWindow: NSWindow, NSWindowDelegate {
    let session: EditSession
    let canvas: CanvasView
    var onClose: () -> Void = {}
    private weak var model: AppModel?

    init(session: EditSession, model: AppModel) {
        self.session = session
        self.model = model
        canvas = CanvasView(session: session, mode: .window)
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let points = CGSize(width: session.crop.width / session.scale, height: session.crop.height / session.scale)
        let size = CGSize(
            width: min(max(points.width + 96, 720), screen.width * 0.85), height: min(max(points.height + 180, 480), screen.height * 0.8)
        )
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        darken(title: session.createdAt.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
        contentMinSize = CGSize(width: 560, height: 360)
        delegate = self

        canvas.onEnter = { [weak self] in self?.copyAndClose() }
        canvas.onEscape = { [weak self] in self?.close() }
        let bar = HostView(rootView: ToolbarView(
            session: session,
            willAct: { [weak canvas] in canvas?.endText() },
            didAct: { [weak canvas] in canvas?.refresh() }
        ))
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = .hex(0x171514)
        for view in [canvas, bar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: content.topAnchor),
            canvas.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            bar.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -36),
        ])
        contentView = content

        let buttons = NSTitlebarAccessoryViewController()
        buttons.layoutAttribute = .trailing
        let host = HostView(rootView: HStack(spacing: 8) {
            Button("Export") { [weak self] in self?.export() }.buttonStyle(PillButton())
            Button("Copy") { [weak self] in self?.copyImage() }.buttonStyle(PillButton(kind: .primary))
        }.padding(.trailing, 12).padding(.vertical, 6))
        host.frame.size = host.fittingSize
        buttons.view = host
        addTitlebarAccessoryViewController(buttons)

        setContentSize(size)
        center()
        initialFirstResponder = canvas
    }

    private func copyImage() {
        canvas.endText()
        model?.copyRendered(session)
    }

    private func copyAndClose() {
        canvas.endText()
        model?.copyRendered(session)
        close()
    }

    private func export() {
        canvas.endText()
        model?.export(session, from: self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command else { return false }
        switch Key.label(for: event.keyCode) {
        case "W": performClose(nil)
        case "C": copyImage()
        case "S": export()
        default: return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        canvas.endText()
        onClose()
    }
}

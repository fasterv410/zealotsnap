import SnapCore
import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(cgColor: .hex(hex)) }
    static let pill = Color(hex: 0x363332)
    static let panel = Color(hex: 0x242221)
    static let raised = Color(hex: 0x322F2E)
    static let canvas = Color(hex: 0x171514)
    /// The accent color chosen in System Settings.
    static let accent = Color(nsColor: .controlAccentColor)
    static let onAccent = Color(nsColor: .alternateSelectedControlTextColor)
    static let ink = Color(hex: 0x1A1817)
    static let success = Color(hex: 0x4CC38A)
    static let danger = Color(hex: 0xFF8A7F)
    static let secondaryText = Color.white.opacity(0.7)
}

struct PillButton: ButtonStyle {
    enum Kind { case normal, primary, danger }
    var kind = Kind.normal
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(kind == .primary ? Color.onAccent : kind == .danger ? .danger : .white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(kind == .primary ? Color.accent : .white.opacity(0.13), in: .capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}

struct KeyCap: View {
    let label: String
    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 7)
            .frame(minWidth: 26, minHeight: 24)
            .background(.white.opacity(0.12), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.16)))
    }
}

struct HintBar: View {
    let hints: [(key: String, text: String)]

    static let selecting = HintBar(hints: [("Drag", "Area"), ("Click", "Window"), ("↩", "Full screen"), ("esc", "Cancel")])
    static let editing = HintBar(hints: [("Drag", "Move frame"), ("esc", "Close"), ("↩", "Copy with edits"), ("⌘Z", "Undo")])

    var body: some View {
        HStack(spacing: 22) {
            ForEach(hints, id: \.key) { hint in
                HStack(spacing: 8) {
                    KeyCap(label: hint.key)
                    Text(hint.text).font(.system(size: 13, weight: .medium))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(Color.pill, in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)).allowsHitTesting(false))
        .fixedSize()
    }
}

struct Toast: View {
    let text: String
    var isError = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "xmark" : "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isError ? Color.danger : .success)
            Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
        }
        .padding(.leading, 14)
        .padding(.trailing, 18)
        .frame(height: 40)
        .background(Color.pill, in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)).allowsHitTesting(false))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

struct ToolbarView: View {
    let session: EditSession
    /// Runs before any button acts, so typed text is kept.
    var willAct: () -> Void = {}
    var didAct: () -> Void = {}
    let onCopy: () -> Void
    @State private var isPickingColor = false

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                if isPickingColor { palette } else { tools }
            }
            .padding(.horizontal, 10)
            .frame(width: 489, height: 52)
            .background(Color.pill, in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)).allowsHitTesting(false))

            Button(action: onCopy) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.ink)
                    .frame(width: 50, height: 50)
                    .overlay(Circle().strokeBorder(Color.ink, lineWidth: 2))
                    .frame(width: 60, height: 60)
                    .background(.white, in: .circle)
                    .contentShape(.circle)
            }
            .help("Copy and close")
            .accessibilityLabel("Copy and close")
        }
        .buttonStyle(.plain)
        .focusable(false)
        .fixedSize()
    }

    @ViewBuilder private var tools: some View {
        Button { isPickingColor = true } label: {
            Circle().fill(Color(cgColor: session.ink.cgColor))
                .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                .frame(width: 27, height: 27)
                .frame(width: 36, height: 36)
                .contentShape(.rect)
        }
        .help("Color")
        .accessibilityLabel("Color, \(session.ink.rawValue)")
        ForEach(Tool.allCases.filter { $0 != .move && $0 != .crop }, id: \.self, content: toolButton)
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 20).padding(.horizontal, 6)
        toolButton(.move)
        toolButton(.crop)
        button("Undo", symbol: "arrow.uturn.backward", enabled: session.undoStack.canUndo) { session.undo() }
        button("Redo", symbol: "arrow.uturn.forward", enabled: session.undoStack.canRedo) { session.redo() }
    }

    private var palette: some View {
        HStack(spacing: 12) {
            ForEach(Ink.allCases, id: \.self) { ink in
                Button {
                    session.setInk(ink)
                    isPickingColor = false
                    didAct()
                } label: {
                    Circle().fill(Color(cgColor: ink.cgColor))
                        .overlay(Circle().strokeBorder(.white, lineWidth: ink == session.ink ? 3 : 0))
                        .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: ink == .white && ink == session.ink ? 1 : 0).padding(3))
                        .frame(width: 27, height: 27)
                        .frame(width: 36, height: 36)
                        .contentShape(.rect)
                }
                .help(ink.rawValue.capitalized)
                .accessibilityLabel(ink.rawValue.capitalized)
                .accessibilityAddTraits(ink == session.ink ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func toolButton(_ tool: Tool) -> some View {
        let isOn = session.tool == tool
        return button(tool.name, symbol: tool.symbol, isOn: isOn) { session.tool = isOn ? nil : tool }
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func button(_ name: String, symbol: String, isOn: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button {
            willAct()
            action()
            didAct()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(enabled ? 1 : 0.35))
                .frame(width: 36, height: 36)
                .background(.white.opacity(isOn ? 0.14 : 0), in: .rect(cornerRadius: 8))
                .overlay(alignment: .bottom) {
                    if isOn { Capsule().fill(Color.accent).frame(width: 16, height: 3).padding(.bottom, 2) }
                }
                .contentShape(.rect)
        }
        .disabled(!enabled)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// Takes the first click even when its window is not active.
final class HostView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

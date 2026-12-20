import SnapCore
import SwiftUI

/// The menu in Liquid Glass, with an arrow that points at the menu bar icon.
struct MenuBubble: View {
    static let radius: CGFloat = 32
    /// Room for the shadow.
    static let margin: CGFloat = 32
    /// The height is a first guess, until the content is laid out.
    static let size = CGSize(width: 408, height: 640)

    let model: AppModel
    let arrowX: CGFloat
    let dismiss: () -> Void
    let onResize: (CGSize) -> Void

    var body: some View {
        MenuView(model: model, dismiss: dismiss)
            .padding(.top, BubbleShape.arrow.height)
            .modifier(Glass(shape: BubbleShape(radius: Self.radius, arrowX: arrowX)))
            .padding(Self.margin)
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size, action: onResize)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private struct Glass: ViewModifier {
        let shape: BubbleShape

        func body(content: Content) -> some View {
            if #available(macOS 26, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                content.background(Color(nsColor: .windowBackgroundColor), in: shape).shadow(radius: 12, y: 4)
            }
        }
    }
}

nonisolated struct BubbleShape: Shape {
    static let arrow = CGSize(width: 28, height: 11)
    let radius: CGFloat
    let arrowX: CGFloat

    func path(in rect: CGRect) -> Path {
        let arrow = Self.arrow, half = arrow.width / 2
        let body = CGRect(x: rect.minX, y: rect.minY + arrow.height, width: rect.width, height: rect.height - arrow.height)
        let x = rect.minX + min(max(arrowX, radius + half), rect.width - radius - half)
        var tip = Path()
        tip.move(to: CGPoint(x: x - half, y: body.minY + 1))
        tip.addLine(to: CGPoint(x: x - half, y: body.minY))
        tip.addCurve(to: CGPoint(x: x, y: rect.minY), control1: CGPoint(x: x - half / 2, y: body.minY), control2: CGPoint(x: x - half / 3, y: rect.minY))
        tip.addCurve(to: CGPoint(x: x + half, y: body.minY), control1: CGPoint(x: x + half / 3, y: rect.minY), control2: CGPoint(x: x + half / 2, y: body.minY))
        tip.addLine(to: CGPoint(x: x + half, y: body.minY + 1))
        tip.closeSubpath()
        return Path(roundedRect: body, cornerRadius: radius, style: .continuous).union(tip)
    }
}

struct MenuView: View {
    let model: AppModel
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuRow(title: "New capture", symbol: "dot.viewfinder", trailing: model.shortcutProblem == nil ? model.shortcut.title : nil) {
                dismiss()
                model.capture()
            }
            divider
            HStack {
                Text("History").fontWeight(.semibold)
                Spacer()
                Text("Kept for 30 days").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if model.records.isEmpty {
                Text("No captures yet. Press \(model.shortcut.title) to take one.")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 16)
            } else {
                history
            }
            divider
            MenuRow(title: "Open folder", symbol: "folder") {
                dismiss()
                model.openFolder()
            }
            MenuRow(title: "Settings", symbol: "slider.horizontal.3") {
                dismiss()
                model.showSettings()
            }
            MenuRow(title: "Quit Zealot Snap", symbol: "power") { NSApp.terminate(nil) }
        }
        .font(.system(size: 13))
        .padding(12)
        .frame(width: MenuBubble.size.width)
        .onAppear { model.reload() }
    }

    /// Newest first. Part of the fourth row shows, as a sign that there is more below.
    private var history: some View {
        let rows = CGFloat((model.records.count + 2) / 3)
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(112), spacing: 10), count: 3), spacing: 10) {
                    ForEach(model.records) { record in
                        HistoryCell(model: model, record: record) { dismiss() }
                            .onAppear { model.setVisible(record, true) }
                            .onDisappear { model.setVisible(record, false) }
                    }
                }
                .padding(.horizontal, 12)
                // The whole grid, as scrolling to a cell that is not laid out yet does nothing.
                .id("top")
            }
            .frame(height: min(rows * (HistoryCell.height + 10) - 10, 3 * (HistoryCell.height + 10) + 40))
            // With a mouse the bar would take width from the grid.
            .scrollIndicators(.never)
            .onChange(of: model.records.first?.id) { scroll.scrollTo("top", anchor: .top) }
        }
    }

    private var divider: some View {
        Divider().padding(8)
    }
}

private struct MenuRow: View {
    let title: String
    let symbol: String
    var trailing: String?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 14)).frame(width: 18)
                Text(title).fontWeight(.medium)
                Spacer()
                if let trailing { Text(trailing).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.primary.opacity(isHovered ? 0.1 : 0), in: .rect(cornerRadius: MenuBubble.radius - 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct HistoryCell: View {
    static let height: CGFloat = 93

    let model: AppModel
    let record: CaptureRecord
    let dismiss: () -> Void
    @State private var isHovered = false
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                Rectangle().fill(.quaternary)
                if let thumbnail = model.thumbnails[record.id] {
                    Image(decorative: thumbnail.image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: 112, height: 73)
            .clipped()
            .overlay { if isHovered { actions } }
            .clipShape(.rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isHovered ? Color.accent : .primary.opacity(0.1), lineWidth: isHovered ? 2 : 1))
            Text(Self.label(record.createdAt)).font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 16)
        }
        .contentShape(.rect)
        .onHover {
            isHovered = $0
            if !$0 { isConfirming = false }
        }
        .onDrag {
            guard let url = model.dragFile(record) else { return NSItemProvider() }
            return NSItemProvider(object: url as NSURL)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Capture, \(Self.label(record.createdAt))")
    }

    private var actions: some View {
        HStack(spacing: 4) {
            if isConfirming {
                Button("Delete") { model.delete(record) }.buttonStyle(PillButton(kind: .danger))
            } else {
                action("Copy", "square.on.square") {
                    dismiss()
                    model.copy(record)
                }
                action("Delete", "trash") { isConfirming = true }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.6))
        .foregroundStyle(.white)
    }

    private func action(_ name: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Color.pill, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return switch days {
        case ...0: date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        case 1: "Yesterday"
        case 2..<7: date.formatted(style.weekday(.abbreviated))
        default: date.formatted(style.day().month(.abbreviated))
        }
    }
}

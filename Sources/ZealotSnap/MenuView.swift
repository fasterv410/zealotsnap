import SnapCore
import SwiftUI

struct MenuView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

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
                Text("Kept for 30 days").foregroundStyle(Color.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if model.records.isEmpty {
                Text("No captures yet. Press \(model.shortcut.title) to take one.")
                    .foregroundStyle(Color.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 16)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(112), spacing: 10), count: 3), spacing: 10) {
                    ForEach(model.records.prefix(AppModel.menuLimit)) { record in
                        HistoryCell(model: model, record: record) { dismiss() }
                    }
                }
                .padding(.horizontal, 12)
            }
            divider
            MenuRow(title: "Open folder", subtitle: "Shows originals without redaction", symbol: "folder") {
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
        .foregroundStyle(.white)
        .padding(8)
        .frame(width: 400)
        .background(Color.panel)
        .environment(\.colorScheme, .dark)
        .onAppear { model.reload() }
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(8)
    }
}

private struct MenuRow: View {
    let title: String
    var subtitle: String?
    let symbol: String
    var trailing: String?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 14)).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(Color.secondaryText) }
                }
                Spacer()
                if let trailing { Text(trailing).foregroundStyle(Color.secondaryText) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(isHovered ? 0.1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct HistoryCell: View {
    let model: AppModel
    let record: CaptureRecord
    let dismiss: () -> Void
    @State private var isHovered = false
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                Color.raised
                if let thumbnail = model.thumbnails[record.id] {
                    Image(decorative: thumbnail.image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: 112, height: 73)
            .clipped()
            .overlay { if isHovered { actions } }
            .clipShape(.rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isHovered ? Color.accent : .white.opacity(0.1), lineWidth: isHovered ? 2 : 1))
            Text(Self.label(record.createdAt)).font(.system(size: 12)).foregroundStyle(Color.secondaryText)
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
                    model.copyRendered(record)
                }
                action("Edit", "pencil") {
                    dismiss()
                    model.edit(record)
                }
                action("Delete", "trash") { isConfirming = true }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.6))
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

    static func label(_ date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "Unknown date" }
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

import ServiceManagement
import SnapCore
import SwiftUI

struct SettingsView: View {
    enum Tab: String, CaseIterable { case general = "General", about = "About" }

    let model: AppModel
    @State var tab = Tab.general
    @AppStorage(AppModel.soundKey) private var playsSound = true
    @State private var opensAtLogin = false
    @State private var loginProblem: String?
    @State private var usage: (count: Int, bytes: Int) = (0, 0)
    @State private var isAllowed = true
    @State private var isConfirmingClear = false
    @State private var monitor: Any?
    @State private var recordingProblem: String?

    var body: some View {
        VStack(spacing: 16) {
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            switch tab {
            case .general: general
            case .about: AboutView(model: model)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .foregroundStyle(.white)
        .padding(EdgeInsets(top: 8, leading: 20, bottom: 24, trailing: 20))
        .frame(width: 580, height: 424)
        .background(Color.panel)
        .onAppear(perform: refresh)
        .onChange(of: model.records) { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stopRecording() }
        .confirmationDialog("Delete all captures in History?", isPresented: $isConfirmingClear) {
            Button("Delete \(usage.count)", role: .destructive, action: model.clearHistory)
        } message: {
            Text("This cannot be undone. Other files in the folder are not affected.")
        }
    }

    private var general: some View {
        VStack(spacing: 14) {
            SettingsGroup {
                SettingsRow("Capture shortcut", model.shortcutProblem ?? recordingProblem ?? "Works in every app", isProblem: model.shortcutProblem != nil || recordingProblem != nil) {
                    if monitor != nil {
                        Text("Press new keys").foregroundStyle(Color.secondaryText)
                        Button("Cancel", action: stopRecording).buttonStyle(PillButton())
                    } else {
                        ForEach(model.shortcut.keys, id: \.self) { KeyCap(label: $0) }
                        Button("Change", action: record).buttonStyle(PillButton()).padding(.leading, 4)
                    }
                }
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                SettingsRow("Capture sound", "Plays when you release the mouse") {
                    Toggle("Capture sound", isOn: $playsSound)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(.accent)
                }
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                SettingsRow("Open at login", loginProblem ?? "Start Zealot Snap when you log in", isProblem: loginProblem != nil) {
                    Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setLogin))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(.accent)
                }
            }
            SettingsGroup {
                SettingsRow("History", "\(usage.count) \(usage.count == 1 ? "capture" : "captures"), \(Int64(usage.bytes).formatted(.byteCount(style: .file))). Deleted after 30 days") {
                    Button("Open folder", action: model.openFolder).buttonStyle(PillButton())
                    Button("Clear") { isConfirmingClear = true }.buttonStyle(PillButton(kind: .danger)).disabled(usage.count == 0)
                }
            }
            SettingsGroup {
                SettingsRow("Screen recording", "Needed to take screenshots") {
                    if isAllowed {
                        Image(systemName: "checkmark").foregroundStyle(Color.success)
                        Text("Allowed").fontWeight(.semibold)
                    } else {
                        Button("Allow", action: model.showPermission).buttonStyle(PillButton(kind: .primary))
                    }
                }
            }
        }
    }

    private func refresh() {
        opensAtLogin = SMAppService.mainApp.status == .enabled
        isAllowed = ScreenFreezer.isAllowed
        let store = model.store
        Task { usage = await Task.detached { store.usage() }.value }
    }

    private func setLogin(_ on: Bool) {
        do {
            try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            loginProblem = SMAppService.mainApp.status == .requiresApproval ? "Turn it on in System Settings, Login Items" : nil
        } catch {
            loginProblem = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func record() {
        recordingProblem = nil
        model.pauseShortcut()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == Key.escape, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
                stopRecording()
            } else if let shortcut = Shortcut(event: event) {
                model.setShortcut(shortcut)
                endMonitor()
            } else {
                recordingProblem = "Add ⌘, ⌥ or ⌃"
            }
            return nil
        }
    }

    private func stopRecording() {
        guard monitor != nil else { return }
        endMonitor()
        model.activateShortcut()
    }

    private func endMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recordingProblem = nil
    }
}

struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }.padding(.horizontal, 16).background(Color.raised, in: .rect(cornerRadius: 12))
    }
}

struct SettingsRow<Control: View>: View {
    let title: String
    let detail: String
    let isProblem: Bool
    let control: Control

    init(_ title: String, _ detail: String, isProblem: Bool = false, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.isProblem = isProblem
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.system(size: 12)).foregroundStyle(isProblem ? Color.danger : .secondaryText)
            }
            Spacer()
            control
        }
        .padding(.vertical, 14)
    }
}

struct PermissionView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 32))
                .foregroundStyle(Color.accent)
                .frame(width: 72, height: 72)
                .background(Color.raised, in: .rect(cornerRadius: 20))
                .accessibilityHidden(true)
            Text("Allow screen recording").font(.system(size: 22, weight: .bold)).padding(.top, 18)
            Text("macOS asks for this before any app can take screenshots.\nYour images stay on this Mac.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 8)
                .padding(.bottom, 20)
            VStack(alignment: .leading, spacing: 18) {
                step(1, "Open System Settings")
                step(2, "Turn on Zealot Snap, then let it reopen")
                step(3, "Come back and press \(model.shortcut.title)")
            }
            .padding(16)
            .frame(width: 398, alignment: .leading)
            .background(Color.raised, in: .rect(cornerRadius: 12))
            // macOS ties the permission to the app's signature, so the switch stays on but does nothing after an update.
            Text("Already on? Select Zealot Snap in the list, click the minus button, then start again from step 1.")
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 16)
            HStack(spacing: 10) {
                Button("Not now", action: model.closePermission).buttonStyle(PillButton())
                Button("Open System Settings", action: open).buttonStyle(PillButton(kind: .primary)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 24)
        }
        .fixedSize(horizontal: false, vertical: true)
        .font(.system(size: 14))
        .foregroundStyle(.white)
        .padding(EdgeInsets(top: 16, leading: 40, bottom: 32, trailing: 40))
        .frame(width: 480)
        .background(Color.panel)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)").font(.system(size: 12, weight: .semibold)).frame(width: 24, height: 24).background(.white.opacity(0.14), in: .circle)
            Text(text)
        }
    }

    private func open() {
        // Adds the app to the list in System Settings.
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}

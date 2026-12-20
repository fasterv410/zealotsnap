import SnapCore
import SwiftUI

/// The app is installed from its source folder, so an update is a newer commit there. Nothing goes over the network.
enum Update {
    enum Status: Equatable {
        case current, available(build: Int), unknown
    }

    /// What a build contains. Commits that only touch docs or tests are not updates.
    nonisolated static let paths = ["Sources", "App", "Package.swift"]

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    static var build: Int { (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) } ?? 0 }
    static var source: String? { Bundle.main.object(forInfoDictionaryKey: "ZSSource") as? String }

    static func check() async -> Status {
        guard let source else { return .unknown }
        let build = build
        return await Task.detached { status(installed: build, source: source) }.value
    }

    nonisolated static func status(installed: Int, source: String) -> Status {
        let git = Process(), output = Pipe()
        git.executableURL = URL(filePath: "/usr/bin/git")
        git.arguments = ["-C", source, "rev-list", "--count", "HEAD", "--"] + paths
        git.standardOutput = output
        git.standardError = FileHandle.nullDevice
        guard (try? git.run()) != nil else { return .unknown }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        git.waitUntilExit()
        guard git.terminationStatus == 0, let latest = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return .unknown }
        return latest > installed ? .available(build: latest) : .current
    }
}

struct AboutView: View {
    let model: AppModel
    @State private var status: Update.Status?
    @State private var isChecking = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Zealot Snap").font(.system(size: 20, weight: .bold))
                    Text("Version \(Update.version) (\(String(Update.build)))").foregroundStyle(Color.secondaryText).textSelection(.enabled)
                    Text("Capture, mark up and paste").foregroundStyle(Color.secondaryText)
                }
                Spacer()
            }
            .padding(.vertical, 4)
            SettingsGroup {
                SettingsRow("Updates", message, isProblem: status == .unknown) {
                    Button(isChecking ? "Checking" : "Check for updates", action: check).buttonStyle(PillButton()).disabled(isChecking)
                }
            }
            SettingsGroup {
                detail("Shortcut", model.shortcut.title)
                line
                detail("Images", (model.store.root.path as NSString).abbreviatingWithTildeInPath)
                line
                detail("Privacy", "Never connects to the internet")
                line
                detail("Requires", "macOS 15 or later")
            }
        }
    }

    private var message: String {
        switch status {
        case nil: "Compares this app with its source folder"
        case .current: "You have the latest version"
        case .available(let build): "Build \(build) is ready. Run scripts/build-app.sh --install"
        case .unknown: "Could not read the source folder"
        }
    }

    private func check() {
        isChecking = true
        Task {
            status = await Update.check()
            isChecking = false
        }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }

    private func detail(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).fontWeight(.semibold)
            Spacer()
            Text(value).foregroundStyle(Color.secondaryText).textSelection(.enabled)
        }
        .padding(.vertical, 10)
    }
}

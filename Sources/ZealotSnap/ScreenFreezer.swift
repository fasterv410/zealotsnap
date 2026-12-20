import AppKit
import ScreenCaptureKit
import SnapCore

/// One display of the Frozen Screen. `windows` are front to back, in points from the display's top left.
struct FrozenDisplay {
    let id: CGDirectDisplayID
    let frame: CGRect
    let scale: CGFloat
    let image: CGImage
    let windows: [CGRect]
}

enum ScreenFreezer {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    static func freeze() async throws -> [FrozenDisplay] {
        // Read before the capture, so both describe the same moment as closely as possible.
        let windows = windowsFrontToBack()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let own = content.applications.filter { $0.processID == getpid() }

        var jobs: [(NSScreen, CGDirectDisplayID, Task<CGImage, Error>)] = []
        for screen in NSScreen.screens {
            guard let id = screen.displayID, let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int((screen.frame.width * screen.backingScaleFactor).rounded())
            config.height = Int((screen.frame.height * screen.backingScaleFactor).rounded())
            config.captureResolution = .best
            config.showsCursor = false
            jobs.append((screen, id, Task { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }))
        }
        var result: [FrozenDisplay] = []
        for (screen, id, job) in jobs {
            let bounds = CGDisplayBounds(id), local = CGRect(origin: .zero, size: bounds.size)
            let image = try await job.value
            result.append(FrozenDisplay(
                id: id, frame: screen.frame, scale: CGFloat(image.width) / screen.frame.width, image: image,
                windows: windows.map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY).intersection(local) }.filter { $0.width > 1 && $0.height > 1 }
            ))
        }
        return result
    }

    private static func windowsFrontToBack() -> [CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  // Normal, floating and modal windows, and open menus. Not the Dock or the menu bar.
                  (0..<20).contains(layer) || layer == Int(CGWindowLevelForKey(.popUpMenuWindow)),
                  (info[kCGWindowOwnerPID as String] as? pid_t) != getpid(),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width >= 20, rect.height >= 20
            else { return nil }
            return rect
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

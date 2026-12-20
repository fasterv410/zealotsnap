import AppKit
import Carbon.HIToolbox

enum Key {
    static let `return` = kVK_Return, enter = kVK_ANSI_KeypadEnter, escape = kVK_Escape
    static let delete = kVK_Delete, forwardDelete = kVK_ForwardDelete

    private static let named: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "esc",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌅",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// The Latin label of a key, also when the active keyboard is Thai.
    static func label(for code: UInt16) -> String {
        if let name = named[Int(code)] { return name }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw in
            UCKeyTranslate(
                raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self), code, UInt16(kUCKeyActionDisplay), 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars
            )
        }
        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt

    static let standard = Shortcut(keyCode: UInt16(kVK_ANSI_2), modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
    private static let defaultsKey = "shortcut"

    init(keyCode: UInt16, modifiers: UInt) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Nil when the keys would get in the way of normal typing.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let isFunctionKey = Key.label(for: event.keyCode).wholeMatch(of: /F\d+/) != nil
        guard isFunctionKey || !flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        self.init(keyCode: event.keyCode, modifiers: flags.rawValue)
    }

    static func load() -> Shortcut {
        UserDefaults.standard.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey) }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var keys: [String] {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { flags.contains($0.0) }.map(\.1) + [Key.label(for: keyCode)]
    }

    var title: String { keys.joined() }

    var carbonModifiers: UInt32 {
        let map: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return UInt32(map.filter { flags.contains($0.0) }.reduce(0) { $0 | $1.1 })
    }

    /// True for shortcuts turned on in System Settings, such as ⌘⇧4.
    var isUsedByMacOS: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        let mask = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        return entries.contains { entry in
            (entry[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && (entry[kHISymbolicHotKeyCode as String] as? Int) == Int(keyCode)
                && ((entry[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value ?? 0) & mask == carbonModifiers
        }
    }
}

/// The one system-wide shortcut.
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, context in
            let hotKey = Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Returns why the shortcut cannot be used, or nil when it is active.
    func register(_ shortcut: Shortcut) -> String? {
        unregister()
        if shortcut.isUsedByMacOS { return "macOS already uses this shortcut. Choose another one." }
        let id = EventHotKeyID(signature: 0x5A53_4E50, id: 1)
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &ref
        )
        return status == noErr ? nil : "Another app already uses this shortcut. Choose another one."
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

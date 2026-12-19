import AppKit
import SwiftUI
import Carbon
import ClipCore

@MainActor
final class GlobalShortcut {
    static let shared = GlobalShortcut()
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var registered: (Int, Int)?
    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Task { @MainActor in
                if NotchController.shared.isVisible && NotchController.shared.selectedTab == .clipboard {
                    NotchController.shared.close()
                } else {
                    NotchController.shared.open(.clipboard, keyboard: true)
                }
            }
            return noErr
        }, 1, &spec, nil, &handler)
    }
    func configure(_ settings: AppSettings) -> String? {
        let key = (settings.shortcutKeyCode, settings.shortcutModifiers)
        if let registered, registered == key { return nil }
        guard handler != nil else { return "The global shortcut handler could not start. Restart Auvylet and try again." }
        guard key.0 >= 0 else {
            if let hotKey { UnregisterEventHotKey(hotKey) }
            hotKey = nil; registered = nil
            return nil
        }
        var next: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(key.0), UInt32(key.1), EventHotKeyID(signature: 0x464C5558, id: 1), GetApplicationEventTarget(), 0, &next)
        guard result == noErr else { return "This shortcut is already in use. Record a different combination (macOS error \(result))." }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = next
        registered = key
        return nil
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    var keyCode: Int
    var modifiers: Int
    var onChange: (Int, Int) -> Void
    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton(); button.bezelStyle = .rounded; button.target = button; button.action = #selector(RecorderButton.begin)
        return button
    }
    func updateNSView(_ button: RecorderButton, context: Context) {
        button.onChange = onChange
        if !button.recording {
            let label = Self.title(keyCode, modifiers)
            button.idleTitle = label
            button.title = label
        }
    }
    static func title(_ code: Int, _ flags: Int) -> String {
        guard code >= 0 else { return "Record shortcut…" }
        var value = ""
        if flags & controlKey != 0 { value += "⌃" }
        if flags & optionKey != 0 { value += "⌥" }
        if flags & shiftKey != 0 { value += "⇧" }
        if flags & cmdKey != 0 { value += "⌘" }
        return value + keyName(code)
    }
    private static func keyName(_ code: Int) -> String {
        let special = [49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        if let name = special[code] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(code)" }
        let data = unsafeBitCast(pointer, to: CFData.self)
        let layout = unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
        var deadKey: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        let result = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKey, chars.count, &length, &chars)
        if result == noErr && length > 0 { return String(utf16CodeUnits: chars, count: length).uppercased() }
        return "Key \(code)"
    }
    final class RecorderButton: NSButton {
        var recording = false
        var idleTitle = "Record shortcut…"
        var onChange: ((Int, Int) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        @objc func begin() { recording = true; title = "Press shortcut… (Esc cancels)"; window?.makeFirstResponder(self) }
        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == 53 { recording = false; title = idleTitle; return }
            guard !event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { NSSound.beep(); return }
            var flags = 0
            if event.modifierFlags.contains(.command) { flags |= cmdKey }
            if event.modifierFlags.contains(.control) { flags |= controlKey }
            if event.modifierFlags.contains(.option) { flags |= optionKey }
            if event.modifierFlags.contains(.shift) { flags |= shiftKey }
            recording = false
            onChange?(Int(event.keyCode), flags)
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if recording { keyDown(with: event); return true }; return super.performKeyEquivalent(with: event)
        }
    }
}

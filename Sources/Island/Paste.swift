import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Typing a dictation where the cursor is: the text goes on the clipboard, then ⌘V is sent to the app
/// in front (the island never takes the focus, so that is still his editor). Sending keys needs the
/// Accessibility permission; without it the text stays on the clipboard for him to paste.
enum Paste {
    static var trusted: Bool { AXIsProcessTrusted() }
    static func askTrust() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// true when it was typed, false when it is only on the clipboard.
    @discardableResult
    static func type(_ text: String) -> Bool {
        let pb = NSPasteboard.general
        let old = pb.string(forType: .string)
        pb.clearContents(); pb.setString(text, forType: .string)
        guard trusted else { return false }
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
        // his clipboard as it was, once the paste is done
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if let old, pb.string(forType: .string) == text { pb.clearContents(); pb.setString(old, forType: .string) }
        }
        return true
    }
}

/// ⌃⌥D anywhere: start or stop a dictation (no permission needed for a hot key).
enum HotKey {
    nonisolated(unsafe) static var action: (() -> Void)?
    nonisolated(unsafe) private static var ref: EventHotKeyRef?

    static func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x49534C44), id: 1),
                            GetApplicationEventTarget(), 0, &ref)
    }
}

import AppKit
import AVFoundation
import CoreGraphics

/// The macOS permissions Hder needs, read live, and the one click that asks for each. The system's own
/// dialog or Settings pane then opens: he answers it, the island never does.
enum Access {
    static func settings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    // Micro (Notes and Dictée)
    static var mic: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static func askMic() {
        if mic == .notDetermined { AVCaptureDevice.requestAccess(for: .audio) { _ in } }
        else { settings("Privacy_Microphone") }
    }

    // Accessibilité (Dictée types with ⌘V)
    static var keys: Bool { Paste.trusted }
    static func askKeys() {
        Paste.askTrust()                       // puts Island in the list
        settings("Privacy_Accessibility")
    }

    // Enregistrement d'écran (the Mac's sound in a call)
    static var screen: Bool { CGPreflightScreenCaptureAccess() }
    static func askScreen() {
        if !CGRequestScreenCaptureAccess() { settings("Privacy_ScreenCapture") }
    }
}

import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

/// The volume keys land in the notch instead of macOS's grey square: a bar comes down, the level moves,
/// it goes back up. Needs the Accessibility permission (the same one « Dictée » uses); without it macOS
/// keeps its own box and nothing changes. When headphones (AirPods…) connect, a card shows their battery.
@MainActor
final class VolumeHUD: ObservableObject {
    static let shared = VolumeHUD()
    @Published var level: Float = 0.5
    @Published var muted = false
    @Published var visible = false
    @Published var enabled = UserDefaults.standard.object(forKey: "n.volumeHUD") as? Bool ?? true { didSet { UserDefaults.standard.set(enabled, forKey: "n.volumeHUD"); install() } }
    nonisolated(unsafe) static var tap: CFMachPort?
    private var hideWork: DispatchWorkItem?
    private var outputs: Set<String> = []

    func start() {
        install()
        outputs = Set(Self.outputNames())
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { _, _ in
            MainActor.assumeIsolated { VolumeHUD.shared.devicesChanged() }
        }
    }

    // MARK: keys
    func install() {
        if let t = Self.tap { CGEvent.tapEnable(tap: t, enable: enabled); return }
        guard enabled, AXIsProcessTrusted() else { return }
        let mask = CGEventMask(1 << 14)   // NX_SYSDEFINED: media and volume keys
        let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, ev, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = VolumeHUD.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(ev)
            }
            guard let ns = NSEvent(cgEvent: ev), ns.subtype.rawValue == 8 else { return Unmanaged.passUnretained(ev) }
            let code = (ns.data1 & 0xFFFF0000) >> 16
            let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
            guard code == 0 || code == 1 || code == 7 else { return Unmanaged.passUnretained(ev) }   // up, down, mute
            let fine = ns.modifierFlags.contains(.shift) && ns.modifierFlags.contains(.option)
            if down { DispatchQueue.main.async { VolumeHUD.shared.key(code, fine: fine) } }
            return nil
        }, userInfo: nil)
        guard let t else { Store.log("volume tap refused"); return }
        Self.tap = t
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        Store.log("volume tap on")
    }

    func key(_ code: Int, fine: Bool) {
        guard let dev = Self.output() else { return }
        var v = Self.volume(dev), m = Self.isMuted(dev)
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch code {
        case 0: v = min(1, v + step); m = false
        case 1: v = max(0, v - step); if v == 0 { m = true }
        default: m.toggle()
        }
        Self.setVolume(dev, v); Self.setMuted(dev, m)
        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { level = v; muted = m; visible = true }
        if code != 7 { NSSound(named: "Pop")?.play() }
        hideWork?.cancel()
        let w = DispatchWorkItem { withAnimation(.easeOut(duration: 0.25)) { self.visible = false } }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
    }

    // MARK: headphones
    private func devicesChanged() {
        let now = Set(Self.outputNames())
        let new = now.subtracting(outputs)
        outputs = now
        guard let name = new.first(where: { n in ["airpods", "beats", "buds", "headphones", "casque", "wh-", "jabra", "bose"].contains { n.lowercased().contains($0) } }) else { return }
        Self.battery(of: name) { b in
            var lines: [String] = []
            if let l = b["left"] { lines.append("L \(l)") }
            if let r = b["right"] { lines.append("R \(r)") }
            if let c = b["case"] { lines.append("\(L.t("vhCase")) \(c)") }
            if let m = b["main"] { lines.append(m) }
            SmartClip.shared.show(.init(kind: "headphones", source: name, title: name, lines: [lines.isEmpty ? L.t("vhConnected") : lines.joined(separator: "   ·   ")],
                                        art: "d-audio", tint: .white, seconds: 6))
        }
    }
    /// system_profiler knows the battery of Apple and most Bluetooth headphones (a second or two).
    static func battery(of name: String, _ done: @escaping @MainActor ([String: String]) -> Void) {
        DispatchQueue.global().async {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = ["SPBluetoothDataType", "-json"]
            p.standardOutput = out; p.standardError = FileHandle.nullDevice
            try? p.run()
            let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            var r: [String: String] = [:]
            if let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let top = (o["SPBluetoothDataType"] as? [[String: Any]])?.first {
                for list in [top["device_connected"], top["devices_connected"]].compactMap({ $0 as? [[String: Any]] }) {
                    for entry in list { for (k, v) in entry where k == name || name.contains(k) || k.contains(name) {
                        guard let info = v as? [String: Any] else { continue }
                        r["left"] = info["device_batteryLevelLeft"] as? String
                        r["right"] = info["device_batteryLevelRight"] as? String
                        r["case"] = info["device_batteryLevelCase"] as? String
                        r["main"] = info["device_batteryLevelMain"] as? String
                    } }
                }
            }
            let res = r
            DispatchQueue.main.async { MainActor.assumeIsolated { done(res) } }
        }
    }

    // MARK: CoreAudio
    static func output() -> AudioObjectID? {
        var dev = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr ? dev : nil
    }
    static func volume(_ d: AudioObjectID) -> Float {
        var v: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        _ = AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v)
        return v
    }
    static func setVolume(_ d: AudioObjectID, _ v: Float) {
        var x = Float32(v)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        _ = AudioObjectSetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &x)
    }
    static func isMuted(_ d: AudioObjectID) -> Bool {
        var v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        _ = AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v)
        return v != 0
    }
    static func setMuted(_ d: AudioObjectID, _ m: Bool) {
        var v: UInt32 = m ? 1 : 0
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        _ = AudioObjectSetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }
    static func outputNames() -> [String] {
        var size: UInt32 = 0
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var ss: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &ss) == noErr, ss > 0 else { return nil }
            var name: Unmanaged<CFString>?
            var n = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var sz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &n, 0, nil, &sz, &name) == noErr, let s = name?.takeRetainedValue() else { return nil }
            return s as String
        }
    }
}

/// The bar under the notch.
struct VolumeBar: View {
    @ObservedObject var v = VolumeHUD.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: v.muted ? "speaker.slash.fill" : v.level < 0.34 ? "speaker.wave.1.fill" : v.level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 24)
                .contentTransition(.symbolEffect(.replace))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18))
                    Capsule().fill(v.muted ? Color.white.opacity(0.35) : p.tint).frame(width: max(8, g.size.width * CGFloat(v.muted ? 0 : v.level)))
                        .shadow(color: p.tint.opacity(0.6), radius: 6)
                }
            }
            .frame(height: 8)
            Text(v.muted ? "—" : "\(Int((v.level * 100).rounded()))").font(Fonts.n(13)).foregroundStyle(.white).frame(width: 30, alignment: .trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(width: 340)
    }
}

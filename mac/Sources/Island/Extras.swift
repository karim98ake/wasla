import AppKit
import AVFoundation
import CoreAudio
import IOKit.ps
import SwiftUI

// MARK: - Focus · Minuteur · Alarme

@MainActor
final class Focus: ObservableObject {
    static let shared = Focus()
    enum Mode: String, CaseIterable { case focus, timer, alarm }
    @Published var mode: Mode = .focus
    @Published var minutes: Int = 25
    @Published var endsAt: Date?
    @Published var pausedLeft: Double?
    @Published var alarmAt: Date = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
    @Published var alarmOn = false
    var onDone: ((String) -> Void)?
    private var timer: Timer?

    var running: Bool { endsAt != nil }
    func left(_ now: Date) -> Double {
        if let e = endsAt { return max(0, e.timeIntervalSince(now)) }
        return pausedLeft ?? Double(minutes * 60)
    }
    func start() {
        if mode == .alarm { alarmOn.toggle(); arm(); return }
        endsAt = Date().addingTimeInterval(pausedLeft ?? Double(minutes * 60)); pausedLeft = nil; arm()
    }
    func pause() { if let e = endsAt { pausedLeft = max(0, e.timeIntervalSinceNow); endsAt = nil } }
    func reset() { endsAt = nil; pausedLeft = nil }
    func set(_ m: Int) { minutes = max(1, min(180, m)); reset() }
    private func arm() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in onMain { self?.check() } }
        RunLoop.main.add(timer!, forMode: .common)
    }
    private func check() {
        let now = Date()
        if let e = endsAt, now >= e {
            endsAt = nil
            if mode == .focus { Live.shared.focusEnded() } else { onDone?(L.t("timer")) }
        }
        if alarmOn, now >= alarmAt { alarmOn = false; onDone?(L.t("alarm") + " " + Model.clock(alarmAt)) }
        if endsAt == nil, !alarmOn { timer?.invalidate(); timer = nil }
    }
    static func mmss(_ s: Double) -> String { let v = Int(s.rounded(.up)); return String(format: "%02d:%02d", v / 60, v % 60) }
}

// MARK: - quick note

@MainActor
final class QuickNote: ObservableObject {
    static let shared = QuickNote()
    private let url = Store.dir.appendingPathComponent("note.md")
    @Published var text: String { didSet { try? text.write(to: url, atomically: true, encoding: .utf8) } }
    private init() { text = (try? String(contentsOf: Store.dir.appendingPathComponent("note.md"), encoding: .utf8)) ?? "" }
}

// MARK: - battery, memory, CPU, weather

@MainActor
final class SystemInfo: ObservableObject {
    static let shared = SystemInfo()
    @Published var battery: Int?
    @Published var charging = false
    @Published var cpu: Int = 0
    @Published var ram: Int = 0
    @Published var temp: Int?
    @Published var weatherCode: Int?
    private var lastTicks: (UInt64, UInt64)?

    private init() {
        refresh()
        let t = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in onMain { self?.refresh() } }
        RunLoop.main.add(t, forMode: .common)
        weather()
        let w = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in onMain { self?.weather() } }
        RunLoop.main.add(w, forMode: .common)
    }
    func refresh() {
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let src = list.first, let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any] {
            battery = d[kIOPSCurrentCapacityKey] as? Int
            charging = (d[kIOPSIsChargingKey] as? Bool) ?? false
        }
        // CPU: busy share since the last look
        var load = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &load) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
        if r == KERN_SUCCESS {
            let busy = UInt64(load.cpu_ticks.0) + UInt64(load.cpu_ticks.1) + UInt64(load.cpu_ticks.3)
            let total = busy + UInt64(load.cpu_ticks.2)
            if let (b0, t0) = lastTicks, total > t0 { cpu = Int(Double(busy - b0) / Double(total - t0) * 100) }
            lastTicks = (busy, total)
        }
        var vm = vm_statistics64(), c = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r2 = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &c) } }
        if r2 == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            let used = Double(UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * page
            ram = Int(used / Double(ProcessInfo.processInfo.physicalMemory) * 100)
        }
    }
    /// Open-Meteo (no key), near the place of the prayer times. Only a rounded point leaves the Mac
    /// (one decimal, about 10 km); the prayer times keep the exact one.
    func weather() {
        let p = Salat.here
        let lat = String(format: "%.1f", p.lat), lng = String(format: "%.1f", p.lng)
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lng)&current=temperature_2m,weather_code") else { return }
        URLSession.shared.dataTask(with: url) { d, _, _ in
            guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let cur = j["current"] as? [String: Any] else { return }
            let t = (cur["temperature_2m"] as? NSNumber)?.doubleValue, code = (cur["weather_code"] as? NSNumber)?.intValue
            DispatchQueue.main.async { onMain { self.temp = t.map { Int($0.rounded()) }; self.weatherCode = code } }
        }.resume()
    }
    var weatherSymbol: String {
        switch weatherCode ?? 0 {
        case 0: "sun.max.fill"; case 1, 2: "cloud.sun.fill"; case 3: "cloud.fill"; case 45, 48: "cloud.fog.fill"
        case 51...67, 80...82: "cloud.rain.fill"; case 71...77, 85, 86: "cloud.snow.fill"; case 95...99: "cloud.bolt.rain.fill"; default: "cloud.sun.fill"
        }
    }
}

// MARK: - lyrics (lrclib.net: free, no key; only the title, artist and length are sent)

@MainActor
final class Lyrics: ObservableObject {
    static let shared = Lyrics()
    struct Line { let at: Double; let text: String }
    @Published var lines: [Line] = []
    @Published var plain: String?
    private var key = ""

    func load(_ p: NowPlaying?) {
        guard Prefs.shared.lyrics, let p, !p.title.isEmpty else { if key != "" { key = ""; lines = []; plain = nil }; return }
        let k = "\(p.artist)|\(p.title)"
        guard k != key else { return }
        key = k; lines = []; plain = nil
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [.init(name: "artist_name", value: p.artist), .init(name: "track_name", value: p.title)]
            + (p.duration.map { [.init(name: "duration", value: String(Int($0)))] } ?? [])
        var req = URLRequest(url: c.url!)
        req.setValue("Island (personal macOS app)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { d, _, _ in
            guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            let synced = (j["syncedLyrics"] as? String).map(Self.parse) ?? []
            let plain = j["plainLyrics"] as? String
            DispatchQueue.main.async { onMain { guard self.key == k else { return }; self.lines = synced; self.plain = plain } }
        }.resume()
    }
    nonisolated static func parse(_ s: String) -> [Line] {
        s.split(separator: "\n").compactMap { l in
            guard l.hasPrefix("["), let close = l.firstIndex(of: "]") else { return nil }
            let stamp = l[l.index(after: l.startIndex)..<close].split(separator: ":")
            guard stamp.count == 2, let m = Double(stamp[0]), let sec = Double(stamp[1]) else { return nil }
            let text = l[l.index(after: close)...].trimmingCharacters(in: .whitespaces)
            return Line(at: m * 60 + sec, text: text)
        }
    }
    /// The line being sung, the one before and the one after.
    func around(_ t: Double) -> (String?, String?, String?) {
        guard let i = lines.lastIndex(where: { $0.at <= t + 0.25 }) else { return (nil, lines.first?.text, lines.dropFirst().first?.text) }
        return (i > 0 ? lines[i - 1].text : nil, lines[i].text, i + 1 < lines.count ? lines[i + 1].text : nil)
    }
}

// MARK: - sound: output volume and devices (Core Audio)

@MainActor
final class Audio: ObservableObject {
    static let shared = Audio()
    struct Device: Identifiable, Equatable { let id: AudioDeviceID; let name: String; let output: Bool; let input: Bool }
    @Published var devices: [Device] = []
    @Published var output: AudioDeviceID = 0
    @Published var input: AudioDeviceID = 0
    @Published var volume: Double = 0.5 { didSet { if !reading { setVolume(volume) } } }
    @Published var muted = false
    private var reading = false

    func refresh() {
        reading = true; defer { reading = false }
        devices = Self.all()
        output = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        input = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        if let v = Self.scalar(output, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) { volume = Double(v) }
        muted = (Self.uint(output, kAudioDevicePropertyMute) ?? 0) == 1
    }
    func setVolume(_ v: Double) {
        var f = Float32(max(0, min(1, v)))
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(output, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &f)
    }
    func toggleMute() {
        var m: UInt32 = muted ? 0 : 1
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(output, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        refresh()
    }
    func use(_ d: Device, output o: Bool) {
        var id = d.id
        var a = AudioObjectPropertyAddress(mSelector: o ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        refresh()
    }

    static func defaultDevice(_ sel: AudioObjectPropertySelector) -> AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }
    static func scalar(_ d: AudioDeviceID, _ sel: AudioObjectPropertySelector) -> Float32? {
        var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
    static func uint(_ d: AudioDeviceID, _ sel: AudioObjectPropertySelector) -> UInt32? {
        var v = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
    static func all() -> [Device] {
        var size = UInt32(0)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var name: Unmanaged<CFString>?, ns = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var na = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &na, 0, nil, &ns, &name) == noErr, let n = name?.takeRetainedValue() as String? else { return nil }
            func has(_ scope: AudioObjectPropertyScope) -> Bool {
                var s = UInt32(0)
                var sa = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: kAudioObjectPropertyElementMain)
                return AudioObjectGetPropertyDataSize(id, &sa, 0, nil, &s) == noErr && s > 0
            }
            let o = has(kAudioDevicePropertyScopeOutput), i = has(kAudioDevicePropertyScopeInput)
            // hide the hidden aggregate/virtual helpers that have no name worth showing
            if n.hasPrefix("CADefault") { return nil }
            return Device(id: id, name: n, output: o, input: i)
        }
    }
}

// MARK: - the camera, as a mirror

@MainActor
final class Camera: ObservableObject {
    static let shared = Camera()
    @Published var on = false
    @Published var denied = false
    let session = AVCaptureSession()
    private var configured = false

    func toggle() { on ? stop() : start() }
    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { onMain { ok ? self.run() : (self.denied = true) } } }
        default: denied = true
        }
    }
    private func run() {
        denied = false
        if !configured, let dev = AVCaptureDevice.default(for: .video), let inp = try? AVCaptureDeviceInput(device: dev), session.canAddInput(inp) {
            session.beginConfiguration(); session.sessionPreset = .high; session.addInput(inp); session.commitConfiguration(); configured = true
        }
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        on = true
        Store.log("camera on")
    }
    func stop() {
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
        on = false
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let l = AVCaptureVideoPreviewLayer(session: session)
        l.videoGravity = .resizeAspectFill
        l.connection?.automaticallyAdjustsVideoMirroring = false
        l.connection?.isVideoMirrored = true
        l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        v.layer = CALayer()
        v.layer?.addSublayer(l)
        l.frame = v.bounds
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        v.layer?.sublayers?.forEach { $0.frame = v.bounds }
        if let l = v.layer?.sublayers?.first as? AVCaptureVideoPreviewLayer, let c = l.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true
        }
    }
}

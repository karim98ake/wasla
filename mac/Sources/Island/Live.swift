import AppKit
import AVFoundation
import CoreAudio
import SwiftUI

/// What is happening right now, shown in the wings of the closed notch and as cards:
/// downloads (ring while it comes, the file in the tray when done), the next meeting (countdown, then
/// « Rejoindre »), screen sharing (Island goes quiet and tells what it held back), who uses the mic or
/// the camera, and the morning brief.
@MainActor
final class Live: ObservableObject {
    static let shared = Live()

    // downloads
    struct Download: Identifiable, Equatable { var id: String { name }; let name: String; let bytes: Int64 }
    @Published var downloads: [Download] = []
    // meetings
    @Published var soon: Meeting?
    // screen sharing
    @Published var presenting = false
    var held = 0
    // mic / camera
    @Published var micApp: String?
    @Published var camOn = false
    // morning brief
    @Published var brief = false
    var focusFrom: Date?

    weak var model: Model?
    private var known: Set<String> = []
    private var timer: Timer?
    private var slow = 0
    private var joinedShown: Set<String> = []
    private let dl = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    private static let temp = [".crdownload", ".download", ".part", ".opdownload", ".partial"]
    /// Downloads is read again only when macOS says it changed (or while a download grows), not every second.
    private var dlDirty = true
    private var dlWatch: DispatchSourceFileSystemObject?

    func start(_ m: Model) {
        model = m
        known = Set(((try? FileManager.default.contentsOfDirectory(atPath: dl.path)) ?? []))
        let fd = open(dl.path, O_EVTONLY)
        if fd >= 0 {
            let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend], queue: .main)
            w.setEventHandler { [weak self] in onMain { self?.dlDirty = true } }
            w.setCancelHandler { close(fd) }
            w.resume(); dlWatch = w
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in onMain { self?.tick() } }
        RunLoop.main.add(timer!, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            onMain { self?.maybeBrief() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.maybeBrief() }
    }

    private func tick() {
        if dlDirty || !downloads.isEmpty || dlWatch == nil { dlDirty = false; scanDownloads() }
        slow += 1
        if slow % 3 == 0 { checkSharing(); checkMicCam() }
        if slow % 10 == 0 { checkMeetings() }
    }

    // MARK: downloads
    private func scanDownloads() {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: dl.path)) ?? []
        var now: [Download] = []
        for n in names where Self.temp.contains(where: { n.hasSuffix($0) }) {
            let p = dl.appendingPathComponent(n).path
            now.append(Download(name: Self.clean(n), bytes: Self.size(p)))
        }
        if now != downloads { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { downloads = now } }
        for n in names where !known.contains(n) && !n.hasPrefix(".") && !Self.temp.contains(where: { n.hasSuffix($0) }) {
            let u = dl.appendingPathComponent(n)
            let mod = (try? fm.attributesOfItem(atPath: u.path)[.modificationDate] as? Date) ?? .distantPast
            guard Date().timeIntervalSince(mod) < 60 else { continue }
            Clipboard.shared.park([u])
            SmartClip.shared.show(.init(kind: "download", source: u.path, title: n, lines: ["\(L.t("lvDownloaded")) · \(ByteCountFormatter.string(fromByteCount: Self.size(u.path), countStyle: .file))"],
                                        actions: [.init(title: L.t("scOpen"), icon: "arrow.up.forward.app") { NSWorkspace.shared.open(u) },
                                                  .init(title: L.t("lvShow"), icon: "folder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }],
                                        tint: Color(red: 0.36, green: 0.62, blue: 1), seconds: 7, file: u))
            NSSound(named: "Pop")?.play()
        }
        known = Set(names)
    }
    static func clean(_ n: String) -> String {
        var s = n
        for t in temp where s.hasSuffix(t) { s = String(s.dropLast(t.count)) }
        if s.hasPrefix("Unconfirmed ") { s = "…" }
        return s
    }
    static func size(_ p: String) -> Int64 {
        let fm = FileManager.default
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: p, isDirectory: &dir) else { return 0 }
        if !dir.boolValue { return (try? fm.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0 }
        var t: Int64 = 0
        for case let f as String in fm.enumerator(atPath: p) ?? NSEnumerator() { t += (try? fm.attributesOfItem(atPath: p + "/" + f)[.size] as? Int64) ?? 0 }
        return t
    }

    // MARK: meetings
    private func checkMeetings() {
        guard let m = model else { return }
        m.agenda.refresh()
        let now = Date()
        let next = m.agenda.meetings.first { $0.start > now.addingTimeInterval(-300) && $0.start.timeIntervalSince(now) < 600 }
        if next != soon { withAnimation(.spring) { soon = next } }
        if let n = next, n.start.timeIntervalSince(now) < 60, !joinedShown.contains(n.id) {
            joinedShown.insert(n.id)
            var actions: [SmartClip.Action] = []
            if let l = n.link { actions.append(.init(title: L.t("lvJoin"), icon: "video.fill") { NSWorkspace.shared.open(l) }) }
            SmartClip.shared.show(.init(kind: "meeting", source: n.id, title: n.title,
                                        lines: [n.link == nil ? L.t("lvNow") : L.t("lvNowLink")], actions: actions,
                                        art: "d-calendar", tint: Color(red: 0.55, green: 0.42, blue: 1), seconds: 40))
            NSSound(named: "Glass")?.play()
        }
    }

    // MARK: screen sharing
    /// A call app shows a sharing bar or a « you are presenting » window while the screen is shared.
    private func checkSharing() {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        let words = ["sharing", "partage", "presenting", "présent", "screen share", "zoom share", "is sharing", "vous présentez", "you're presenting", "arrêter le partage", "stop share", "stop sharing"]
        let on = list.contains { w in
            let owner = (w[kCGWindowOwnerName as String] as? String ?? "").lowercased()
            let name = (w[kCGWindowName as String] as? String ?? "").lowercased()
            guard ["zoom.us", "microsoft teams", "google chrome", "safari", "arc", "brave browser", "slack", "discord", "facetime", "webex", "whereby"].contains(where: { owner.contains($0) }) else { return false }
            return words.contains { name.contains($0) }
        }
        guard on != presenting else { return }
        presenting = on
        if on {
            held = 0
            Messages.shared.toast = nil; SmartClip.shared.dismiss()
            Store.log("live sharing on")
        } else {
            Store.log("live sharing off, held \(held)")
            if held > 0 {
                SmartClip.shared.show(.init(kind: "presenting", source: "share", title: String(format: L.t("lvHeld"), held), lines: [L.t("lvHeldSub")],
                                            actions: [.init(title: L.t("lvSee"), icon: "bubble.left.and.bubble.right.fill") { NotchUI.shared?.go(.messages) }],
                                            art: "d-private", seconds: 10))
            }
        }
    }

    // MARK: mic & camera
    private func checkMicCam() {
        let mic = Self.micRunning()
        let cam = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified)
            .devices.contains { $0.isInUseByAnotherApplication }
        let ours = model?.hder.recording ?? false
        let app: String? = (mic || cam) && !ours ? Self.callApp() : nil
        if app != micApp { withAnimation(.spring) { micApp = app } }
        if cam != camOn { withAnimation(.spring) { camOn = cam } }
    }
    static func micRunning() -> Bool {
        var dev = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr else { return false }
        var on: UInt32 = 0; size = UInt32(MemoryLayout<UInt32>.size)
        a.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &on) == noErr else { return false }
        return on != 0
    }
    /// macOS doesn't say which app holds the mic: the call app that is open, else the app in front.
    static func callApp() -> String {
        let known = ["us.zoom.xos": "Zoom", "com.microsoft.teams2": "Teams", "com.microsoft.teams": "Teams", "com.apple.FaceTime": "FaceTime",
                     "com.tinyspeck.slackmacgap": "Slack", "com.hnc.Discord": "Discord", "net.whatsapp.WhatsApp": "WhatsApp", "desktop.WhatsApp": "WhatsApp"]
        for a in NSWorkspace.shared.runningApplications { if let id = a.bundleIdentifier, let n = known[id] { return n } }
        return NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
    }

    // MARK: morning brief
    private func maybeBrief() {
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let last = UserDefaults.standard.double(forKey: "n.briefDay")
        guard Prefs.shared.onboarded, last != day, Calendar.current.component(.hour, from: Date()) >= 5 else { return }
        UserDefaults.standard.set(day, forKey: "n.briefDay")
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { brief = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { if !self.briefHold { withAnimation(.easeOut) { self.brief = false } } else { self.briefHold = false; DispatchQueue.main.asyncAfter(deadline: .now() + 5) { withAnimation { self.brief = false } } } }
    }
    var briefHold = false
    func showBrief() { withAnimation(.spring) { brief = true }; DispatchQueue.main.asyncAfter(deadline: .now() + 9) { withAnimation { self.brief = false } } }
}

/// The left wing while something runs: a ring for a download, the meeting countdown.
struct LiveWing: View {
    @ObservedObject var l = Live.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        if let d = l.downloads.first {
            HStack(spacing: 6) {
                Spinner(color: Color(red: 0.36, green: 0.62, blue: 1))
                Text(ByteCountFormatter.string(fromByteCount: d.bytes, countStyle: .file)).font(Fonts.n(12.5)).foregroundStyle(Color(red: 0.55, green: 0.75, blue: 1))
                if l.downloads.count > 1 { Text("+\(l.downloads.count - 1)").font(Fonts.n(11)).foregroundStyle(p.muted) }
            }
        } else if let m = l.soon {
            TimelineView(.periodic(from: .now, by: 1)) { c in
                let s = m.start.timeIntervalSince(c.date)
                HStack(spacing: 6) {
                    Image(systemName: "video.fill").font(.system(size: 11)).foregroundStyle(CopilotView.color)
                    Text(s > 0 ? Hder.clock(s) : L.t("lvNowShort")).font(Fonts.n(13)).foregroundStyle(CopilotView.color)
                }
            }
            .onTapGesture { if let u = m.link { NSWorkspace.shared.open(u) } }
        }
    }
    static var busy: Bool { !Live.shared.downloads.isEmpty || Live.shared.soon != nil }
}

struct Spinner: View {
    let color: Color
    @StateObject private var s = Shown()
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2.5)
            Circle().trim(from: 0, to: 0.3).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(s.on ? 360 : 0))
        }
        .frame(width: 14, height: 14)
        .onAppear { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { s.on = true } }
    }
}

/// The morning brief: 9 seconds, everything about today in one look.
struct BriefCard: View {
    @ObservedObject var m: Model
    @ObservedObject var l = Live.shared
    @ObservedObject var p = Prefs.shared
    @ObservedObject var sys = SystemInfo.shared
    @ObservedObject var msgs = Messages.shared
    var body: some View {
        let today = m.agenda.meetings.filter { Calendar.current.isDateInToday($0.start) }
        HStack(spacing: 16) {
            Art.icon("d-wave", 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: L.t("lvMorning"), p.name.isEmpty ? "" : " \(p.name)")).font(Fonts.t(20, .semibold)).foregroundStyle(.white)
                HStack(spacing: 14) {
                    if let t = sys.temp { item(sys.weatherSymbol, "\(t)° · \(Salat.here.name)") }
                    item("calendar", today.isEmpty ? L.t("lvNoMeeting") : String(format: L.t("lvMeetings"), today.count) + (today.first.map { " · \(Model.clock($0.start))" } ?? ""))
                    if p.muslim { let (pr, t) = m.nextPrayer; item("moon.stars.fill", "\(pr.label) \(Model.clock(t))") }
                    if msgs.total > 0 { item("bubble.left.fill", "\(msgs.total)") }
                }
                Text(MotivationRow(m: m).word).font(Fonts.t(13)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(width: 640)
        .hover { l.briefHold = $0 }
        .onTapGesture { withAnimation { l.brief = false } }
    }
    func item(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icon).symbolRenderingMode(.multicolor); Text(t).lineLimit(1) }.font(Fonts.t(13.5, .semibold)).foregroundStyle(.white)
    }
}


/// Focus: click = 25 min (click again = stop); press and pull down = choose the minutes, let go = start.
/// While it runs, messages and cards wait; at the end, one card says how long and what waited.
struct FocusPull: View {
    @ObservedObject var f = Focus.shared
    @ObservedObject var p = Prefs.shared
    @StateObject private var drag = PullState()
    var body: some View {
        let on = f.running && f.mode == .focus
        HStack(spacing: 6) {
            Art.icon("d-timer", 22 * p.scale)
            if on {
                TimelineView(.periodic(from: .now, by: 1)) { c in Text(Focus.mmss(f.left(c.date))).font(Fonts.n(13)).foregroundStyle(p.tint) }
            }
        }
        .padding(.horizontal, 10).frame(height: 34 * p.scale)
        .background(Capsule().fill(on ? p.tint.opacity(0.18) : p.card))
        .overlay(alignment: .top) {
            if let m = drag.minutes {
                VStack(spacing: 2) {
                    Text("\(m)").font(Fonts.n(30)).foregroundStyle(.white)
                    Text("min").font(Fonts.t(11, .semibold)).foregroundStyle(.white.opacity(0.7))
                }
                .frame(width: 74, height: 74 + CGFloat(min(m, 120)) * 0.6)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(p.tint))
                .shadow(color: p.tint.opacity(0.6), radius: 14, y: 6)
                .offset(y: 40)
                .transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .zIndex(5)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                let dy = g.translation.height
                guard dy > 6 else { return }
                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { drag.minutes = min(120, 5 + Int(dy / 6) * 5) }
            }
            .onEnded { g in
                if let m = drag.minutes {
                    f.mode = .focus; f.set(m); f.start(); Live.shared.focusStarted()
                } else if on { f.reset(); Live.shared.focusEnded(stopped: true) }
                else { f.mode = .focus; f.set(25); f.start(); Live.shared.focusStarted() }
                withAnimation(.spring) { drag.minutes = nil }
            })
        .hover { _ in }
    }
}
@MainActor final class PullState: ObservableObject { @Published var minutes: Int? }

extension Live {
    var quiet: Bool { presenting || (Focus.shared.running && Focus.shared.mode == .focus) }
    func focusStarted() { held = 0; focusFrom = Date() }
    func focusEnded(stopped: Bool = false) {
        let mins = Int(Date().timeIntervalSince(focusFrom ?? Date()) / 60)
        SmartClip.shared.show(.init(kind: "presenting", source: "focus", title: String(format: L.t("fcDone"), max(1, mins)),
                                    lines: [held > 0 ? String(format: L.t("fcHeld"), held) : L.t("fcNothing")],
                                    actions: held > 0 ? [.init(title: L.t("lvSee"), icon: "bubble.left.and.bubble.right.fill") { NotchUI.shared?.go(.messages) }] : [],
                                    art: "d-party", seconds: 10))
        held = 0
        NSSound(named: "Hero")?.play()
    }
}

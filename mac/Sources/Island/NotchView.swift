import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The island at the top of the screen (in the notch, or left/right under the menu bar): a small pill
/// that opens on hover into a panel with tabs. Its window is a fixed transparent strip, so the shape
/// can spring freely; only the shape takes clicks (see AppDelegate.trackNotch).
@MainActor
final class NotchUI: ObservableObject {
    enum Tab: String, CaseIterable { case home, messages, clip, files, tools, cam, agents, quran, settings
        var symbol: String { switch self {
            case .home: "house.fill"; case .messages: "bubble.left.and.bubble.right.fill"; case .clip: "doc.on.clipboard.fill"; case .files: "tray.full.fill"; case .tools: "square.grid.2x2.fill"; case .cam: "video.fill"
            case .agents: "sparkles"; case .quran: "moon.stars.fill"; case .settings: "gearshape.fill" } }
        var art: String { switch self {
            case .home: "d-home"; case .messages: "d-msg"; case .clip: "d-clip"; case .files: "d-files"; case .tools: "d-tools"
            case .cam: "d-cam"; case .agents: "d-agents"; case .settings: "d-settings"
            case .quran: switch UserDefaults.standard.string(forKey: "n.faith") ?? "islam" { case "islam": "d-quran"; case "christian": "d-bible"; case "jewish": "d-torah"; default: "d-leaf" } } }
        var word: String { switch self {
            case .home: "home"; case .messages: "messages"; case .clip: "clip"; case .files: "files"; case .tools: "tools"; case .cam: "cam"; case .agents: "agents"; case .quran: Prefs.muslimNow ? "quran" : "faith"; case .settings: "settings" } }
    }
    static weak var shared: NotchUI?
    @Published var popHit: CGRect = .zero
    @Published var open = false { didSet { if !open { Pop.shared.close() } } }
    @Published var tab: Tab = Tab(rawValue: UserDefaults.standard.string(forKey: "n.tab") ?? "") ?? .home { didSet { UserDefaults.standard.set(tab.rawValue, forKey: "n.tab") } }
    /// The shape's rectangle in the window (top-left origin), for the pointer check.
    @Published var hit: CGRect = .zero
    @Published var newTask = ""
    @Published var quranPage: Int?
    /// The notch of this screen (zero size on a screen without one).
    @Published var notch: CGSize = .zero
    @Published var menuBar: CGFloat = 24
    var pinned = false
    /// A card (message, QR, volume…) is showing: the pointer on it must not open the island, and once the card
    /// goes, the pointer has to leave first — so replying from a card never throws him into the full island.
    var card = false { didSet { if card { armed = false; openWork?.cancel(); openWork = nil } } }
    private var armed = true
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?

    func pointIn() {
        closeWork?.cancel(); closeWork = nil
        guard !open, !card, armed, openWork == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.open = true; self?.openWork = nil }
        openWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }
    func pointOut(keyWindow: Bool) {
        openWork?.cancel(); openWork = nil
        if !card { armed = true }
        guard open, !pinned, closeWork == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.open = false; self?.closeWork = nil }
        closeWork = w
        // typing in the island: give the pointer more time to wander
        DispatchQueue.main.asyncAfter(deadline: .now() + (keyWindow ? 1.2 : 0.35), execute: w)
    }
    func go(_ t: Tab) { tab = t; open = true }
}

struct HitKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { let n = nextValue(); if n != .zero { value = n } }
}

/// Body with concave shoulders at the top (it pours out of the screen's edge) and round bottom corners.
struct NotchShape: Shape {
    var shoulder: CGFloat
    var radius: CGFloat
    var topRadius: CGFloat = 0     // under the menu bar (no notch): round on all sides
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(shoulder, radius) } set { shoulder = newValue.first; radius = newValue.second } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let s = shoulder, rad = min(radius, (r.height) / 2), tr = min(topRadius, r.height / 2)
        if tr > 0 { return Path(roundedRect: r, cornerRadius: tr, style: .continuous) }
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + s, y: r.minY + s), control: CGPoint(x: r.minX + s, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY - rad))
        p.addQuadCurve(to: CGPoint(x: r.minX + s + rad, y: r.maxY), control: CGPoint(x: r.minX + s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - s - rad, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - s, y: r.maxY - rad), control: CGPoint(x: r.maxX - s, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY + s))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - s, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchRoot: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: NotchUI
    @ObservedObject var p = Prefs.shared
    @ObservedObject var focus = Focus.shared
    @ObservedObject var files = Files.shared
    @ObservedObject var msgs = Messages.shared
    @ObservedObject var ai = AIWatch.shared
    @ObservedObject var hder: HderRecorder
    @ObservedObject var cop = Copilot.shared
    @ObservedObject var smart = SmartClip.shared
    @ObservedObject var live = Live.shared
    @ObservedObject var vol = VolumeHUD.shared
    let size: CGSize

    init(m: Model, ui: NotchUI, size: CGSize) { self.m = m; self.ui = ui; self.size = size; self.hder = m.hder }

    var inNotch: Bool { p.align == .center && ui.notch.width > 0 }
    var shoulder: CGFloat { inNotch ? 14 : 0 }
    var showsCard: Bool { !p.onboarded || cop.showing || smart.card != nil || live.brief || vol.visible || msgs.toast != nil || m.alert != nil || ai.finished != nil }
    var expanded: Bool { ui.open || m.alert != nil || !p.onboarded || cop.showing || smart.card != nil || live.brief || vol.visible }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if p.align != .left { Spacer(minLength: 0) }
                island
                if p.align != .right { Spacer(minLength: 0) }
            }
            .padding(.horizontal, inNotch ? 0 : 10)
            .padding(.top, inNotch ? 0 : ui.menuBar + 6)
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .overlay(alignment: .topLeading) { PopLayer(ui: ui, width: size.width) }
        .coordinateSpace(name: "win")
        .onPreferenceChange(HitKey.self) { r in if r != ui.hit { ui.hit = r } }
        .onChange(of: p.onboarded) { _, _ in m.defis = Defis.list() }
        .environment(\.colorScheme, p.theme == .dark ? .dark : .light)
    }

    var island: some View {
        let shape = NotchShape(shoulder: shoulder, radius: expanded ? 34 : (inNotch ? 14 : 19), topRadius: inNotch ? 0 : (expanded ? 30 : 19))
        return ZStack(alignment: .top) {
            if !p.onboarded {
                OnboardingView()
                    .padding(.top, inNotch ? ui.notch.height : 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            } else if cop.active, ui.open || cop.showing {
                CopilotView(rec: m.hder, m: m)
                    .padding(.top, inNotch ? ui.notch.height : 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else if let a = m.alert, a.kind == .label, a.block == .sessions {
                AIToast(tool: "Claude", color: AITab.claude, title: a.text.replacingOccurrences(of: " SALA", with: "").capitalized, detail: a.detail)
                    .padding(.top, inNotch ? ui.notch.height : 4)
                    .id("ai-\(a.text)")
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            } else if let r = ai.finished, m.alert == nil, !ui.open {
                AIToast(tool: r.tool, color: AITab.codex, title: r.project, detail: r.title)
                    .padding(.top, inNotch ? ui.notch.height : 4)
                    .id("ai-\(r.id)")
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            } else if vol.visible, !ui.open {
                VolumeBar()
                    .padding(.top, inNotch ? ui.notch.height : 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            } else if live.brief, m.alert == nil, !ui.open {
                BriefCard(m: m)
                    .padding(.top, inNotch ? ui.notch.height : 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else if let sc = smart.card, m.alert == nil, !ui.open {
                SmartClipCard(card: sc)
                    .padding(.top, inNotch ? ui.notch.height : 4)
                    .id("sc-\(sc.id)")
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else if let t = msgs.toast, m.alert == nil, !ui.open {
                MessageToast(inc: t) { ui.go(.messages) }
                    .padding(.top, inNotch ? ui.notch.height : 4)
                    .id("msg-\(t.id)")
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if let a = m.alert, a.kind == .adhkar, m.reader?.current != nil {
                NotchAdhkar(m: m).padding(.horizontal, 12).padding(.top, inNotch ? ui.notch.height + 6 : 12).padding(.bottom, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if let a = m.alert {
                PaneView(m: m, pane: .alert).padding(.horizontal, 14).padding(.top, inNotch ? ui.notch.height + 6 : 12).padding(.bottom, 14)
                    .frame(minWidth: 380)
                    .id("alert-\(a.text)")
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if ui.open {
                OpenPanel(m: m, ui: ui)
                    .padding(.top, inNotch ? max(ui.notch.height - 4, 8) : 12)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation((p.spring ?? .linear(duration: 0)).delay(0.06)),
                                            removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else {
                closed.transition(.opacity.animation(.easeOut(duration: 0.15)))
            }
        }
        .foregroundStyle(p.text)
        .padding(.horizontal, shoulder)
        .background(p.bg)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.42 : 0), radius: 26, y: 14)
        .overlay(alignment: .bottomTrailing) { sprite }
        .background(GeometryReader { g in Color.clear.preference(key: HitKey.self, value: g.frame(in: .named("win"))) })
        .live { $0.onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            for pr in providers {
                _ = pr.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { onMain { Clipboard.shared.park([url]); ui.go(.files) } } }
                }
            }
            return true
        } }
        // Only the plain closed island opens on a click: a card (QR, volume, message, brief…) has its own buttons,
        // and a click on it — or one that just misses its ✕ — must not throw him into the full island.
        .onTapGesture { if !ui.open, !showsCard { ui.open = true } }
        .onAppear { ui.card = showsCard }
        .onChange(of: showsCard) { _, v in ui.card = v }
        .animation(p.spring, value: ui.open)
        .animation(p.spring, value: ui.tab)
        .animation(p.spring, value: m.alert)
        .animation(p.spring, value: msgs.toast)
        .animation(p.spring, value: cop.showing)
        .animation(p.spring, value: smart.card)
        .animation(p.spring, value: live.brief)
        .animation(p.spring, value: vol.visible)
        .animation(p.spring, value: cop.active)
        .animation(p.spring, value: ai.finished)
        .animation(p.spring, value: p.onboarded)
        .animation(p.spring, value: p.align)
        // off-screen renders draw a context menu as a yellow box: leave it out there
        .contextMenu(Render.still ? nil : ContextMenu {
            ForEach(NotchUI.Tab.allCases, id: \.self) { t in Button(L.t(t.word)) { ui.go(t) } }
            Divider()
            Button(L.t("quit")) { NSApp.terminate(nil) }
        })
    }

    /// The little characters: the cat sits beside the closed pill (asleep when nothing goes on).
    @ViewBuilder var sprite: some View {
        if p.sprites, !expanded {
            let busy = m.sessions.contains { if case .working = $0.state { true } else { false } } || m.playing?.isPlaying == true || focus.running
            Art.sprite(busy ? "cat" : "cat-sleep", busy ? 30 : 22)
                .offset(x: busy ? 30 : 34, y: busy ? 2 : -2)
                .allowsHitTesting(false)
        }
    }

    // MARK: closed: two wings around the notch
    var closed: some View {
        HStack(spacing: 10) {
            leftWing.frame(width: 170 * p.scale, alignment: .leading)
            Color.clear.frame(width: inNotch ? ui.notch.width + 12 : 14, height: 1)
            rightWing.frame(width: 170 * p.scale, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: inNotch ? max(ui.notch.height, 30) : 38)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder var leftWing: some View {
        if files.recording, let s = files.recStart {
            HStack(spacing: 6) { Circle().fill(K.red).frame(width: 8, height: 8)
                TimelineView(.periodic(from: .now, by: 1)) { c in Text(Hder.clock(c.date.timeIntervalSince(s))).font(Fonts.n(13)).foregroundStyle(K.red) } }
            .onTapGesture { files.stopRecording() }
        } else if cop.active {
            HStack(spacing: 6) { Circle().fill(CopilotView.color).frame(width: 8, height: 8); Text(L.t("cpShort")).font(Fonts.t(12, .semibold)).foregroundStyle(CopilotView.color) }
        } else if !live.downloads.isEmpty || live.soon != nil {
            LiveWing()
        } else if hder.recording {
            HStack(spacing: 6) { Circle().fill(K.red).frame(width: 8, height: 8)
                TimelineView(.periodic(from: .now, by: 1)) { c in Text(Hder.clock(c.date.timeIntervalSince(hder.started ?? c.date))).font(Fonts.n(13)).foregroundStyle(K.red) } }
        } else if focus.running {
            TimelineView(.periodic(from: .now, by: 1)) { c in
                HStack(spacing: 6) { Image(systemName: "timer").foregroundStyle(p.tint); Text(Focus.mmss(focus.left(c.date))).font(Fonts.n(13)) } }
        } else if let pl = m.playing {
            HStack(spacing: 8) {
                Artwork(data: pl.artwork, size: 20)
                Bars(on: pl.isPlaying, color: p.tint)
            }
        } else {
            let working = m.sessions.filter { if case .working = $0.state { true } else { false } }.count
            HStack(spacing: 5) { Image(systemName: "sparkles").foregroundStyle(working > 0 ? K.green : p.muted); if working > 0 { Text("\(working)").font(Fonts.n(13)) } }
        }
    }
    var rightWing: some View {
        HStack(spacing: 8) {
            if let app = live.micApp {
                HStack(spacing: 3) { Image(systemName: live.camOn ? "video.fill" : "mic.fill").font(.system(size: 10)); Text(app).font(Fonts.t(11, .semibold)).lineLimit(1) }
                    .foregroundStyle(live.camOn ? K.green : .orange)
            }
            if let w = msgs.waiting.first {
                let c = msgs.account(w.account)?.kind.color ?? .orange
                HStack(spacing: 4) { Image(systemName: "hourglass").font(.system(size: 10, weight: .bold)); Text("\(msgs.waiting.count)").font(Fonts.n(12)) }
                    .foregroundStyle(c)
                    .padding(.horizontal, 6).frame(height: 20)
                    .background(Capsule().fill(c.opacity(0.18)))
                    .phaseAnimator([0.35, 1.0]) { v, o in v.shadow(color: c.opacity(o), radius: 6) } animation: { _ in .easeInOut(duration: 1.2) }
            } else if msgs.total > 0 {
                HStack(spacing: 4) { Image(systemName: "bubble.left.fill").font(.system(size: 10)); Text("\(msgs.total)").font(Fonts.n(12)) }
                    .foregroundStyle(Color(red: 0.15, green: 0.83, blue: 0.4))
            }
            if p.muslim {
                let (pr, t) = m.nextPrayer
                Text(pr.label).font(Fonts.t(12, .semibold)).foregroundStyle(Color(red: 1, green: 0.83, blue: 0.42))
                Text(Model.left(m.now, t)).font(Fonts.n(13)).foregroundStyle(Color(red: 1, green: 0.83, blue: 0.42))
            } else {
                if let temp = SystemInfo.shared.temp { Text("\(temp)°").font(Fonts.n(13)).foregroundStyle(Color(red: 1, green: 0.83, blue: 0.42)) }
                Text(Model.clock(m.now)).font(Fonts.n(13))
            }
            if let pct = m.active?.worst?.pct { MiniRing(progress: pct / 100, color: pct >= 80 ? K.amber : K.green) }
        }
        .lineLimit(1).fixedSize()
    }
}

struct MiniRing: View {
    let progress: Double; let color: Color; var size: CGFloat = 16; var line: CGFloat = 3
    var body: some View {
        ZStack { Circle().stroke(Color.white.opacity(0.15), lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, min(1, progress))).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)) }
        .frame(width: size, height: size)
    }
}

/// Four little bars that dance while music plays.
struct Bars: View {
    let on: Bool; let color: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !on)) { c in
            let t = c.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4) { i in
                    Capsule().fill(color).frame(width: 3, height: on ? 5 + 9 * abs(sin(t * (2.1 + Double(i) * 0.7) + Double(i))) : 4)
                }
            }.frame(height: 15)
        }
    }
}

// MARK: - the open panel

struct OpenPanel: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: NotchUI
    @ObservedObject var p = Prefs.shared
    @ObservedObject var sys = SystemInfo.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            topBar.zIndex(2)
            Group {
                switch ui.tab {
                case .home: HomeTab(m: m).environment(\.glass, true)
                case .messages: MessagesTab()
                case .clip: ClipTab()
                case .files: FilesTab()
                case .tools: ToolsTab(m: m, ui: ui)
                case .cam: CamTab()
                case .agents: AITab(m: m)
                case .quran: if p.muslim { QuranTab(m: m, ui: ui) } else { FaithTab(m: m) }
                case .settings: SettingsTab()
                }
            }
            .id(ui.tab)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
        }
        .padding(.horizontal, 18).padding(.bottom, 18)
        .frame(width: 960 * p.scale)
        .background {
            if ui.tab == .home {
                Art.backdrop("home-bg.jpg").overlay(Color.black.opacity(0.42)).padding(-80).allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: ui.tab)
        .environment(\.layoutDirection, p.rtl ? .rightToLeft : .leftToRight)
    }

    var topBar: some View {
        HStack(spacing: 6) {
            ForEach(NotchUI.Tab.allCases.filter { $0 != .settings && !p.tabsOff.contains($0.rawValue) }, id: \.self) { t in
                Button { ui.tab = t } label: {
                    HStack(spacing: 7) {
                        Art.icon(t.art, (ui.tab == t ? 24 : 21) * p.scale)
                            .scaleEffect(ui.tab == t ? 1.08 : 1).animation(.spring(response: 0.3, dampingFraction: 0.5), value: ui.tab)
                        if ui.tab == t { Text(L.t(t.word)).font(Fonts.t(13.5, .semibold)).lineLimit(1).fixedSize() }
                    }
                    .padding(.horizontal, 12).frame(height: 34 * p.scale)
                    .foregroundStyle(ui.tab == t ? (p.theme == .dark ? Color.black : .white) : p.muted)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ui.tab == t ? (p.theme == .dark ? Color.white : Color.black) : p.card2))
                }.buttonStyle(.island)
            }
            Spacer(minLength: 8)
            if let temp = sys.temp {
                HStack(spacing: 5) { Image(systemName: sys.weatherSymbol).symbolRenderingMode(.multicolor); Text("\(temp)°").font(Fonts.n(13)); Text(Salat.here.name).font(Fonts.t(12)).foregroundStyle(p.muted) }
            }
            if let b = sys.battery {
                HStack(spacing: 4) { Image(systemName: sys.charging ? "battery.100.bolt" : (b > 60 ? "battery.75" : b > 25 ? "battery.50" : "battery.25")).foregroundStyle(b <= 20 && !sys.charging ? K.red : p.muted)
                    Text("\(b) %").font(Fonts.t(12.5)).foregroundStyle(p.muted) }
            }
            FocusPull()
            HderButton(hder: m.hder)
            Button { ui.tab = ui.tab == .settings ? .home : .settings } label: {
                Art.icon("d-settings", 21 * p.scale).frame(width: 34 * p.scale, height: 34 * p.scale)
                    .foregroundStyle(ui.tab == .settings ? p.tint : p.muted)
                    .background(Circle().fill(p.card2))
            }.buttonStyle(.island)
        }
    }
}

struct HderButton: View {
    @ObservedObject var hder: HderRecorder
    var body: some View {
        Button { hder.toggle() } label: {
            HStack(spacing: 7) {
                Circle().fill(K.red).frame(width: 8, height: 8).overlay(Circle().stroke(K.red.opacity(0.3), lineWidth: hder.recording ? 6 : 3))
                if hder.recording {
                    TimelineView(.periodic(from: .now, by: 1)) { c in Text(Hder.clock(c.date.timeIntervalSince(hder.started ?? c.date))).font(Fonts.n(13)) }
                } else { Text("Hder").font(Fonts.t(13, .semibold)) }
            }
            .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.42))
            .padding(.horizontal, 13).frame(height: 34)
            .background(Capsule().fill(Color(red: 0.17, green: 0.05, blue: 0.07)))
        }.buttonStyle(.island)
    }
}

/// On a painted backdrop (Home), cards turn see-through so the picture shows.
private struct GlassKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var glass: Bool { get { self[GlassKey.self] } set { self[GlassKey.self] = newValue } } }

/// A rounded card in the panel's colours.
struct Card<C: View>: View {
    var fill: AnyShapeStyle? = nil
    var pad: CGFloat = 18
    @ViewBuilder var content: C
    @ObservedObject var p = Prefs.shared
    @Environment(\.glass) var glass
    var body: some View {
        content.padding(pad).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(fill ?? (glass ? AnyShapeStyle(Color.black.opacity(0.5)) : AnyShapeStyle(p.card))))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(glass ? 0.08 : 0), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct Chip: View {
    let label: String; var on = false; var icon: String? = nil; let action: () -> Void
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let icon { Image(systemName: icon) }; Text(label).lineLimit(1).fixedSize() }
                .font(Fonts.t(12.5, .semibold))
                .padding(.horizontal, 12).frame(height: 30 * p.scale)
                .foregroundStyle(on ? (p.theme == .dark ? Color.black : .white) : p.text.opacity(0.85))
                .background(Capsule().fill(on ? (p.theme == .dark ? Color.white : Color.black) : p.card2))
        }.buttonStyle(.island)
    }
}

// MARK: Accueil

struct HomeTab: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prefs.shared
    @ObservedObject var lyr = Lyrics.shared
    @ObservedObject var sys = SystemInfo.shared
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                player.frame(maxWidth: .infinity)
                VStack(spacing: 12) { if p.muslim { salat } else { dayCard }; claude }.frame(width: 290 * p.scale)
            }
            .frame(height: 250 * p.scale)
            MotivationRow(m: m)
        }
        .onAppear { lyr.load(m.playing) }
        .onChange(of: m.playing?.title) { _, _ in lyr.load(m.playing) }
    }

    @ViewBuilder var player: some View {
        if let pl = m.playing {
            Group {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 14) {
                            Artwork(data: pl.artwork, size: 84 * p.scale).shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pl.title).font(Fonts.t(22, .semibold)).lineLimit(2)
                                Text([pl.artist, pl.appName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(Fonts.t(13.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 10)
                        TimelineView(.periodic(from: .now, by: 0.5)) { c in
                            VStack(spacing: 6) {
                                GeometryReader { g in
                                    ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.18)); Capsule().fill(.white).frame(width: g.size.width * (pl.progress(at: c.date) ?? 0)) }
                                }.frame(height: 5)
                                HStack { Text(PaneView.mmss(pl.position(at: c.date))); Spacer(); Text(PaneView.mmss(pl.duration)) }.font(Fonts.n(12)).foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        HStack(spacing: 30) {
                            Spacer()
                            ctl("backward.fill") { m.player.send(.previousTrack) }
                            Button { m.player.send(.togglePlayPause) } label: {
                                Image(systemName: pl.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.black)
                                    .frame(width: 48, height: 48).background(Circle().fill(.white))
                            }.buttonStyle(.island)
                            ctl("forward.fill") { m.player.send(.nextTrack) }
                            Spacer()
                        }.padding(.top, 8)
                    }
                    lyrics(pl).frame(width: 260 * p.scale)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // the cover, blown up and blurred, gives the card its colour (in the background: it never sizes the card)
                .background {
                    ZStack {
                        p.card
                        if let d = pl.artwork, let img = NSImage(data: d) {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).blur(radius: 50).saturation(1.4).opacity(0.75).allowsHitTesting(false)
                        }
                        LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            }
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            Card(fill: AnyShapeStyle(Color.black.opacity(0.12))) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Art.icon("d-music", 44)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L.t("nothing")).font(Fonts.t(18, .semibold))
                                Text(L.t("nothingSub")).font(Fonts.t(12.5)).foregroundStyle(.white.opacity(0.75))
                            }
                        }
                        if let t = sys.temp {
                            HStack(spacing: 10) { Image(systemName: sys.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 34)); Text("\(t)°").font(Fonts.n(46)) }
                            Text(Salat.here.name).font(Fonts.t(14)).foregroundStyle(p.muted)
                        }
                        Spacer()
                        Text(Self.longDate(m.now)).font(Fonts.t(22, .semibold)).shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                    }
                    Spacer()
                    if p.sprites { Art.sprite("cat-sleep", 96 * p.scale) }
                }
            }
        }
    }

    func ctl(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: s).font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40).contentShape(Rectangle()) }.buttonStyle(.island)
    }

    @ViewBuilder func lyrics(_ pl: NowPlaying) -> some View {
        if !lyr.lines.isEmpty {
            TimelineView(.periodic(from: .now, by: 0.25)) { c in
                let (a, b, n) = lyr.around(pl.position(at: c.date) ?? 0)
                VStack(alignment: .leading, spacing: 12) {
                    if let a { Text(a).font(Fonts.t(13.5)).foregroundStyle(.white.opacity(0.4)).lineLimit(2) }
                    if let b { Text(b).font(Fonts.t(21, .semibold)).lineLimit(3).id(b).transition(.opacity.combined(with: .offset(y: 10))) }
                    if let n { Text(n).font(Fonts.t(13.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .animation(.spring(duration: 0.45, bounce: 0.1), value: b)
            }
            .padding(.leading, 18).overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.1)).frame(width: 1) }
        } else if let t = lyr.plain {
            Scroller { Text(t).font(Fonts.t(13)).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, alignment: .leading) }
                .padding(.leading, 18).overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.1)).frame(width: 1) }
        } else {
            VStack(spacing: 8) { Image(systemName: "music.note.list").font(.system(size: 26)); Text(pl.album.isEmpty ? " " : pl.album).font(Fonts.t(13)).lineLimit(2) }
                .foregroundStyle(.white.opacity(0.4)).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var salat: some View {
        let (pr, t) = m.nextPrayer
        let night = p.night(m.now)
        return Group {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("nextSalat")).font(Fonts.t(13, .semibold))
                HStack(alignment: .firstTextBaseline, spacing: 8) { Text(pr.label).font(Fonts.t(28, .semibold)); Text(Model.left(m.now, t)).font(Fonts.n(28)) }
                Text("\(Model.clock(t)) · \(Salat.here.name)").font(Fonts.t(13))
            }
            .foregroundStyle(night ? Color.white : Color(red: 0.03, green: 0.13, blue: 0.3))
            .shadow(color: night ? .black.opacity(0.5) : .clear, radius: 6)
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: 150 * p.scale, alignment: .topLeading)
        .background(alignment: .bottom) { Art.backdrop(night ? "bg-night.jpg" : "bg-day.jpg").overlay(LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)).allowsHitTesting(false) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    var claude: some View {
        Card {
            HStack(spacing: 14) {
                let pct = m.active?.worst?.pct
                MiniRing(progress: (pct ?? 0) / 100, color: (pct ?? 0) >= 80 ? K.amber : K.green, size: 50, line: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pct.map { "\(Int($0)) %" } ?? "—").font(Fonts.n(24))
                    Text(L.t("claude")).font(Fonts.t(13)).foregroundStyle(p.muted)
                }
            }
        }
    }

    static func longDate(_ d: Date) -> String {
        let f = DateFormatter()
        let id: String = switch Prefs.shared.lang { case .en: "en_US"; case .ar: "ar_MA"; default: "fr_FR" }
        f.locale = Locale(identifier: id)
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d).capitalized
    }
}

// MARK: Clipboard

struct ClipTab: View {
    @ObservedObject var c = Clipboard.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Chip(label: L.t("all"), on: c.filter == nil && !c.pinnedOnly) { c.filter = nil; c.pinnedOnly = false }
                Chip(label: L.t("pinned"), on: c.pinnedOnly, icon: "pin.fill") { c.pinnedOnly.toggle(); c.filter = nil }
                Chip(label: L.t("text"), on: c.filter == .text) { c.filter = .text; c.pinnedOnly = false }
                Chip(label: L.t("links"), on: c.filter == .link) { c.filter = .link; c.pinnedOnly = false }
                Chip(label: L.t("images"), on: c.filter == .image) { c.filter = .image; c.pinnedOnly = false }
                Chip(label: L.t("colors"), on: c.filter == .color) { c.filter = .color; c.pinnedOnly = false }
                Chip(label: L.t("code"), on: c.filter == .code) { c.filter = .code; c.pinnedOnly = false }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                    TextField(L.t("search"), text: $c.query).textFieldStyle(.plain).font(Fonts.t(13)).frame(width: 150)
                }.padding(.horizontal, 12).frame(height: 30 * p.scale).background(Capsule().fill(p.card2))
                Text("\(c.items.count)").font(Fonts.n(12)).foregroundStyle(p.muted)
            }
            let items = c.shown
            if items.isEmpty {
                HStack { Spacer(); VStack(spacing: 10) { if p.sprites { Art.sprite("bird", 70) }; Text(L.t("emptyClip")).font(Fonts.t(14)).foregroundStyle(p.muted) }; Spacer() }
                    .frame(height: 270 * p.scale)
            } else {
                Scroller(horizontal: true) {
                    LazyHStack(spacing: 10) { ForEach(items) { ClipCard(clip: $0) } }
                }.frame(height: 270 * p.scale)
            }
        }
    }
}

struct ClipCard: View {
    let clip: Clip
    @ObservedObject var c = Clipboard.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Button { c.copy(clip) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(kindWord).font(Fonts.t(11.5, .semibold)).foregroundStyle(p.muted)
                    Spacer()
                    if clip.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(p.tint) }
                    Text(Model.ago(clip.at, now: Date())).font(Fonts.t(11)).foregroundStyle(p.muted)
                }
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if let app = clip.app { Text(app).font(Fonts.t(11)).foregroundStyle(p.muted).lineLimit(1) }
            }
            .padding(12)
            .frame(width: 210 * p.scale, height: 262 * p.scale)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.card2))
            .overlay {
                if c.flash == clip.id {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.tint.opacity(0.92))
                        .overlay(Text(L.t("copied")).font(Fonts.t(15, .semibold)).foregroundStyle(.white))
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: c.flash)
        }
        .buttonStyle(.island)
        .contextMenu {
            Button(clip.pinned ? "Unpin" : "📌 Pin") { c.pin(clip) }
            Button("✕") { c.remove(clip) }
            Divider()
            Button("✕ all (not pinned)") { c.clearUnpinned() }
        }
    }
    var kindWord: String { switch clip.kind { case .text: L.t("text"); case .link: L.t("links"); case .color: L.t("colors"); case .code: L.t("code"); case .image: L.t("images"); case .file: "Fichier" } }
    @ViewBuilder var content: some View {
        switch clip.kind {
        case .color:
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Clipboard.color(clip.text)).frame(height: 58)
                Text(clip.text.uppercased()).font(Fonts.t(15, .semibold))
            }
        case .link:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "link").foregroundStyle(p.tint)
                Text(clip.text.replacingOccurrences(of: "https://", with: "")).font(Fonts.t(14, .semibold)).lineLimit(6)
            }
        case .code:
            Text(clip.text).font(.system(size: 11.5 * p.scale, design: .monospaced)).foregroundStyle(Color(red: 0.6, green: 0.89, blue: 0.71)).lineLimit(12)
        case .image:
            if let u = c.imageURL(clip), let img = NSImage(contentsOf: u) {
                Color.clear.frame(maxWidth: .infinity).frame(height: 80)
                    .background { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false) }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Text(clip.text).font(Fonts.t(11)).foregroundStyle(p.muted)
        case .file:
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: clip.text)).resizable().frame(width: 38, height: 38)
                Text(URL(fileURLWithPath: clip.text).lastPathComponent).font(Fonts.t(13, .semibold)).lineLimit(3)
            }
        case .text:
            Text(clip.text).font(Fonts.t(13.5)).lineLimit(11)
        }
    }
}

// MARK: Outils

struct WorkCards: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: NotchUI
    @ObservedObject var p = Prefs.shared
    @ObservedObject var f = Focus.shared
    @ObservedObject var note = QuickNote.shared
    @ObservedObject var agenda: Agenda
    @ObservedObject var sys = SystemInfo.shared
    init(m: Model, ui: NotchUI) { self.m = m; self.ui = ui; self.agenda = m.agenda }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(HomeTab.longDate(m.now)).font(Fonts.t(15, .semibold))
                Spacer()
                Text("CPU \(sys.cpu) % · RAM \(sys.ram) %").font(Fonts.t(12.5)).foregroundStyle(p.muted)
            }
            HStack(spacing: 12) {
                tasks; focus; notes; cal
            }
            .frame(height: 300 * p.scale)
        }
    }

    func colored<C: View>(_ c: Color, @ViewBuilder _ v: () -> C) -> some View {
        v().padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(c))
            .foregroundStyle(.white)
    }
    func row(_ s: String) -> some View {
        Text(s).font(Fonts.t(13.5)).lineLimit(2).padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.2)))
    }

    var tasks: some View {
        colored(Color(red: 0.18, green: 0.44, blue: 0.88)) {
            VStack(alignment: .leading, spacing: 7) {
                HStack { Text(L.t("tasks")).font(Fonts.t(20, .semibold)); Spacer()
                    Button(L.t("board")) { m.openBoard?() }.buttonStyle(.island).font(Fonts.t(12, .semibold)).opacity(0.85) }
                Scroller() {
                    VStack(spacing: 6) {
                        ForEach(m.taches.filter { $0.statut != .fait }.prefix(8)) { t in
                            HStack(spacing: 8) {
                                Button { m.move(t, to: .fait) } label: { Image(systemName: "circle").font(.system(size: 14)) }.buttonStyle(.island)
                                Text("\(t.projet) · \(t.titre)").font(Fonts.t(13)).lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.2)))
                        }
                    }
                }
                HStack(spacing: 6) {
                    TextField(L.t("newTask"), text: $ui.newTask).textFieldStyle(.plain).font(Fonts.t(13))
                        .onSubmit { addTask() }
                    Button { addTask() } label: { Image(systemName: "plus") }.buttonStyle(.island)
                }
                .padding(.horizontal, 10).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.12)))
            }
        }
    }
    func addTask() {
        let s = ui.newTask.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        // « projet: titre », else « Divers »
        let parts = s.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, !parts[0].isEmpty, parts[0].count < 24 { m.addTache(parts[1], projet: parts[0]) } else { m.addTache(s, projet: "Divers") }
        ui.newTask = ""
    }

    var focus: some View {
        colored(Color(red: 0.46, green: 0.27, blue: 0.88)) {
            VStack(spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(Focus.Mode.allCases, id: \.self) { md in
                        Button { f.mode = md; if md == .focus { f.set(25) } else if md == .timer { f.set(5) } } label: {
                            Text(L.t(md.rawValue)).font(Fonts.t(12, .semibold)).padding(.horizontal, 9).frame(height: 26)
                                .foregroundStyle(f.mode == md ? Color(red: 0.29, green: 0.15, blue: 0.7) : .white)
                                .background(Capsule().fill(f.mode == md ? Color.white : .clear))
                        }.buttonStyle(.island)
                    }
                }.padding(3).background(Capsule().fill(.black.opacity(0.2)))
                Spacer(minLength: 0)
                if f.mode == .alarm {
                    DatePicker("", selection: $f.alarmAt, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field).font(Fonts.n(30)).frame(width: 120)
                    Text(f.alarmOn ? "⏰ \(Model.clock(f.alarmAt))" : " ").font(Fonts.t(13))
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { c in Text(Focus.mmss(f.left(c.date))).font(Fonts.n(56)).contentTransition(.numericText(countsDown: true)) }
                    if !f.running {
                        HStack(spacing: 16) {
                            Button { f.set(f.minutes - 5) } label: { Image(systemName: "minus") }.buttonStyle(.island)
                            Text("\(f.minutes) \(L.t("min"))").font(Fonts.t(13))
                            Button { f.set(f.minutes + 5) } label: { Image(systemName: "plus") }.buttonStyle(.island)
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button { f.running ? f.pause() : f.start() } label: {
                        Text(f.mode == .alarm ? (f.alarmOn ? L.t("off") : L.t("on")) : (f.running ? L.t("pause") : L.t("start")))
                            .font(Fonts.t(14, .semibold)).foregroundStyle(Color(red: 0.29, green: 0.15, blue: 0.7))
                            .padding(.horizontal, 22).frame(height: 36).background(Capsule().fill(.white))
                    }.buttonStyle(.island)
                    if f.mode != .alarm, f.running || f.pausedLeft != nil {
                        Button { f.reset() } label: { Image(systemName: "arrow.counterclockwise").frame(width: 36, height: 36).background(Circle().fill(.white.opacity(0.2))) }.buttonStyle(.island)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomTrailing) { if p.sprites { Art.sprite("tea", 54).offset(x: 6, y: 6) } }
        }
    }

    var notes: some View {
        colored(Color(red: 0.91, green: 0.47, blue: 0.17)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("notes")).font(Fonts.t(20, .semibold))
                ZStack(alignment: .topLeading) {
                    if note.text.isEmpty { Text(L.t("notesHint")).font(Fonts.t(14)).opacity(0.6).padding(.top, 1).padding(.leading, 5) }
                    TextEditor(text: $note.text).font(Fonts.t(14)).scrollContentBackground(.hidden).foregroundStyle(.white)
                }
            }
        }
    }

    var cal: some View {
        colored(Color(red: 0.85, green: 0.26, blue: 0.48)) {
            VStack(alignment: .leading, spacing: 7) {
                Text(L.t("agenda")).font(Fonts.t(20, .semibold))
                Text(L.t("today")).font(Fonts.t(12.5)).opacity(0.8)
                if !agenda.allowed {
                    Spacer()
                    Button { agenda.ask() } label: { Text(L.t("connectCal")).font(Fonts.t(13, .semibold)).padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(.white.opacity(0.25))) }.buttonStyle(.island)
                    Spacer()
                } else if agenda.meetings.isEmpty {
                    Spacer(); Text(L.t("noMeetings")).font(Fonts.t(13.5)).opacity(0.85); Spacer()
                } else {
                    ForEach(agenda.meetings.prefix(5)) { mt in
                        HStack(spacing: 8) {
                            Text(Model.clock(mt.start)).font(Fonts.n(13))
                            Text(mt.title).font(Fonts.t(13)).lineLimit(1)
                            Spacer(minLength: 0)
                            if let l = mt.link { Button { NSWorkspace.shared.open(l) } label: { Image(systemName: "video.fill") }.buttonStyle(.island) }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.2)))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: Caméra · Son

struct CamTab: View {
    @ObservedObject var cam = Camera.shared
    @ObservedObject var a = Audio.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if cam.on { CameraPreview(session: cam.session) } else {
                    LinearGradient(colors: [Color(white: 0.16), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
                    VStack(spacing: 12) {
                        Image(systemName: cam.denied ? "video.slash.fill" : "video.fill").font(.system(size: 34)).foregroundStyle(.white.opacity(0.5))
                        Text(cam.denied ? L.t("camAsk") : L.t("camOff")).font(Fonts.t(14)).foregroundStyle(.white.opacity(0.6))
                        Button { if cam.denied, let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(u) } else { cam.start() } } label: {
                            Text(L.t("camOn")).font(Fonts.t(14, .semibold)).foregroundStyle(.black).padding(.horizontal, 18).frame(height: 36).background(Capsule().fill(.white))
                        }.buttonStyle(.island)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if cam.on {
                    HStack(spacing: 6) { Circle().fill(K.green).frame(width: 7, height: 7); Text(L.t("mirror")).font(Fonts.t(12, .semibold)) }
                        .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 28).background(Capsule().fill(.black.opacity(0.5))).padding(12)
                }
            }
            .overlay(alignment: .topTrailing) {
                if cam.on { Button { cam.stop() } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Circle().fill(.black.opacity(0.5))) }.buttonStyle(.island).padding(12) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .frame(maxWidth: .infinity)

            VStack(spacing: 12) {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(L.t("sound")).font(Fonts.t(20, .semibold))
                            Spacer()
                            Text("\(Int(a.volume * 100))").font(Fonts.n(22))
                            Button { a.toggleMute() } label: { Image(systemName: a.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 32, height: 32).background(Circle().fill(p.card2)) }.buttonStyle(.island)
                        }
                        Slider(value: $a.volume, in: 0...1).tint(p.tint)
                        Text(L.t("output")).font(Fonts.t(12, .semibold)).foregroundStyle(p.muted)
                        Scroller() {
                            VStack(spacing: 6) { ForEach(a.devices.filter(\.output)) { d in device(d, on: d.id == a.output) { a.use(d, output: true) } } }
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L.t("input")).font(Fonts.t(17, .semibold))
                        Scroller(horizontal: true) {
                            HStack(spacing: 6) { ForEach(a.devices.filter(\.input)) { d in Chip(label: d.name, on: d.id == a.input, icon: "mic.fill") { a.use(d, output: false) } } }
                        }
                    }
                }.frame(height: 96 * p.scale)
            }
            .frame(width: 360 * p.scale)
        }
        .frame(height: 330 * p.scale)
        .onAppear { a.refresh() }
        .onDisappear { cam.stop() }
    }
    func device(_ d: Audio.Device, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack {
                Image(systemName: d.name.lowercased().contains("airpods") ? "airpodspro" : d.name.lowercased().contains("macbook") ? "laptopcomputer" : "hifispeaker.fill")
                Text(d.name).font(Fonts.t(13.5)).lineLimit(1)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(p.tint) }
            }
            .padding(.horizontal, 12).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? p.tint.opacity(0.18) : p.card2))
        }.buttonStyle(.island)
    }
}

// MARK: Sessions

struct AgentsTab: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prefs.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("\(m.sessions.count) \(L.t("sessionsN"))").font(Fonts.t(15, .semibold))
                Spacer()
                Chip(label: L.t("answerHere"), on: m.answerFromIsland, icon: "hand.raised.fill") { m.answerFromIsland.toggle() }
                Chip(label: L.t("recordings"), icon: "waveform") { m.openNotes?(nil) }
                Chip(label: L.t("board"), icon: "rectangle.split.3x1.fill") { m.openBoard?() }
            }
            if m.sessions.isEmpty {
                HStack { Spacer(); VStack(spacing: 8) { if p.sprites { Art.sprite("bird", 80) }; Text(L.t("noSessions")).font(Fonts.t(14)).foregroundStyle(p.muted) }; Spacer() }.frame(height: 200)
            } else {
                Scroller() {
                    VStack(spacing: 8) { ForEach(m.sessions) { s in row(s) } }
                }.frame(maxHeight: 330 * p.scale)
            }
        }
        .overlay(alignment: .bottomTrailing) { if p.sprites, !m.sessions.isEmpty { Art.sprite("bird", 64).offset(x: 4, y: 10).allowsHitTesting(false) } }
    }
    func row(_ s: ClaudeSession) -> some View {
        let (color, word): (Color, String) = switch s.state {
        case .working: (K.green, "khddam")
        case .done: (Color(white: 0.45), "sala · \(Model.ago(s.since, now: m.now))")
        case .waiting(let w): (K.amber, "kaytsenna: \(w)")
        case .asks(let q): (K.cyan, "kaysowlek: \(q)")
        }
        let hot: Bool = { if case .waiting = s.state { return true }; if case .asks = s.state { return true }; return false }()
        return Button { m.open(s) } label: {
            HStack(spacing: 14) {
                Circle().fill(color).frame(width: 10, height: 10).overlay(Circle().stroke(color.opacity(0.25), lineWidth: hot ? 8 : 0))
                Text(s.name).font(Fonts.t(15, .semibold)).lineLimit(1).fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    Text(word).font(Fonts.t(13)).foregroundStyle(hot ? color : p.muted).lineLimit(1)
                    if !s.title.isEmpty { Text(s.title).font(Fonts.t(12)).foregroundStyle(p.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(p.muted)
            }
            .padding(.horizontal, 18).padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(hot ? color.opacity(0.12) : p.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(hot ? color.opacity(0.35) : .clear, lineWidth: 1))
            .opacity({ if case .done = s.state { return 0.6 }; return 1 }())
        }.buttonStyle(.island)
    }
}

// MARK: Quran

struct QuranTab: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: NotchUI
    @ObservedObject var p = Prefs.shared
    var page: Int { ui.quranPage ?? m.nextPage }
    var body: some View {
        VStack(spacing: 10) {
            salatStrip
            quran
        }
    }

    var salatStrip: some View {
        let next = m.nextPrayer.0
        let night = p.night(m.now)
        return HStack {
            ForEach(m.today, id: \.0) { pr, t in
                VStack(spacing: 3) {
                    Text(pr.label).font(Fonts.t(12.5, .semibold)).opacity(0.8)
                    Text(Model.clock(t)).font(Fonts.n(20)).foregroundStyle(pr == next ? Color(red: 1, green: 0.83, blue: 0.42) : .white)
                }.frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 12)
        .background(Art.backdrop(night ? "sky-night.jpg" : "sky-day.jpg").overlay(Color.black.opacity(night ? 0.25 : 0.35)).allowsHitTesting(false).clipped())
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    var quran: some View {
        let ayat = Quran.page(page)
        let ink = Color(red: 0.11, green: 0.16, blue: 0.15)
        let gold = Color(red: 0.48, green: 0.40, blue: 0.22)
        let green = Color(red: 0.13, green: 0.35, blue: 0.29)
        return VStack(spacing: 6) {
            HStack {
                Text("\(L.t("page")) \(page) / \(Quran.pages)").font(Fonts.t(13, .semibold)).foregroundStyle(gold)
                Spacer()
                if let s = ayat.first?.suraName { Text("سُورَةُ \(s)").font(.custom(Quran.fontName, size: 24 * p.scale)).foregroundStyle(green) }
                Spacer()
                Text("\(L.t("khatma")) · \(Int(Double(m.pagesRead) / Double(Model.khatmaPages) * 100)) %").font(Fonts.t(13, .semibold)).foregroundStyle(gold)
            }
            Scroller() {
                VStack(spacing: 10) {
                    ForEach(Quran.segments(ayat)) { seg in
                        if let sura = seg.sura {
                            Text(sura).font(.custom(Quran.fontName, size: 26 * p.scale)).foregroundStyle(green)
                                .padding(.horizontal, 30).padding(.vertical, 4)
                                .background(Capsule().stroke(gold.opacity(0.5), lineWidth: 1))
                        }
                        if let b = seg.basmala { Text(b).font(.custom(Quran.fontName, size: 28 * p.scale)).foregroundStyle(ink) }
                        Text(seg.text).font(.custom(Quran.fontName, size: 31 * p.scale)).foregroundStyle(ink)
                            .lineSpacing(14).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)
                .padding(.vertical, 6)
            }
            .frame(height: 330 * p.scale)
            HStack(spacing: 10) {
                qbtn("chevron.backward", nil, light: true) { ui.quranPage = max(1, page - 1) }
                qbtn(nil, L.t("plusPage"), light: false) {
                    if page == m.nextPage { m.pagesRead = min(Model.khatmaPages, m.pagesRead + 1) }
                    ui.quranPage = nil
                }
                qbtn("chevron.forward", nil, light: true) { ui.quranPage = min(Quran.pages, page + 1) }
                Spacer().frame(width: 20)
                qbtn("sun.max.fill", L.t("adhkarS"), light: true) { m.openAdhkar(sabah: true) }
                qbtn("moon.fill", L.t("adhkarM"), light: true) { m.openAdhkar(sabah: false) }
            }
        }
        .padding(.horizontal, 64).padding(.top, 30).padding(.bottom, 26)
        .background(
            ZStack { Color(red: 0.985, green: 0.957, blue: 0.886); Art.backdrop("quran-frame.jpg") }.allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .bottomLeading) { if p.sprites { Art.sprite("lantern", 70).offset(x: -26, y: 18).allowsHitTesting(false) } }
    }
    func qbtn(_ icon: String?, _ label: String?, light: Bool, _ a: @escaping () -> Void) -> some View {
        let green = Color(red: 0.13, green: 0.35, blue: 0.29)
        return Button(action: a) {
            HStack(spacing: 6) { if let icon { Image(systemName: icon) }; if let label { Text(label).lineLimit(1).fixedSize() } }
                .font(Fonts.t(13.5, .semibold))
                .foregroundStyle(light ? green : .white)
                .padding(.horizontal, label == nil ? 0 : 16).frame(minWidth: 36).frame(height: 36)
                .background(Capsule().fill(light ? Color(red: 0.94, green: 0.89, blue: 0.77) : green))
        }.buttonStyle(.island)
    }
}

// MARK: Réglages

struct SettingsTab: View {
    @ObservedObject var p = Prefs.shared
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Art.lockup(18); Spacer(); Text("v0.1").font(Fonts.n(11)).foregroundStyle(p.muted) }
                    row(L.t("lang")) {
                        Chip(label: "Darija", on: p.lang == .dar) { p.lang = .dar }
                        Chip(label: "Français", on: p.lang == .fr) { p.lang = .fr }
                        Chip(label: "English", on: p.lang == .en) { p.lang = .en }
                        Chip(label: "العربية", on: p.lang == .ar) { p.lang = .ar }
                    }
                    row(L.t("faith")) {
                        PopButton(key: "faith", items: { [(Prefs.Faith.islam, "d-quran", "fIslam"), (.christian, "d-bible", "fChristian"), (.jewish, "d-torah", "fJewish"), (.spiritual, "d-leaf", "fSpiritual"), (.none, "d-learn", "fNone"), (.unsaid, "d-private", "fUnsaid")].map { f in Pop.Item(art: f.1, title: L.t(f.2), tint: p.tint) { p.faith = f.0 } } }) {
                            HStack(spacing: 6) { Art.icon(NotchUI.Tab.quran.art, 18); Text(L.t(["islam": "fIslam", "christian": "fChristian", "jewish": "fJewish", "spiritual": "fSpiritual", "none": "fNone", "unsaid": "fUnsaid"][p.faith.rawValue]!)); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
                                .font(Fonts.t(12.5, .semibold)).padding(.horizontal, 12).frame(height: 30 * p.scale).background(Capsule().fill(p.card2))
                        }
                        Chip(label: L.t("redoOnboarding"), icon: "sparkles") { Onboarding.shared.restart() }
                    }
                    row(L.t("place")) {
                        Chip(label: L.t("placeTop"), on: p.placement == .top, icon: "rectangle.topthird.inset.filled") { p.placement = .top }
                        Chip(label: L.t("placeEdge"), on: p.placement == .edge, icon: "rectangle.righthalf.inset.filled") { p.placement = .edge }
                    }
                    row(L.t("align")) {
                        Chip(label: L.t("left"), on: p.align == .left, icon: "align.horizontal.left.fill") { p.align = .left }
                        Chip(label: L.t("center"), on: p.align == .center, icon: "align.horizontal.center.fill") { p.align = .center }
                        Chip(label: L.t("right"), on: p.align == .right, icon: "align.horizontal.right.fill") { p.align = .right }
                    }
                    row(L.t("size")) {
                        Chip(label: L.t("normal"), on: p.size == .normal) { p.size = .normal }
                        Chip(label: L.t("large"), on: p.size == .large) { p.size = .large }
                    }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    row(L.t("color")) {
                        ForEach(Prefs.accents.indices, id: \.self) { i in
                            Button { p.accent = i } label: {
                                Circle().fill(Prefs.accents[i].1).frame(width: 24, height: 24)
                                    .overlay(Circle().stroke(p.text, lineWidth: p.accent == i ? 2.5 : 0).padding(-4))
                            }.buttonStyle(.island).help(Prefs.accents[i].0)
                        }
                    }
                    row(L.t("theme")) {
                        Chip(label: L.t("dark"), on: p.theme == .dark, icon: "moon.fill") { p.theme = .dark }
                        Chip(label: L.t("lightT"), on: p.theme == .light, icon: "sun.max.fill") { p.theme = .light }
                    }
                    row(L.t("decor")) {
                        Chip(label: L.t("auto"), on: p.decor == .auto) { p.decor = .auto }
                        Chip(label: L.t("day"), on: p.decor == .day) { p.decor = .day }
                        Chip(label: L.t("night"), on: p.decor == .night) { p.decor = .night }
                    }
                    row(L.t("motion")) {
                        Chip(label: L.t("best"), on: p.motion == .best) { p.motion = .best }
                        Chip(label: L.t("balanced"), on: p.motion == .balanced) { p.motion = .balanced }
                        Chip(label: L.t("lightM"), on: p.motion == .light) { p.motion = .light }
                        Chip(label: L.t("still"), on: p.motion == .still) { p.motion = .still }
                    }
                    if p.muslim {
                        row(L.t("adhanVoice")) {
                            Chip(label: "Mokhtar Hadj Slimane", on: !p.adhanMine) { p.adhanMine = false }
                            // his file: picks one the first time, then switches to it; picks again once it is on
                            Chip(label: p.adhanFile.isEmpty ? L.t("adhanMine") : Self.short(URL(fileURLWithPath: p.adhanFile).deletingPathExtension().lastPathComponent),
                                 on: p.adhanMine, icon: "folder.fill") {
                                let have = !p.adhanFile.isEmpty && FileManager.default.fileExists(atPath: p.adhanFile)
                                if p.adhanMine || !have { Prefs.pickAdhanFile() } else { p.adhanMine = true }
                            }.help(L.t("adhanPick"))
                            Chip(label: L.t("adhanListen"), icon: "play.fill") { Sound.adhanPlaying ? Sound.stopAdhan() : Sound.play(.adhan) }
                        }
                    }
                    HStack(spacing: 8) {
                        Chip(label: L.t("sprites"), on: p.sprites, icon: "pawprint.fill") { p.sprites.toggle() }
                        Chip(label: L.t("lyricsP"), on: p.lyrics, icon: "quote.bubble.fill") { p.lyrics.toggle() }
                        Spacer()
                        Chip(label: L.t("quit"), icon: "power") { NSApp.terminate(nil) }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    static func short(_ s: String) -> String { s.count > 20 ? s.prefix(19).trimmingCharacters(in: .whitespaces) + "…" : s }
    func row<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(Fonts.t(12, .semibold)).foregroundStyle(p.muted)
            HStack(spacing: 6) { c() }
        }
    }
}

/// A ScrollView, except in `--render-notch` where it lays the content out flat (ImageRenderer draws no
/// scroll views).
@MainActor enum Render { static var still = false }
struct Scroller<C: View>: View {
    var horizontal = false
    @ViewBuilder var content: C
    var body: some View {
        if Render.still { if horizontal { HStack(spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading).clipped() } else { VStack(spacing: 0) { content }.frame(maxHeight: .infinity, alignment: .top).clipped() } }
        else { ScrollView(horizontal ? .horizontal : .vertical, showsIndicators: false) { content } }
    }
}

// MARK: Adhkar in the notch: big, on the ivory page like the Qur'an

struct NotchAdhkar: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prefs.shared
    var body: some View {
        let ink = Color(red: 0.11, green: 0.16, blue: 0.15)
        let gold = Color(red: 0.48, green: 0.40, blue: 0.22)
        let green = Color(red: 0.13, green: 0.35, blue: 0.29)
        let sand = Color(red: 0.94, green: 0.89, blue: 0.77)
        if let r = m.reader, let d = r.current {
            VStack(spacing: 12) {
                HStack {
                    Label(r.sabah ? L.t("adhkarS") : L.t("adhkarM"), systemImage: r.sabah ? "sun.max.fill" : "moon.stars.fill")
                        .font(Fonts.t(15, .semibold)).foregroundStyle(green)
                    Spacer()
                    Text("\(r.index + 1) / \(r.list.count)").font(Fonts.n(15)).foregroundStyle(gold)
                }
                let size: CGFloat = (d.content.count > 500 ? 21 : d.content.count > 220 ? 24 : 29) * p.scale
                let text = Text(d.content).font(.custom("Geeza Pro", size: size)).foregroundStyle(ink)
                    .lineSpacing(size * 0.45).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .environment(\.layoutDirection, .rightToLeft)
                if d.content.count > 380 { Scroller() { text.fixedSize(horizontal: false, vertical: true).padding(.vertical, 4) }.frame(height: 300 * p.scale) }
                else { text.fixedSize(horizontal: false, vertical: true).padding(.vertical, 6) }
                Text(d.countDescription).font(.custom("Geeza Pro", size: 15)).foregroundStyle(gold)
                HStack(spacing: 10) {
                    Button { m.dismissAlert() } label: { pill(L.t("close"), nil, fill: sand, fg: green) }.buttonStyle(.island)
                    Spacer()
                    Button { m.countDhikr() } label: {
                        ZStack {
                            Circle().fill(r.counted >= d.count ? green : sand)
                            Circle().trim(from: 0, to: CGFloat(r.counted) / CGFloat(max(d.count, 1)))
                                .stroke(green, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).padding(3)
                            Text("\(r.counted)/\(d.count)").font(Fonts.n(19)).foregroundStyle(r.counted >= d.count ? .white : green)
                        }.frame(width: 72, height: 72)
                    }.buttonStyle(.island).help("Kol merra tgoulha, clicki")
                    Spacer()
                    Button { m.nextDhikr() } label: { pill(L.t("next"), "chevron.forward", fill: green, fg: .white) }.buttonStyle(.island)
                }
            }
            .padding(.horizontal, 54).padding(.top, 26).padding(.bottom, 22)
            .frame(width: 760 * p.scale)
            .background(ZStack { Color(red: 0.985, green: 0.957, blue: 0.886); Art.backdrop("quran-frame.jpg") }.allowsHitTesting(false))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .animation(p.spring, value: r.index)
        }
    }
    func pill(_ s: String, _ icon: String?, fill: Color, fg: Color) -> some View {
        HStack(spacing: 6) { Text(s); if let icon { Image(systemName: icon) } }
            .font(Fonts.t(14, .semibold)).foregroundStyle(fg)
            .padding(.horizontal, 18).frame(height: 38).background(Capsule().fill(fill))
    }
}


// MARK: Motivation (tahfiz words + the day's défis), on Accueil

struct MotivationRow: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prefs.shared
    var word: String {
        let pool = Prefs.muslimNow ? Rappels.tahfiz : Rappels.tahfiz.filter { !["Niyya", "Bismillah", "Ajr"].contains(where: $0.contains) }
        let doy = Calendar.current.ordinality(of: .day, in: .year, for: m.now) ?? 0
        let slot = Calendar.current.component(.hour, from: m.now) / 2
        return pool[(doy * 7 + slot) % pool.count]
    }
    var body: some View {
        HStack(spacing: 12) {
            Card(pad: 14) {
                HStack(spacing: 14) {
                    Art.icon("d-focus", 54).wobble()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.t("motivation")).font(Fonts.t(12, .semibold)).foregroundStyle(p.tint)
                        Text(word).font(Fonts.t(15, .medium)).fixedSize(horizontal: false, vertical: true).lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 340 * p.scale)
            Card(pad: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L.t("defisToday")).font(Fonts.t(15, .semibold))
                        Spacer()
                        Text("\(m.answeredToday) / \(m.defis.count)").font(Fonts.n(13)).foregroundStyle(p.muted)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(m.defis) { d in defi(d) } }
                    }
                }
            }
        }
        .frame(height: 118 * p.scale)
    }
    func defi(_ d: Defi) -> some View {
        let today = m.answers[Store.day(m.now)]?[d.id]
        let streak = Defis.streak(d.id, in: m.answers, now: m.now)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(d.text).font(Fonts.t(12.5, .semibold)).lineLimit(1)
                if streak > 1 { Text("🔥\(streak)").font(Fonts.n(11)) }
            }
            HStack(spacing: 6) {
                pick(L.t("yes"), on: today == true, K.green) { m.answer(d, true) }
                pick(L.t("no"), on: today == false, K.red) { m.answer(d, false) }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(today == true ? K.green.opacity(0.14) : p.card2))
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: today)
    }
    func pick(_ t: String, on: Bool, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(Fonts.t(12, .semibold)).foregroundStyle(on ? .white : p.text)
                .padding(.horizontal, 12).frame(height: 26)
                .background(Capsule().fill(on ? c : p.bg.opacity(0.6)))
                .scaleEffect(on ? 1.08 : 1)
        }.buttonStyle(.island)
    }
}

extension HomeTab {
    /// For everyone not following the prayer times: the day, the weather, the city, on the painted rooftop.
    var dayCard: some View {
        let night = p.night(m.now)
        let f = DateFormatter(); f.dateFormat = "EEEE d MMMM"; f.locale = Locale(identifier: p.lang == .en ? "en" : "fr")
        return VStack(alignment: .leading, spacing: 4) {
            Text(f.string(from: m.now).capitalized).font(Fonts.t(13, .semibold)).foregroundStyle(.white.opacity(0.85))
            Text(Model.clock(m.now)).font(Fonts.n(34)).foregroundStyle(.white)
            if let t = sys.temp { Text("\(t)° · \(Salat.here.name)").font(Fonts.t(13)).foregroundStyle(.white.opacity(0.85)) }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .bottom) { Art.backdrop(night ? "bg-night.jpg" : "bg-day.jpg").overlay(LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)).allowsHitTesting(false) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    /// Off-screen renders draw AppKit-backed modifiers (drop targets, menus) as yellow boxes: skip them there.
    @ViewBuilder func live<V: View>(_ f: (Self) -> V) -> some View { if Render.still { self } else { f(self) } }
}

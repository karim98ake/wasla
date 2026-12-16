import SwiftUI

// Sizes and colours copied from design/island-v4-approved.html
enum K {
    static let railWidth: CGFloat = 58
    static let fillet: CGFloat = 30
    /// The liquid shoulder where the bulge leaves the rail, and the bulge's outer corners.
    static let joint: CGFloat = 18
    static let corner: CGFloat = 20
    /// The window: a fixed strip on the right edge. The shape moves inside it, the window never does,
    /// so the spring stays smooth (LiveIsland's trick).
    static let canvasWidth: CGFloat = 500
    /// Between the top of the screen (under the menu bar) and the island's first curve.
    static let topGap: CGFloat = 70

    static let green = Color(red: 43/255, green: 217/255, blue: 143/255)    // Succès #2BD98F
    static let amber = Color(red: 1, green: 181/255, blue: 71/255)          // Attention #FFB547
    static let orange = Color(red: 232/255, green: 97/255, blue: 44/255)
    static let yellow = Color(red: 1, green: 214/255, blue: 10/255)
    static let blue = Color(red: 91/255, green: 140/255, blue: 1)           // Info #5B8CFF
    static let red = Color(red: 1, green: 77/255, blue: 94/255)             // Erreur #FF4D5E
    static let purple = Color(red: 191/255, green: 90/255, blue: 242/255)
    static let cyan = Color(red: 100/255, green: 210/255, blue: 1)
    static let gray2 = Color(red: 142/255, green: 142/255, blue: 147/255)
    static let track = Color(white: 0.17)
    static let chip = Color(white: 0.11)
    // Wasla brand (brand/kits · projet Wasla)
    static let pink = Color(red: 1, green: 46/255, blue: 138/255)
    static let ink = Color(red: 11/255, green: 10/255, blue: 18/255)
    static let gradient = LinearGradient(colors: [Color(red: 26/255, green: 11/255, blue: 61/255), Color(red: 194/255, green: 24/255, blue: 122/255),
                                                   Color(red: 1, green: 46/255, blue: 138/255), Color(red: 1, green: 106/255, blue: 43/255)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Motion taken from LiveIsland (charonova/LiveIsland, MIT): a soft spring with a hint of bounce for
/// the shape, content settling in just after it starts to grow and leaving fast; a short ease under
/// Reduce Motion.
enum Motion {
    static func shape(reduced: Bool) -> Animation { reduced ? .easeInOut(duration: 0.18) : .spring(duration: 0.5, bounce: 0.12) }
    static func content(reduced: Bool) -> AnyTransition {
        if reduced { return .opacity }
        return .asymmetric(
            insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.96, anchor: .trailing))
                .animation(.spring(duration: 0.45, bounce: 0.08).delay(0.06)),
            removal: AnyTransition.opacity.animation(.easeOut(duration: 0.14)))
    }
}

/// One black shape: the rail out of the screen's right edge (liquid curves top and bottom), and the
/// bulge that grows out of it to the left with liquid shoulders, like the edge-island reference.
struct IslandShape: Shape {
    var g: Geo

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(g.railH, g.bulgeW), AnimatablePair(g.bulgeH, g.bulgeY)) }
        set { (g.railH, g.bulgeW, g.bulgeH, g.bulgeY) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
    }

    func path(in r: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let R = r.maxX, L = R - K.railWidth, T = g.railTop, B = T + g.railH, f = K.fillet
        let w = max(0, g.bulgeW), h = max(0, g.bulgeH), y0 = g.bulgeY, y1 = y0 + h
        let j = min(K.joint, w / 2), c = min(K.corner, w / 2, h / 2)
        var p = Path()
        p.move(to: pt(R, T))
        p.addCurve(to: pt(L, T + f), control1: pt(R, T + 18), control2: pt(L, T + 12))
        if w > 0.5 {
            p.addLine(to: pt(L, y0 - j))
            p.addQuadCurve(to: pt(L - j, y0), control: pt(L, y0))
            p.addLine(to: pt(L - w + c, y0))
            p.addQuadCurve(to: pt(L - w, y0 + c), control: pt(L - w, y0))
            p.addLine(to: pt(L - w, y1 - c))
            p.addQuadCurve(to: pt(L - w + c, y1), control: pt(L - w, y1))
            p.addLine(to: pt(L - j, y1))
            p.addQuadCurve(to: pt(L, y1 + j), control: pt(L, y1))
        }
        p.addLine(to: pt(L, B - f))
        p.addCurve(to: pt(R, B), control1: pt(L, B - 12), control2: pt(R, B - 18))
        p.closeSubpath()
        return p
    }
}

struct CenterKey: PreferenceKey {
    static let defaultValue: [Block: CGFloat] = [:]
    static func reduce(value: inout [Block: CGFloat], nextValue: () -> [Block: CGFloat]) { value.merge(nextValue()) { $1 } }
}
struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
struct SizeKey: PreferenceKey {
    static let defaultValue: [Pane: CGSize] = [:]
    static func reduce(value: inout [Pane: CGSize], nextValue: () -> [Pane: CGSize]) { value.merge(nextValue()) { $1 } }
}

struct Ring: View {
    var progress: Double
    var color: Color
    var symbol: String
    var fill: Color? = nil
    var symbolColor: Color = .white
    var body: some View {
        ZStack {
            if let fill { Circle().fill(fill) } else {
                Circle().stroke(K.track, lineWidth: 3.5).padding(1.75)
                Circle().trim(from: 0, to: max(0.001, min(1, progress)))
                    .stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(1.75)
            }
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(symbolColor)
        }
        .frame(width: 34, height: 34)
    }
}

// MARK: - the whole island, in one fixed window

struct IslandView: View {
    @ObservedObject var m: Model
    /// The window's height (the screen's, under the menu bar).
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let g = m.geo(top: K.topGap, maxHeight: height)
        let shape = IslandShape(g: g)
        ZStack(alignment: .topTrailing) {
            measuring
            ZStack(alignment: .topTrailing) {
                shape.fill(.black)
                RailItems(m: m).offset(y: K.topGap)
                if let p = m.pane {
                    PaneView(m: m, pane: p)
                        .frame(width: m.sizes[p]?.width, height: m.sizes[p]?.height, alignment: .topLeading)
                        .offset(x: -K.railWidth, y: g.bulgeY)
                        .id(p)
                        .transition(Motion.content(reduced: reduced))
                }
            }
            .frame(width: K.canvasWidth, height: height, alignment: .topTrailing)
            .clipShape(shape)
            .contentShape(shape)
            // the screen edge needs no shadow; the open bulge does, or it is lost on a dark window
            .shadow(color: .black.opacity(m.pane == nil ? 0 : 0.45), radius: 16, y: 6)
            .contextMenu {
                Text("Ach bghiti yban f l-island ?")
                ForEach(Block.allCases) { b in
                    Button { m.toggle(b) } label: { Label(b.title, systemImage: m.isOn(b) ? "checkmark" : "") }
                }
                Divider()
                Button { m.answerFromIsland.toggle() } label: { Label("Jaweb Claude mn l-Island", systemImage: m.answerFromIsland ? "checkmark" : "") }
                Button(m.hder.recording ? "Wa9ef tsjjil (Hder)" : "Notes (Hder)") { m.hder.toggle() }
                Button("Dictée → curseur (⌃⌥D)") { m.hder.toggleDictee() }
                Button("Tsjilat (Hder)") { m.openNotes?(nil) }
                Button("Board des tâches") { m.openBoard?() }
                Button("Adhkar s-sbah") { m.openAdhkar(sabah: true) }
                Button("Adhkar l-3chiya") { m.openAdhkar(sabah: false) }
                Divider()
                Button("Island f l-fou9 (notch)") { Prefs.shared.placement = .top }
                Button("Sedd Island") { NSApp.terminate(nil) }
            }
        }
        .frame(width: K.canvasWidth, height: height, alignment: .topTrailing)
        .foregroundStyle(.white)
        .animation(Motion.shape(reduced: reduced), value: m.pane)
        .animation(Motion.shape(reduced: reduced), value: m.railHeight)
        .animation(Motion.shape(reduced: reduced), value: m.sizes)
    }

    /// Every pane laid out unseen, so the bulge knows its size before it opens.
    var measuring: some View {
        ZStack {
            ForEach(m.shown) { b in
                PaneView(m: m, pane: .block(b), still: true).fixedSize()
                    .background(GeometryReader { g in Color.clear.preference(key: SizeKey.self, value: [.block(b): g.size]) })
            }
            if m.alert != nil {
                PaneView(m: m, pane: .alert, still: true).fixedSize()
                    .background(GeometryReader { g in Color.clear.preference(key: SizeKey.self, value: [.alert: g.size]) })
            }
        }
        .hidden()
        .allowsHitTesting(false)
        .onPreferenceChange(SizeKey.self) { v in
            let r = v.mapValues { CGSize(width: $0.width.rounded(.up), height: $0.height.rounded(.up)) }
            if r != m.sizes { m.sizes = r }
        }
    }
}

// MARK: - the rail: one ring per block

struct RailItems: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(spacing: 10) {
            ForEach(m.shown) { b in
                item(b)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: CenterKey.self, value: [b: g.frame(in: .named("rail")).midY])
                    })
                if b.lineAfter, b != m.shown.last { Rectangle().fill(K.track).frame(width: 22, height: 1) }
            }
        }
        .padding(.vertical, K.fillet + 10)
        .frame(width: K.railWidth)
        .fixedSize()
        .background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
        .coordinateSpace(name: "rail")
        .onPreferenceChange(CenterKey.self) { v in let r = v.mapValues { $0.rounded() }; if r != m.centers { m.centers = r } }
        .onPreferenceChange(HeightKey.self) { h in if h.rounded() != m.railHeight { m.railHeight = h.rounded() } }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
    }

    @ViewBuilder func item(_ b: Block) -> some View {
        VStack(spacing: 3) {
            switch b {
            case .claude:
                let pct = m.active?.worst?.pct
                Ring(progress: (pct ?? 0) / 100, color: (pct ?? 0) >= 90 ? K.red : K.orange, symbol: "asterisk")
                Text(pct.map { "\(Int($0.rounded()))%" } ?? "?")
            case .player:
                Artwork(data: m.playing?.artwork, size: 34)
                Image(systemName: m.playing?.isPlaying == true ? "waveform" : "pause.fill")
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(m.playing?.isPlaying == true ? K.green : K.gray2)
                    .symbolEffect(.variableColor.iterative, isActive: m.playing?.isPlaying == true)
            case .sessions:
                if m.sessions.isEmpty {
                    Text("0").frame(width: 30, height: 22).background(K.chip, in: RoundedRectangle(cornerRadius: 7))
                } else {
                    VStack(spacing: 6) { ForEach(m.sessions) { chip($0) } }
                }
            case .salat:
                let (p, t) = m.nextPrayer
                let prev = m.today.filter { $0.0.isPrayer && $0.1 <= m.now }.last?.1 ?? m.now.addingTimeInterval(-6 * 3600)
                let span = max(1, t.timeIntervalSince(prev))
                Ring(progress: m.alert?.kind == .adhan ? 1 : 1 - t.timeIntervalSince(m.now) / span, color: K.green, symbol: "moon.fill")
                Text(Model.left(m.now, t)).help("\(p.label) · \(Model.clock(t))")
            case .quran:
                Ring(progress: Double(m.pagesRead) / Double(Model.khatmaPages), color: K.yellow, symbol: "book")
                Text("\(Int((Double(m.pagesRead) / Double(Model.khatmaPages) * 100).rounded()))%")
            case .taches:
                let open = m.taches.filter { $0.statut != .fait }.count
                Ring(progress: open + m.doneToday == 0 ? 0 : Double(m.doneToday) / Double(open + m.doneToday), color: K.cyan, symbol: "checklist")
                Text("\(open)")
            case .defis:
                Ring(progress: m.defis.isEmpty ? 0 : Double(m.answeredToday) / Double(m.defis.count), color: K.purple, symbol: "flag.fill")
                Text("\(m.answeredToday)/\(m.defis.count)")
            case .rappels:
                let rows = m.rappelRows
                let done = rows.filter { $0.1 == "Drtha" }.count
                Ring(progress: rows.isEmpty ? 0 : Double(done) / Double(rows.count), color: K.blue, symbol: "bell.fill")
                Text("\(done)/\(rows.count)")
            case .hder:
                switch m.hder.phase {
                case .recording:
                    Ring(progress: Double(m.hder.level), color: K.red, symbol: "mic.fill")
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(Hder.clock(ctx.date.timeIntervalSince(m.hder.started ?? ctx.date))).foregroundStyle(K.red)
                    }
                case .writing, .summarizing, .asking:
                    Ring(progress: 0, color: K.amber, symbol: "ellipsis", fill: K.chip)
                    Text("…")
                default:
                    Ring(progress: 0, color: K.green, symbol: "mic.fill", fill: .white, symbolColor: .black)
                    Text("Hder")
                }
            }
        }
    }

    func chip(_ s: ClaudeSession) -> some View {
        let asking: Bool = switch s.state { case .waiting, .asks: true; default: false }
        let dot: Color = switch s.state { case .working: K.green; case .done: Color(white: 0.35); case .waiting, .asks: K.amber }
        return Text(s.chip)
            .font(.system(size: 10.5, weight: .bold))
            .frame(width: 30, height: 22)
            .background(K.chip, in: RoundedRectangle(cornerRadius: 7))
            .overlay(alignment: .topTrailing) {
                Circle().fill(dot).frame(width: 8, height: 8).overlay(Circle().stroke(.black, lineWidth: 2)).offset(x: 3, y: -3)
            }
            .overlay { if asking { RoundedRectangle(cornerRadius: 9).stroke(K.amber, lineWidth: 2).padding(-3) } }
    }
}

// MARK: - what the bulge shows

struct PaneView: View {
    @ObservedObject var m: Model
    let pane: Pane
    /// The unseen copy that only sizes the bulge: nothing in it ticks.
    var still = false

    var body: some View {
        Group {
            switch pane {
            case .block(let b):
                VStack(alignment: .leading, spacing: 0) { blockView(b) }
                    .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14)
                    .frame(width: width(b), alignment: .leading)
            case .alert:
                if let a = m.alert { alertView(a) }
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: 12))
    }

    func width(_ b: Block) -> CGFloat { switch b { case .sessions: 380; case .quran: 340; case .claude: 300; case .player: 300; case .hder: 380; case .defis: 360; case .taches: 340; case .rappels: 290; default: 250 } }

    func title(_ s: String, _ symbol: String? = nil, _ color: Color = .white) -> some View {
        HStack(spacing: 7) {
            if let symbol { Image(systemName: symbol).foregroundStyle(color) }
            Text(s).font(.system(size: 13, weight: .semibold))
        }.padding(.bottom, 8)
    }
    func line(_ a: String, _ b: String, strong: Bool = false) -> some View {
        HStack { Text(a).foregroundStyle(K.gray2); Spacer(); Text(b).foregroundStyle(strong ? .white : K.gray2) }
            .font(.system(size: 11).monospacedDigit()).padding(.top, 6)
    }
    /// One macOS permission: what it is for, then a green tick or the click that asks for it.
    func accessRow(_ icon: String, _ name: String, _ sub: String, ok: Bool, _ ask: String = "Autoriser", _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(K.gray2).frame(width: 16)
            Text(name).font(.system(size: 12))
            Text(sub).font(.system(size: 11)).foregroundStyle(K.gray2).lineLimit(1)
            Spacer(minLength: 6)
            if ok { Image(systemName: "checkmark.circle.fill").foregroundStyle(K.green) } else { button(ask, action) }
        }.frame(height: 28)
    }
    func button(_ s: String, filled: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).frame(height: 24)
                .background(filled ? Color.white : K.chip, in: Capsule()).foregroundStyle(filled ? .black : .white)
        }.buttonStyle(.island)
    }

    @ViewBuilder func blockView(_ b: Block) -> some View {
        switch b {
        case .claude:
            title("Claude · usage", "asterisk", K.orange)
            if let accounts = m.accounts {
                ForEach(accounts) { a in account(a) }
                HStack(spacing: 6) {
                    button("+ Compte") { ClaudeSwap.openLoginInTerminal() }
                    button("Actualiser") { Task { await m.refreshAccounts() } }
                    Spacer()
                    if let at = m.accountsAt { Text(Model.ago(at, now: m.now)).font(.system(size: 10)).foregroundStyle(K.gray2) }
                }.padding(.top, 10)
            } else {
                Text(ClaudeSwap.path == nil ? "claude-swap ma kaynch: uv tool install claude-swap" : "Kan9ra l-limits…")
                    .foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
            }
        case .player:
            if let p = m.playing { player(p) }
        case .sessions:
            title(m.sessions.isEmpty ? "7ta session ma khdama" : "Sessions Claude · \(m.sessions.count)")
            ForEach(m.sessions) { s in
                Button { m.open(s) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(color(s)).frame(width: 7, height: 7)
                        Text(s.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                        Text(s.title.isEmpty ? s.folder : s.title).foregroundStyle(K.gray2).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 6)
                        Text(word(s)).foregroundStyle(asks(s) ? K.amber : K.gray2).font(.system(size: 11).monospacedDigit()).fixedSize()
                    }.frame(height: 30).contentShape(Rectangle())
                }.buttonStyle(.island)
            }
            if !m.sessions.isEmpty { Text("Click 3la session bach t7el l-éditeur.").font(.system(size: 11)).foregroundStyle(K.gray2).padding(.top, 4) }
            if m.sessions.contains(where: { $0.state == .working }), !Adhkar.short.isEmpty {
                // while Claude works: a short dhikr from the file, changing every hour, and a counter
                let d = Adhkar.short[Calendar.current.component(.hour, from: m.now) % Adhkar.short.count]
                HStack(spacing: 10) {
                    Button { m.tasbih += 1 } label: {
                        Text("\(m.tasbih)").font(.system(size: 12, weight: .bold).monospacedDigit())
                            .frame(minWidth: 44).frame(height: 26).background(K.chip, in: Capsule())
                    }.buttonStyle(.island).help("Tasbih dyal l-youm: clicki kol merra")
                    Text(d.content).font(.system(size: 15)).lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.top, 10)
            }
        case .salat:
            let (p, t) = m.nextPrayer
            title("\(p.label) f \(Model.left(m.now, t)) · \(Model.clock(t))", "moon.fill", K.green)
            ForEach(m.today.filter { $0.0 != p }, id: \.0) { pr, d in line(pr.label, Model.clock(d), strong: true) }
            line("Blasa", Salat.here.name)
        case .quran:
            let pct = Double(m.pagesRead) / Double(Model.khatmaPages)
            title("Khatma · \(m.pagesRead) / \(Model.khatmaPages) pages", "book", K.yellow)
            ProgressView(value: pct).tint(K.yellow)
            HStack(spacing: 6) {
                button("+1 page", filled: true) { m.pagesRead = min(Model.khatmaPages, m.pagesRead + 1) }
                button("+1 7izb") { m.pagesRead = min(Model.khatmaPages, m.pagesRead + 10) }
                button("−1") { m.pagesRead = max(0, m.pagesRead - 1) }
            }.padding(.top, 10)
            let ayat = Quran.page(m.nextPage)
            if let first = ayat.first {
                Text("Page \(m.nextPage) · \(first.suraName)").font(.system(size: 11)).foregroundStyle(K.gray2).padding(.top, 10)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Quran.segments(ayat)) { seg in
                            if let sura = seg.sura {
                                Text(sura).font(.custom(Quran.fontName, size: 18)).foregroundStyle(K.yellow)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                if let b = seg.basmala { Text(b).font(.custom(Quran.fontName, size: 20)).frame(maxWidth: .infinity, alignment: .center) }
                            }
                            Text(seg.text).font(.custom(Quran.fontName, size: 21)).lineSpacing(6)
                                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .environment(\.layoutDirection, .rightToLeft)   // leading = the right edge
                }
                .frame(height: 230).padding(.top, 6)
            }
        case .rappels:
            title("Rappels dyal l-youm", "bell.fill", K.blue)
            ForEach(m.rappelRows, id: \.0.id) { r, st in
                HStack(spacing: 8) {
                    Image(systemName: st == "Drtha" ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(st == "Drtha" ? K.green : st == "Daba" ? K.blue : K.gray2)
                    Text(r.title).font(.system(size: 12, weight: st == "Daba" ? .semibold : .regular))
                    Spacer(minLength: 6)
                    if st != "Drtha", r.kind == .adhkarSabah || r.kind == .adhkarMasa { button("9ra") { m.openAdhkar(sabah: r.kind == .adhkarSabah) } }
                    if st == "Daba" { button("Drtha ✓") { m.markRappel(r.id) } }
                    else { Text(st == "Mazal" ? Model.clock(r.start) : st).font(.system(size: 11).monospacedDigit()).foregroundStyle(K.gray2) }
                }.frame(height: 28)
            }
            // meetings from the Calendar
            if m.agenda.allowed {
                ForEach(m.agenda.meetings.prefix(4)) { mt in
                    HStack(spacing: 8) {
                        Image(systemName: "person.2.fill").foregroundStyle(mt.start <= m.now ? K.amber : K.gray2).font(.system(size: 10))
                        Text(mt.title).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(Calendar.current.isDateInToday(mt.start) ? Model.clock(mt.start) : "ghedda " + Model.clock(mt.start))
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(K.gray2).fixedSize()
                    }.frame(height: 26)
                }
                if m.agenda.meetings.isEmpty { line("Réunions", "walou l-youm w ghedda") }
            } else {
                HStack {
                    Text("Réunions").foregroundStyle(K.gray2)
                    Spacer()
                    button(m.agenda.status == .notDetermined ? "Connecter le calendrier" : "Réglages") {
                        if m.agenda.status == .notDetermined { m.agenda.ask() }
                        else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }
                    }
                }.padding(.top, 6)
            }
            let (qd, qn) = m.quranHours
            line("Quran", "\(qd) / \(qn) sa3at", strong: true)
            Text("Kol sa3a page, w kelma zwina kol jouj sa3at.").font(.system(size: 11)).foregroundStyle(K.gray2).padding(.top, 8)
        case .defis:
            title("Défis dyal l-youm · \(m.answeredToday)/\(m.defis.count)", "flag.fill", K.purple)
            ForEach(m.defis) { d in defiRow(d) }
            let s = Defis.streak("kdeb", in: m.answers, now: m.now)
            if s > 0 { line("Ma kdebtch", "\(s) jour\(s > 1 ? "s" : "") mtab3in", strong: true) }
            Text("Ghir lik: ma kaydkhlouch f rapport.").font(.system(size: 11)).foregroundStyle(K.gray2).padding(.top, 8)
        case .taches:
            let open = m.taches.filter { $0.statut != .fait }
            title("Tâches · \(open.filter { $0.statut == .enCours }.count) en cours", "checklist", K.cyan)
            if let text = m.rapport {
                ScrollView { Text(text).font(.system(size: 11)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 220)
                HStack(spacing: 6) {
                    button("Copier", filled: true) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); Store.log("rapport copied") }
                    button("Rje3") { m.rapport = nil }
                    button(Prefs.projectRoots.isEmpty ? "Choisir les repos" : "Repos") { Prefs.pickProjectRoots(); m.makeRapport() }
                }.padding(.top, 10)
            } else {
                if open.isEmpty {
                    Text("Ma kayn 7ta tâche. Zid fichier .md f « Dossier » (wla goul l-Claude yzidha).")
                        .foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(m.nextByProject, id: \.0) { p, t, blocked in
                    HStack(spacing: 8) {
                        Text(p).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                        Text(t?.titre ?? "—").foregroundStyle(K.gray2).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 6)
                        if blocked > 0 { Text("\(blocked) bloqué").font(.system(size: 11)).foregroundStyle(K.red).fixedSize() }
                        if let t {
                            Button { m.move(t, to: t.statut == .enCours ? .fait : .enCours) } label: {
                                Image(systemName: t.statut == .enCours ? "checkmark.circle" : "play.circle").foregroundStyle(.white)
                            }.buttonStyle(.island).help(t.statut == .enCours ? "Fait" : "En cours")
                        }
                    }.frame(height: 28)
                }
                line("Fait l-youm", "\(m.doneToday)", strong: true)
                HStack(spacing: 6) {
                    button("Board", filled: true) { m.openBoard?() }
                    button("Rapport du jour") { m.makeRapport() }
                    button("Dossier") { NSWorkspace.shared.open(Taches.dir) }
                }.padding(.top, 10)
            }
        case .hder:
            let h = m.hder
            switch h.phase {
            case .recording:
                HStack(spacing: 7) {
                    Image(systemName: "record.circle.fill").foregroundStyle(K.red)
                    Text(h.mode == .dictee ? "Dictée" : "Notes").font(.system(size: 13, weight: .semibold))
                    if h.systemOn { Text("+ PC").font(.system(size: 10, weight: .semibold)).foregroundStyle(K.amber) }
                    if still { Text("00:00") } else {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(Hder.clock(ctx.date.timeIntervalSince(h.started ?? ctx.date))).font(.system(size: 13).monospacedDigit()).foregroundStyle(K.gray2)
                        }
                    }
                    Spacer()
                }.padding(.bottom, 8)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(K.track)
                        Capsule().fill(K.red).frame(width: g.size.width * CGFloat(h.level))
                    }
                }.frame(height: 4)
                if h.lines.isEmpty {
                    Text("Hder… l-ktba katban hna mn b3d kol jomla.").foregroundStyle(K.gray2).padding(.top, 10)
                } else {
                    VStack(alignment: .leading, spacing: 6) { ForEach(h.lines.suffix(5)) { TranscriptLine(line: $0, size: 12) } }.padding(.top, 10)
                }
                HStack(spacing: 6) {
                    button(h.mode == .dictee ? "Wa9ef w lsse9" : "Wa9ef", filled: true) { h.stop() }
                    Spacer()
                    Text(h.mode == .dictee ? "⌃⌥D 7ta hiya katw9ef" : (h.systemOn ? "Micro + sout dyal l-PC" : "Ghir l-micro")).font(.system(size: 10)).foregroundStyle(K.gray2)
                }.padding(.top, 10)
            case .asking:
                title("Hder", "mic.fill"); Text("Kantsnna permission dyal l-micro (clicki « Autoriser »).").foregroundStyle(K.gray2)
            case .writing:
                title("Kankteb l-akhir…", "ellipsis", K.amber); Text("\(h.lines.count) morceaux tktbo.").foregroundStyle(K.gray2)
            case .summarizing:
                title("Claude kaylekhkhes…", "ellipsis", K.amber)
                Text("Résumé, actions w questions: kayt7ell f fenêtre mli ywjed.").foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
            case .failed(let why):
                title("Hder", "exclamationmark.triangle.fill", K.amber)
                Text(why).foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if let d = h.dir, !Hder.lines(in: d).isEmpty { button("3awed l-résumé", filled: true) { h.summarizeAgain(d) } }
                    button("Bda jdid") { h.start() }
                    button("Notes") { m.openNotes?(h.dir) }
                }.padding(.top, 10)
            default:
                title("Hder", "mic.fill")
                Text("« Notes »: kankteb m3ak, w f l-akhir Claude y3tik résumé, actions w questions.\n« Dictée »: thder, w l-ktba katlsse9 fin kayn l-curseur (⌃⌥D).")
                    .foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    button("Notes", filled: true) { h.start(.notes) }
                    button("Dictée") { h.start(.dictee) }
                    Spacer()
                    if !Hder.folders().isEmpty || h.note != nil { button("Tsjilat") { m.openNotes?(nil) } }
                }.padding(.top, 10)
                // everything Hder needs from macOS, in one place: green when it is there, one click when not
                Text("RÉGLAGES").font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(K.gray2).padding(.top, 14).padding(.bottom, 2)
                let mic = Access.mic
                accessRow("mic.fill", "Micro", "Notes w Dictée", ok: mic == .authorized, mic == .notDetermined ? "Autoriser" : "Réglages") { Access.askMic() }
                accessRow("keyboard", "Dictée ⌃⌥D", "Accessibilité", ok: Access.keys) { Access.askKeys() }
                HStack(spacing: 8) {
                    Button { h.withSystem.toggle() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: h.withSystem ? "checkmark.square.fill" : "square").font(.system(size: 12))
                                .foregroundStyle(h.withSystem ? K.amber : K.gray2).frame(width: 16)
                            Text("Sout dyal l-PC").font(.system(size: 12))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.island).help("F Notes, tsjel 7ta l-akhor f l-appel")
                    Text("Enregistrement d'écran").font(.system(size: 11)).foregroundStyle(K.gray2).lineLimit(1)
                    Spacer(minLength: 6)
                    if Access.screen { Image(systemName: "checkmark.circle.fill").foregroundStyle(K.green) }
                    else { button("Autoriser") { Access.askScreen() } }
                }.frame(height: 28)
                let cal = m.agenda.status
                accessRow("calendar", "Calendrier", "réunions → Notes", ok: m.agenda.allowed, cal == .notDetermined ? "Connecter" : "Réglages") {
                    if cal == .notDetermined { m.agenda.ask() } else { Access.settings("Privacy_Calendars") }
                }
                HStack(spacing: 8) {
                    Image(systemName: "character.bubble.fill").font(.system(size: 11)).foregroundStyle(K.gray2).frame(width: 16)
                    Text("Darija").font(.system(size: 12))
                    Text(!Darija.installed ? "mach msetba" : !Darija.wanted ? "ghir whisper" : Darija.shared.ready ? "chargé" : "kaytla3 m3a t-tsjil")
                        .font(.system(size: 11)).foregroundStyle(K.gray2).lineLimit(1)
                    Spacer(minLength: 6)
                    if Darija.installed {
                        button(Darija.wanted ? "On" : "Off", filled: Darija.wanted) {
                            Darija.wanted.toggle()
                            if !Darija.wanted { Darija.shared.stop() }
                            Store.log("darija \(Darija.wanted ? "on" : "off")")
                            m.objectWillChange.send()
                        }
                    }
                }.frame(height: 28)
            }
        }
    }

    @ViewBuilder func alertView(_ a: Alert) -> some View {
        switch a.kind {
        case .label:
            // like « SILENT » in the reference: a word in the black, nothing else
            Text(a.text).font(.system(size: 14, weight: .bold)).tracking(0.6)
                .padding(.leading, 18).padding(.trailing, 10).frame(height: 44)
        case .adhan:
            VStack(alignment: .leading, spacing: 0) {
                title("\(a.text) · \(a.detail)", "speaker.wave.2.fill", K.green)
                Text("Les sessions kaykmlou bou7dhom.").foregroundStyle(K.gray2)
                HStack { button("Sekket", filled: true) { m.dismissAlert() } }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 250, alignment: .leading)
        case .ayah:
            VStack(alignment: .leading, spacing: 0) {
                title(a.text, "book", K.yellow)
                Text(a.detail).font(.custom(Quran.fontName, size: 22)).lineSpacing(6)
                    .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    button("+1 page", filled: true) { m.pagesRead = min(Model.khatmaPages, m.pagesRead + 1); m.done(a) }
                    button("Mn b3d") { m.later(a) }
                }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 320, alignment: .leading)
        case .waiting:
            VStack(alignment: .leading, spacing: 0) {
                title(a.text, "circle.fill", K.amber)
                Text(a.detail).foregroundStyle(K.gray2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    button("7el session", filled: true) { if let s = m.sessions.first(where: { $0.pid == a.pid }) { m.open(s) }; m.dismissAlert() }
                    button("Mn b3d") { m.dismissAlert() }
                }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 300, alignment: .leading)
        case .rappel:
            let sport = a.rappel == "sport"
            VStack(alignment: .leading, spacing: 0) {
                title(a.text, sport ? "figure.run" : "sun.max.fill", sport ? K.green : K.blue)
                Text(a.detail).foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if sport { button("Ghandir daba", filled: true) { m.done(a) } }
                    else {
                        button("9ra daba", filled: true) { m.openAdhkar(sabah: a.rappel == "adhkar-sabah") }
                        button("Drthom ✓") { m.done(a) }
                    }
                    button("Mn b3d") { m.later(a) }
                }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 280, alignment: .leading)
        case .defis:
            VStack(alignment: .leading, spacing: 0) {
                title("\(a.text) · \(m.answeredToday)/\(m.defis.count)", "flag.fill", K.purple)
                ForEach(m.defis) { d in defiRow(d) }
                HStack(spacing: 6) { button("Mn b3d") { m.later(a) } }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 360, alignment: .leading)
        case .adhkar:
            if let r = m.reader, let d = r.current {
                VStack(alignment: .leading, spacing: 0) {
                    title("\(a.text) · \(r.index + 1)/\(r.list.count)", r.sabah ? "sun.max.fill" : "moon.stars.fill", K.blue)
                    let text = Text(d.content).font(.system(size: 17)).lineSpacing(6)
                        .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                    if d.content.count > 280 { ScrollView { text.fixedSize(horizontal: false, vertical: true) }.frame(height: 250) }
                    else { text.fixedSize(horizontal: false, vertical: true) }
                    Text(d.countDescription).font(.system(size: 12)).foregroundStyle(K.gray2)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 6)
                    HStack(spacing: 6) {
                        Button { m.countDhikr() } label: {
                            Text("\(r.counted) / \(d.count)").font(.system(size: 13, weight: .bold).monospacedDigit())
                                .frame(width: 84, height: 30).background(r.counted >= d.count ? K.green : .white, in: Capsule()).foregroundStyle(.black)
                        }.buttonStyle(.island).help("Kol merra tgoulha, clicki")
                        button("Li ba3d") { m.nextDhikr() }
                        Spacer()
                        button("Sedd") { m.dismissAlert() }
                    }.padding(.top, 10)
                }
                .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 380, alignment: .leading)
            }
        case .permission:
            VStack(alignment: .leading, spacing: 0) {
                title(a.text, "hand.raised.fill", K.amber)
                Text(a.detail).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(white: 0.85))
                    .lineLimit(5).fixedSize(horizontal: false, vertical: true)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(K.chip, in: RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 6) {
                    button("Allow", filled: true) { m.answer(a, allow: true) }
                    button("Deny") { m.answer(a, allow: false) }
                    Spacer()
                    button("7el session") { if let s = m.sessions.first(where: { $0.pid == a.pid }) { m.open(s) } }
                }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 360, alignment: .leading)
        case .meeting:
            VStack(alignment: .leading, spacing: 0) {
                title(a.text, "person.2.fill", K.amber)
                Text(a.detail).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    button("Bda Notes", filled: true) { m.dismissAlert(); m.hder.start(.notes) }
                    if let s = a.rappel, let u = URL(string: s) { button("7el l-lien") { NSWorkspace.shared.open(u) } }
                    button("Ok") { m.dismissAlert() }
                }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 300, alignment: .leading)
        case .notice:
            VStack(alignment: .leading, spacing: 0) {
                title(a.text, a.ask == "ax" ? "doc.on.clipboard" : "info.circle.fill", K.blue)
                Text(a.detail).foregroundStyle(K.gray2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if a.ask == "ax" { button("Autoriser", filled: true) { Paste.askTrust(); m.dismissAlert() } }
                    if a.ask == "screen" { button("Réglages", filled: true) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!); m.dismissAlert() } }
                    button("Ok") { m.dismissAlert() }
                }.padding(.top, 10)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 14).frame(width: 300, alignment: .leading)
        case .tahfiz:
            Text(a.text).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 14).frame(width: 260, alignment: .leading)
        }
    }

    /// One challenge: its text, the last 7 days as dots, and « Ah » / « La » (the chosen one filled).
    func defiRow(_ d: Defi) -> some View {
        let today = m.answers[Store.day(m.now)]?[d.id]
        return HStack(spacing: 8) {
            Text(d.text).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 6)
            HStack(spacing: 3) {
                ForEach(Array(Defis.week(d.id, in: m.answers, now: m.now).enumerated()), id: \.offset) { _, v in
                    Circle().fill(v == true ? K.green : v == false ? K.red : K.track).frame(width: 6, height: 6)
                }
            }
            choice("Ah", on: today == true, K.green) { m.answer(d, true) }
            choice("La", on: today == false, K.red) { m.answer(d, false) }
        }.frame(height: 28)
    }
    func choice(_ s: String, on: Bool, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.system(size: 11, weight: .semibold)).frame(width: 30, height: 22)
                .background(on ? color : K.chip, in: Capsule()).foregroundStyle(on ? .black : .white)
        }.buttonStyle(.island)
    }

    func account(_ a: ClaudeAccount) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(a.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if a.active { Text("En cours").font(.system(size: 10, weight: .semibold)).foregroundStyle(K.green) }
                Spacer()
                if a.needsLogin { button("Reconnecter") { ClaudeSwap.openLoginInTerminal(a.number) } }
                else if !a.active { button("Switch") { m.switchAccount(a) } }
            }
            if let w = a.fiveHour { bar("5 h", w) }
            if let w = a.sevenDay { bar("Semaine", w) }
            if a.fiveHour == nil, a.sevenDay == nil {
                Text(a.error ?? "Ma kayn 7ta limit daba").font(.system(size: 11)).foregroundStyle(K.gray2)
            }
        }.padding(.vertical, 5)
    }
    func bar(_ label: String, _ w: LimitWindow) -> some View {
        let color = w.pct >= 90 ? K.red : w.pct >= 75 ? K.amber : K.orange
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).foregroundStyle(K.gray2)
                Spacer()
                Text("\(Int(w.pct.rounded()))%").foregroundStyle(.white)
                if let r = w.resetsAt { Text("· ↺ \(Model.span(m.now, r))").foregroundStyle(K.gray2).help("Katrje3 l 0 : \(Model.clock(r))") }
            }.font(.system(size: 11).monospacedDigit())
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(K.track)
                    Capsule().fill(color).frame(width: g.size.width * min(1, w.pct / 100))
                }
            }.frame(height: 5)
        }
    }

    @ViewBuilder func player(_ p: NowPlaying) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Artwork(data: p.artwork, size: 62)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                if !p.artist.isEmpty { Text(p.artist).foregroundStyle(K.gray2).lineLimit(1) }
                if let app = p.appName { Text(app).font(.system(size: 10)).foregroundStyle(K.gray2).lineLimit(1) }
            }
        }
        TimelineView(.periodic(from: .now, by: still ? 3600 : 1)) { ctx in
            VStack(spacing: 3) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(K.track)
                        Capsule().fill(.white).frame(width: g.size.width * (p.progress(at: ctx.date) ?? 0))
                    }
                }.frame(height: 4)
                HStack {
                    Text(Self.mmss(p.position(at: ctx.date)))
                    Spacer()
                    Text(Self.mmss(p.duration))
                }.font(.system(size: 10).monospacedDigit()).foregroundStyle(K.gray2)
            }
        }.padding(.top, 12)
        HStack(spacing: 26) {
            Spacer()
            control("backward.fill") { m.player.send(.previousTrack) }
            control(p.isPlaying ? "pause.fill" : "play.fill", big: true) { m.player.send(.togglePlayPause) }
            control("forward.fill") { m.player.send(.nextTrack) }
            Spacer()
        }.padding(.top, 8)
    }
    func control(_ symbol: String, big: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: big ? 22 : 15, weight: .bold))
                .frame(width: 36, height: 32).contentShape(Rectangle())
        }.buttonStyle(.island)
    }
    static func mmss(_ s: Double?) -> String {
        guard let s, s.isFinite else { return "--:--" }
        let t = Int(s); return String(format: "%d:%02d", t / 60, t % 60)
    }

    func asks(_ s: ClaudeSession) -> Bool { switch s.state { case .waiting, .asks: true; default: false } }
    func color(_ s: ClaudeSession) -> Color { switch s.state { case .working: K.green; case .done: Color(white: 0.45); case .waiting, .asks: K.amber } }
    func word(_ s: ClaudeSession) -> String {
        switch s.state {
        case .working: "kaykhdem · \(Model.ago(s.since, now: m.now))"
        case .done: "sala · \(Model.ago(s.since, now: m.now))"
        case .asks: "kaysowlek"
        case .waiting: "kaytsnna l-OK"
        }
    }
}

/// A cover, or a quiet grey tile with a note when there is none.
struct Artwork: View {
    let data: Data?
    let size: CGFloat
    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack { K.chip; Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(K.gray2) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

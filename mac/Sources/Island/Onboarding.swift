import SwiftUI

/// The first run, inside the notch: language, name and city, faith, goals, tools, look, then a little party.
/// Everything stays on the Mac (UserDefaults). The faith choice decides the spiritual tab, the prayer times
/// and the reminders; « je préfère ne pas dire » and « aucune » get a calm, non-religious corner.
@MainActor
final class Onboarding: ObservableObject {
    static let shared = Onboarding()
    enum Step: Int, CaseIterable { case welcome, you, place, faith, goals, tools, style, done }
    @Published var step: Step = .welcome
    @Published var forward = true
    @Published var goals: Set<String> = []
    static let allTabs = ["messages", "clip", "files", "tools", "cam", "agents", "quran"]
    @Published var tabsOn: Set<String> = Set(Onboarding.allTabs).subtracting(Prefs.shared.tabsOff)
    @Published var cityPicked: String?

    struct City { let name: String; let lat: Double; let lng: Double }
    static let cities: [City] = [
        City(name: "Rabat", lat: 34.0209, lng: -6.8416), City(name: "Casablanca", lat: 33.5731, lng: -7.5898),
        City(name: "Marrakech", lat: 31.6295, lng: -7.9811), City(name: "Fès", lat: 34.0181, lng: -5.0078),
        City(name: "Tanger", lat: 35.7595, lng: -5.8340), City(name: "Agadir", lat: 30.4278, lng: -9.5981),
        City(name: "Oujda", lat: 34.6814, lng: -1.9086), City(name: "Paris", lat: 48.8566, lng: 2.3522),
        City(name: "Bruxelles", lat: 50.8503, lng: 4.3517), City(name: "Madrid", lat: 40.4168, lng: -3.7038),
        City(name: "London", lat: 51.5074, lng: -0.1278), City(name: "Montréal", lat: 45.5017, lng: -73.5673),
        City(name: "New York", lat: 40.7128, lng: -74.0060), City(name: "Dubaï", lat: 25.2048, lng: 55.2708),
        City(name: "Riyad", lat: 24.7136, lng: 46.6753), City(name: "Istanbul", lat: 41.0082, lng: 28.9784),
    ]

    struct Goal { let id: String; let art: String; let word: String }
    static func goalsFor(_ f: Prefs.Faith) -> [Goal] {
        var g: [Goal] = []
        switch f {
        case .islam: g.append(Goal(id: "pray", art: "d-quran", word: "gPrayIslam"))
        case .christian: g.append(Goal(id: "pray", art: "d-bible", word: "gPrayChristian"))
        case .jewish: g.append(Goal(id: "pray", art: "d-torah", word: "gPrayJewish"))
        case .spiritual: g.append(Goal(id: "pray", art: "d-leaf", word: "gMeditate"))
        default: break
        }
        g += [Goal(id: "sport", art: "d-sport", word: "gSport"), Goal(id: "water", art: "d-water", word: "gWater"),
              Goal(id: "focus", art: "d-focus", word: "gFocus"), Goal(id: "phone", art: "d-phone", word: "gPhone"),
              Goal(id: "family", art: "d-family", word: "gFamily"), Goal(id: "learn", art: "d-learn", word: "gLearn"),
              Goal(id: "sleep", art: "d-sleep", word: "gSleep")]
        return g
    }

    func go(_ s: Step) { forward = s.rawValue > step.rawValue; withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { step = s } }
    func next() { if let n = Step(rawValue: step.rawValue + 1) { go(n) } }
    func back() { if let n = Step(rawValue: step.rawValue - 1) { go(n) } }

    func pickCity(_ c: City) {
        cityPicked = c.name
        Prefs.shared.city = c.name
        UserDefaults.standard.set(c.lat, forKey: "n.lat"); UserDefaults.standard.set(c.lng, forKey: "n.lng")
        SystemInfo.shared.weather()
    }

    /// Writes his choices: goals become the day's défis, unchosen tabs go away.
    func finish() {
        let p = Prefs.shared
        p.goals = Array(goals)
        p.tabsOff = Self.allTabs.filter { !tabsOn.contains($0) }
        let defis = Self.goalsFor(p.faith).filter { goals.contains($0.id) }.map { Defi(id: $0.id, text: L.t($0.word + "D")) }
        if !defis.isEmpty { Store.writeJSON("defis.json", defis) }
        p.onboarded = true
        Store.log("onboarding done faith=\(p.faith.rawValue) goals=\(goals.count) tabs=\(tabsOn.count)")
    }
    func restart() { step = .welcome; tabsOn = Set(Self.allTabs).subtracting(Prefs.shared.tabsOff); Prefs.shared.onboarded = false }
}

struct OnboardingView: View {
    @ObservedObject var o = Onboarding.shared
    @ObservedObject var p = Prefs.shared
    @StateObject private var hello = Shown()
    @StateObject private var writing = Shown()
    static let width: CGFloat = 820, height: CGFloat = 640

    var body: some View {
        ZStack(alignment: .top) {
            stage
            VStack(spacing: 0) {
                demo.frame(height: 236).frame(maxWidth: .infinity)
                    .id("demo-\(o.step.rawValue)")
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                progress.padding(.bottom, 14)
                ZStack {
                    page.id(o.step)
                        .padding(.horizontal, 18)
                        .transition(.asymmetric(
                            insertion: .move(edge: o.forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: o.forward ? .leading : .trailing).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
                footer.padding(.horizontal, 22).padding(.bottom, 20)
            }
            Art.lockup(17).padding(.leading, 22).padding(.top, 16).frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
            if !hello.on { helloCover }
        }
        .frame(width: Self.width, height: Self.height)
        .environment(\.layoutDirection, p.rtl ? .rightToLeft : .leftToRight)
        .onAppear {
            if Render.still || o.step != .welcome { hello.on = true; return }
            withAnimation(.easeInOut(duration: 1.3)) { writing.on = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { withAnimation(.easeInOut(duration: 0.9)) { hello.on = true } }
        }
    }

    /// The painted island, in Island's colour, darkened; black under the text.
    var stage: some View {
        ZStack(alignment: .top) {
            Color.black
            // Wasla's halftone sky over Rabat (brand kit · Fonds tramés)
            Art.backdrop("stage-wasla.jpg")
                .frame(width: Self.width, height: Self.width / 1.5)
                .offset(y: -150)
                .frame(width: Self.width, height: 330, alignment: .top)
                .clipped()
                .scaleEffect(hello.on ? 1 : 1.08)
                .blur(radius: hello.on ? 0 : 18)
            LinearGradient(stops: [.init(color: .clear, location: 0.28), .init(color: .black, location: 0.5)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
    var stageTint: Color {
        let c = NSColor(p.tint).usingColorSpace(.deviceRGB) ?? .systemBlue
        return Color(red: min(1, c.redComponent * 0.6 + 0.4), green: min(1, c.greenComponent * 0.6 + 0.4), blue: min(1, c.blueComponent * 0.6 + 0.4))
    }

    /// « Salam » written by hand on the blur, then the scene opens.
    var helloCover: some View {
        let word: String = switch p.lang { case .dar: "Salam"; case .fr: "Bonjour"; case .en: "Hello"; case .ar: "أهلاً" }
        return ZStack {
            Color.black.opacity(0.55)
            Text(word)
                .font(.custom(p.lang == .ar ? "Geeza Pro" : "Snell Roundhand", size: 120).weight(.bold))
                .foregroundStyle(.white)
                .shadow(color: p.tint, radius: 24)
                .mask(alignment: .leading) { Rectangle().frame(width: writing.on ? 700 : 0) }
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    var progress: some View {
        HStack(spacing: 6) {
            ForEach(Onboarding.Step.allCases, id: \.self) { s in
                Capsule().fill(s == o.step ? Color.white : Color.white.opacity(s.rawValue < o.step.rawValue ? 0.7 : 0.3))
                    .frame(width: s == o.step ? 28 : 7, height: 7)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: o.step)
    }

    @ViewBuilder var page: some View {
        switch o.step {
        case .welcome: welcome
        case .you: you
        case .place: CityStep()
        case .faith: faith
        case .goals: goals
        case .tools: tools
        case .style: style
        case .done: done
        }
    }

    // MARK: the demo above each step, in a drawn notch
    @ViewBuilder var demo: some View {
        switch o.step {
        case .welcome: Color.clear
        case .you: Art.icon("d-wave", 120).padding(.top, 60)
        case .place: CityMap().padding(.top, 34)
        case .faith, .goals: notch { HStack(spacing: 16) { ForEach([faithArt, "d-sport", "d-water", "d-focus"], id: \.self) { Art.icon($0, 52) } } }
        case .tools:
            notch {
                VStack(spacing: 12) {
                    HStack(spacing: 18) { ForEach([("d-image", "Photo.jpg"), ("d-pdf", "Devis.pdf"), ("d-notes", "Notes.txt")], id: \.1) { f in VStack(spacing: 4) { Art.icon(f.0, 46); Text(f.1).font(Fonts.t(11.5, .semibold)) } } }
                    HStack(spacing: 8) { ForEach([("d-msg", "WhatsApp"), ("d-rename", "Renommer"), ("d-cutout", "Détourer"), ("d-ai", "IA")], id: \.1) { t in
                        VStack(spacing: 3) { Art.icon(t.0, 28); Text(t.1).font(Fonts.t(10.5, .semibold)) }.frame(width: 72, height: 62)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1))) } }
                }
            }
        case .style: notch { HStack(spacing: 14) { Circle().fill(p.tint).frame(width: 44, height: 44).shadow(color: p.tint, radius: 12); Art.lockup(30) } }
        case .done: Art.icon("d-party", 130).padding(.top, 50)
        }
    }
    func notch<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().foregroundStyle(.white)
            .padding(.horizontal, 22).padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(0.14)))
            .shadow(color: .black.opacity(0.7), radius: 24, y: 10)
            .padding(.top, 40)
            .appearIn(0.1)
    }

    func title(_ t: String, _ sub: String) -> some View {
        VStack(spacing: 8) {
            Text(t).font(Fonts.t(31, .bold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2)
            Text(sub).font(Fonts.t(16, .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).frame(maxWidth: 640)
        }
    }

    var welcome: some View {
        VStack(spacing: 18) {
            title(L.t("obHello"), L.t("obHelloSub"))
            HStack(spacing: 12) {
                ForEach(Array([(Prefs.Lang.dar, "Darija", "d-lang-dar"), (.fr, "Français", "d-lang-fr"), (.en, "English", "d-lang-en"), (.ar, "العربية", "d-lang-ar")].enumerated()), id: \.offset) { i, l in
                    Tile(selected: p.lang == l.0, index: i) { withAnimation(p.spring) { p.lang = l.0 } } content: {
                        VStack(spacing: 6) { Art.icon(l.2, 50); Text(l.1).font(Fonts.t(15, .semibold)) }.frame(maxWidth: .infinity)
                    }.frame(width: 130)
                }
            }
        }
    }

    var you: some View {
        VStack(spacing: 18) {
            title(L.t("obYou"), L.t("obYouSub"))
            TextField(L.t("obName"), text: $p.name)
                .textFieldStyle(.plain).font(Fonts.t(22, .semibold)).multilineTextAlignment(.center).foregroundStyle(.white)
                .padding(.horizontal, 18).frame(width: 380, height: 54)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(white: 0.1)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(p.tint, lineWidth: 2))
        }
    }

    var faith: some View {
        VStack(spacing: 14) {
            title(L.t("obFaith"), L.t("obFaithSub"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(Array([(Prefs.Faith.islam, "d-quran", "fIslam"), (.christian, "d-bible", "fChristian"), (.jewish, "d-torah", "fJewish"),
                               (.spiritual, "d-leaf", "fSpiritual"), (.none, "d-learn", "fNone"), (.unsaid, "d-private", "fUnsaid")].enumerated()), id: \.offset) { i, f in
                    Tile(selected: p.faith == f.0, compact: true, index: i) { p.faith = f.0; o.goals.removeAll() } content: {
                        HStack(spacing: 10) { Art.icon(f.1, 32); Text(L.t(f.2)).font(Fonts.t(14.5, .semibold)).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 0) }
                    }
                }
            }
            Label(L.t("obPrivate"), systemImage: "lock.fill").font(Fonts.t(12.5, .medium)).foregroundStyle(.white.opacity(0.85))
        }
    }

    var goals: some View {
        VStack(spacing: 14) {
            title(L.t("obGoals"), L.t("obGoalsSub"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(Array(Onboarding.goalsFor(p.faith).enumerated()), id: \.offset) { i, g in
                    Tile(selected: o.goals.contains(g.id), compact: true, index: i) { if o.goals.contains(g.id) { o.goals.remove(g.id) } else { o.goals.insert(g.id) } } content: {
                        HStack(spacing: 8) { Art.icon(g.art, 30); Text(L.t(g.word)).font(Fonts.t(13, .semibold)).lineLimit(2).minimumScaleFactor(0.8); Spacer(minLength: 0) }
                    }
                }
            }
        }
    }

    var tools: some View {
        VStack(spacing: 14) {
            title(L.t("obTools"), L.t("obToolsSub"))
            HStack(spacing: 8) {
                ForEach(Array([("messages", "d-msg", "messages"), ("clip", "d-clip", "clip"), ("files", "d-files", "files"), ("tools", "d-tools", "tools"),
                               ("cam", "d-cam", "cam"), ("agents", "d-agents", "agents"), ("quran", faithArt, p.muslim ? "quran" : "faith")].enumerated()), id: \.offset) { i, t in
                    Tile(selected: o.tabsOn.contains(t.0), index: i) { if o.tabsOn.contains(t.0) { o.tabsOn.remove(t.0) } else { o.tabsOn.insert(t.0) } } content: {
                        VStack(spacing: 6) { Art.icon(t.1, 36); Text(L.t(t.2)).font(Fonts.t(12, .semibold)).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
    var faithArt: String {
        switch p.faith { case .islam: "d-quran"; case .christian: "d-bible"; case .jewish: "d-torah"; default: "d-leaf" }
    }

    var style: some View {
        VStack(spacing: 18) {
            title(L.t("obStyle"), L.t("obStyleSub"))
            HStack(spacing: 14) {
                ForEach(Prefs.accents.indices, id: \.self) { i in
                    Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { p.accent = i } } label: {
                        Circle().fill(Prefs.accents[i].1).frame(width: 38, height: 38)
                            .overlay(Circle().stroke(Color.white, lineWidth: p.accent == i ? 3 : 0).padding(-5))
                            .scaleEffect(p.accent == i ? 1.15 : 1)
                    }.buttonStyle(.island)
                }
            }
        }
    }

    var done: some View {
        ZStack {
            Confetti()
            VStack(spacing: 10) {
                Text(p.name.isEmpty ? L.t("obReady") : "\(L.t("obReady")), \(p.name)").font(Fonts.t(34, .bold)).foregroundStyle(.white)
                Text(L.t("obReadySub")).font(Fonts.t(16, .medium)).foregroundStyle(.white).multilineTextAlignment(.center).frame(width: 560)
            }
        }
    }

    var footer: some View {
        HStack {
            if o.step != .welcome && o.step != .done {
                Button { o.back() } label: {
                    Image(systemName: "chevron.backward").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(Circle().fill(Color(white: 0.14)))
                }.buttonStyle(.island)
            }
            Spacer()
            let last = o.step == .done
            Button { last ? o.finish() : o.next() } label: {
                HStack(spacing: 8) { Text(L.t(last ? "obStart" : (o.step == .welcome ? "obBegin" : "next"))); Image(systemName: last ? "sparkles" : "arrow.right") }
                    .font(Fonts.t(17, .bold)).foregroundStyle(.black)
                    .padding(.horizontal, 30).frame(height: 50)
                    .background(Capsule().fill(Color.white))
                    .shadow(color: p.tint.opacity(0.8), radius: 16)
            }
            .buttonStyle(.island)
            Spacer()
            if o.step != .welcome && o.step != .done { Color.clear.frame(width: 44, height: 44) }
        }
    }
}

/// A choice card: lifts on hover, springs and shows a check when chosen, comes in one after the other.
struct Tile<C: View>: View {
    let selected: Bool
    var compact = false
    var index = 0
    let action: () -> Void
    @ViewBuilder var content: C
    @ObservedObject var p = Prefs.shared
    @ObservedObject var hover = HoverBox()
    var body: some View {
        Button(action: action) {
            content
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 14 : 12).padding(.vertical, compact ? 0 : 12)
                .frame(maxWidth: .infinity).frame(height: compact ? 50 : nil)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(selected ? p.tint.opacity(0.35) : Color(white: 0.11)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(selected ? p.tint : Color.white.opacity(hover.on ? 0.3 : 0.12), lineWidth: selected ? 2 : 1))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(.white, p.tint)
                            .offset(x: 6, y: -6).transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
        }
        .buttonStyle(.island)
        .hover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover.on = h } }
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: selected)
        .appearIn(Double(index) * 0.04)
    }
}

/// Confetti bursting out from the middle, then falling.
struct Confetti: View {
    let bits: [(Double, Double, Color, Double)] = (0..<46).map { _ in
        (Double.random(in: 0..<(2 * .pi)), Double.random(in: 140...380), [Color.orange, .pink, .yellow, .mint, .blue, .purple, .red].randomElement()!, Double.random(in: 0...0.25))
    }
    var body: some View {
        ZStack {
            ForEach(Array(bits.enumerated()), id: \.offset) { _, b in
                RoundedRectangle(cornerRadius: 2).fill(b.2).frame(width: 8, height: 12)
                    .keyframeAnimator(initialValue: 0.0, repeating: false) { v, t in
                        v.offset(x: cos(b.0) * b.1 * min(t, 1), y: sin(b.0) * b.1 * 0.6 * min(t, 1) + (t > 1 ? (t - 1) * 160 : 0))
                            .rotationEffect(.degrees(t * 220)).opacity(t > 1.6 ? 0 : 1)
                    } keyframes: { _ in
                        LinearKeyframe(0.0, duration: b.3)
                        CubicKeyframe(1.0, duration: 0.9)
                        CubicKeyframe(2.0, duration: 1.4)
                    }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - the calm corner for everyone who is not Muslim (or did not say)

struct FaithTab: View {
    @ObservedObject var m: Model
    @ObservedObject var p = Prefs.shared
    @ObservedObject var note = Gratitude.shared
    var art: String { switch p.faith { case .christian: "d-bible"; case .jewish: "d-torah"; default: "d-leaf" } }
    var body: some View {
        HStack(spacing: 12) {
            Card {
                VStack(spacing: 14) {
                    HStack { Art.icon(art, 40); Text(L.t("breathe")).font(Fonts.t(18, .semibold)); Spacer() }
                    ZStack {
                        Circle().fill(p.tint.opacity(0.12))
                        Circle().fill(p.tint.opacity(0.35))
                            .phaseAnimator([0.45, 1.0]) { v, s in v.scaleEffect(s) } animation: { _ in .easeInOut(duration: 4) }
                        Text(L.t("breatheIn")).font(Fonts.t(15, .semibold)).foregroundStyle(.white)
                    }.frame(width: 190, height: 190)
                    Text(L.t(prayLine)).font(Fonts.t(13)).foregroundStyle(p.muted).multilineTextAlignment(.center)
                }
            }
            VStack(spacing: 12) {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Art.icon("d-family", 30); Text(L.t("gratitude")).font(Fonts.t(16, .semibold)) }
                        TextEditor(text: $note.text).font(Fonts.t(14)).scrollContentBackground(.hidden)
                            .padding(8).background(RoundedRectangle(cornerRadius: 12).fill(p.card2))
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Art.icon("d-focus", 30); Text(L.t("wordOfDay")).font(Fonts.t(16, .semibold)) }
                        Text(Rappels.tahfiz.filter { !["Niyya", "Bismillah", "Ajr"].contains(where: $0.contains) }[(Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0) % 15])
                            .font(Fonts.t(15)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(height: 380 * p.scale)
    }
    var prayLine: String { switch p.faith { case .christian: "prayChristian"; case .jewish: "prayJewish"; default: "calmLine" } }
}

@MainActor
final class Gratitude: ObservableObject {
    static let shared = Gratitude()
    @Published var text: String { didSet { UserDefaults.standard.set(text, forKey: "n.gratitude.\(Store.day())") } }
    init() { text = UserDefaults.standard.string(forKey: "n.gratitude.\(Store.day())") ?? "" }
}

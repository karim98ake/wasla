import AppKit
import UniformTypeIdentifiers
import CoreText
import SwiftUI

/// His choices for the notch island: where it sits, its language, colours, décor and motion.
/// Kept in UserDefaults; every view reads them, so a change shows at once.
@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()

    enum Placement: String, CaseIterable { case top, edge }          // top of the screen (notch) · the old right-edge rail
    enum Align: String, CaseIterable { case left, center, right }
    enum Lang: String, CaseIterable { case dar, fr, en, ar }
    enum Theme: String, CaseIterable { case dark, light }
    enum Decor: String, CaseIterable { case auto, day, night, none }
    enum MotionLevel: String, CaseIterable { case best, balanced, light, still }
    enum Size: String, CaseIterable { case normal, large }
    /// His faith, from the onboarding: the spiritual tab, the prayer times and the reminders follow it.
    enum Faith: String, CaseIterable { case islam, christian, jewish, spiritual, none, unsaid }

    @Published var placement: Placement { didSet { save("placement", placement.rawValue) } }
    @Published var align: Align { didSet { save("align", align.rawValue) } }
    @Published var lang: Lang { didSet { save("lang", lang.rawValue) } }
    @Published var accent: Int { didSet { UserDefaults.standard.set(accent, forKey: "n.accent") } }
    @Published var theme: Theme { didSet { save("theme", theme.rawValue) } }
    @Published var decor: Decor { didSet { save("decor", decor.rawValue) } }
    @Published var motion: MotionLevel { didSet { save("motion", motion.rawValue) } }
    @Published var size: Size { didSet { save("size", size.rawValue) } }
    @Published var sprites: Bool { didSet { UserDefaults.standard.set(sprites, forKey: "n.sprites") } }
    @Published var lyrics: Bool { didSet { UserDefaults.standard.set(lyrics, forKey: "n.lyrics") } }
    @Published var name: String { didSet { UserDefaults.standard.set(name, forKey: "n.name") } }
    @Published var faith: Faith { didSet { save("faith", faith.rawValue) } }
    /// The adhan of Dohr, Asr, Maghrib and Isha: his own file (copied to Store.dir/adhan) when `adhanMine`,
    /// else the built-in voice. Fajr keeps Afasy's Fajr adhan (it has « الصلاة خير من النوم »).
    @Published var adhanMine: Bool { didSet { UserDefaults.standard.set(adhanMine, forKey: "n.adhanMine") } }
    @Published var adhanFile: String { didSet { UserDefaults.standard.set(adhanFile, forKey: "n.adhanFile") } }
    @Published var goals: [String] { didSet { UserDefaults.standard.set(goals, forKey: "n.goals") } }
    /// Tabs he turned off in the onboarding (or in Réglages).
    @Published var tabsOff: [String] { didSet { UserDefaults.standard.set(tabsOff, forKey: "n.tabsOff") } }
    @Published var onboarded: Bool { didSet { UserDefaults.standard.set(onboarded, forKey: "n.onboarded") } }
    @Published var city: String { didSet { UserDefaults.standard.set(city, forKey: "n.city") } }
    var muslim: Bool { faith == .islam }
    /// Readable from any thread (the reminders and adhan checks).
    nonisolated static var muslimNow: Bool { (UserDefaults.standard.string(forKey: "n.faith") ?? "islam") == "islam" }
    /// Tabs a new user starts without: the IA tab reads other apps' files (~/.claude, ~/.codex) and runs
    /// claude-swap, so it waits until he turns it on.
    nonisolated static let newUserTabsOff = ["agents"]
    /// The IA tab is on: the only switch for every read of Claude or Codex files and every claude-swap call.
    nonisolated static var aiOn: Bool { !(UserDefaults.standard.stringArray(forKey: "n.tabsOff") ?? newUserTabsOff).contains("agents") }
    /// Folders he picked for his code (the daily report's commits, the Copilot list). Empty for a new user:
    /// the app looks in no folder on its own.
    nonisolated static var projectRoots: [URL] {
        (UserDefaults.standard.stringArray(forKey: "n.projectRoots") ?? []).map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    }
    nonisolated static func setProjectRoots(_ urls: [URL]) { UserDefaults.standard.set(urls.map(\.path), forKey: "n.projectRoots") }
    /// He picks the folders that hold his code (one or more); the report and the Copilot list read only those.
    static func pickProjectRoots() {
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.allowsMultipleSelection = true
        o.message = "Les dossiers où sont tes projets (git)"
        o.directoryURL = projectRoots.first
        NSApp.activate(ignoringOtherApps: true)
        if o.runModal() == .OK, !o.urls.isEmpty { setProjectRoots(o.urls) }
    }

    /// His adhan file, when he chose it and it is still there.
    nonisolated static var adhanFileNow: URL? {
        let d = UserDefaults.standard
        guard d.bool(forKey: "n.adhanMine"), let p = d.string(forKey: "n.adhanFile"), !p.isEmpty,
              FileManager.default.fileExists(atPath: p) else { return nil }
        return URL(fileURLWithPath: p)
    }
    /// Picks an audio file and keeps a copy in Store.dir/adhan, so it still plays if the original moves.
    static func pickAdhanFile() {
        let o = NSOpenPanel(); o.canChooseFiles = true; o.canChooseDirectories = false; o.allowsMultipleSelection = false
        o.allowedContentTypes = [.audio]
        o.message = L.t("adhanPick")
        NSApp.activate(ignoringOtherApps: true)
        guard o.runModal() == .OK, let src = o.url else { return }
        let dir = Store.dir.appendingPathComponent("adhan"), fm = FileManager.default
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(src.lastPathComponent)
        do { try fm.copyItem(at: src, to: dest) } catch { Store.log("adhan file copy failed"); return }
        shared.adhanFile = dest.path; shared.adhanMine = true
        Store.log("adhan file set (\(src.pathExtension))")
    }

    private init() {
        let d = UserDefaults.standard
        func get<T: RawRepresentable>(_ k: String, _ def: T) -> T where T.RawValue == String { d.string(forKey: "n.\(k)").flatMap(T.init(rawValue:)) ?? def }
        placement = get("placement", Placement.top)
        align = get("align", Align.center)
        lang = get("lang", Lang.dar)
        accent = d.object(forKey: "n.accent") as? Int ?? 0
        // Wasla rebrand (14 Dec 2026): Rose Wasla became accent 0; move everyone to it once
        if !d.bool(forKey: "n.wasla") { accent = 0; d.set(0, forKey: "n.accent"); d.set(true, forKey: "n.wasla") }
        theme = get("theme", Theme.dark)
        decor = get("decor", Decor.auto)
        motion = get("motion", MotionLevel.best)
        size = get("size", Size.normal)
        sprites = d.object(forKey: "n.sprites") as? Bool ?? true
        lyrics = d.object(forKey: "n.lyrics") as? Bool ?? true
        name = d.string(forKey: "n.name") ?? ""
        faith = get("faith", Faith.islam)
        adhanMine = d.bool(forKey: "n.adhanMine")
        adhanFile = d.string(forKey: "n.adhanFile") ?? ""
        goals = d.stringArray(forKey: "n.goals") ?? []
        tabsOff = d.stringArray(forKey: "n.tabsOff") ?? Self.newUserTabsOff
        onboarded = d.bool(forKey: "n.onboarded")
        city = d.string(forKey: "n.city") ?? "Rabat"
    }
    private func save(_ k: String, _ v: String) { UserDefaults.standard.set(v, forKey: "n.\(k)") }

    static let accents: [(String, Color)] = [
        ("Wasla", Color(red: 1.0, green: 0.18, blue: 0.54)),     // Rose Wasla #FF2E8A (default)
        ("Bleu", Color(red: 0.18, green: 0.55, blue: 0.96)),
        ("Indigo", Color(red: 0.43, green: 0.36, blue: 0.96)),
        ("Vert", Color(red: 0.19, green: 0.82, blue: 0.35)),
        ("Orange", Color(red: 1.0, green: 0.54, blue: 0.30)),
        ("Rose", Color(red: 1.0, green: 0.36, blue: 0.54)),
        ("Or", Color(red: 1.0, green: 0.83, blue: 0.42)),
        ("Turquoise", Color(red: 0.25, green: 0.80, blue: 0.80)),
    ]
    var tint: Color { Self.accents[min(max(accent, 0), Self.accents.count - 1)].1 }
    var scale: CGFloat { size == .large ? 1.14 : 1 }
    var rtl: Bool { lang == .ar }

    // the open/close spring, by motion level (LiveIsland's numbers for « best »)
    var spring: Animation? {
        switch motion {
        case .best: .spring(duration: 0.5, bounce: 0.14)
        case .balanced: .spring(duration: 0.42, bounce: 0.06)
        case .light: .easeInOut(duration: 0.2)
        case .still: nil
        }
    }
    var stagger: Double { motion == .best ? 0.04 : 0 }

    // colours of the panel
    var bg: Color { theme == .dark ? Color(red: 5/255, green: 5/255, blue: 6/255) : Color(red: 0.965, green: 0.965, blue: 0.975) }
    var card: Color { theme == .dark ? Color(red: 19/255, green: 18/255, blue: 25/255) : .white }       // Surface #131219
    var card2: Color { theme == .dark ? Color(red: 27/255, green: 26/255, blue: 35/255) : Color(white: 0.93) }   // Carte #1B1A23
    var text: Color { theme == .dark ? Color(red: 247/255, green: 245/255, blue: 250/255) : Color(red: 0.07, green: 0.07, blue: 0.1) }
    var muted: Color { theme == .dark ? Color(red: 142/255, green: 138/255, blue: 156/255) : Color(white: 0.45) }
    var line: Color { theme == .dark ? Color(red: 42/255, green: 40/255, blue: 51/255) : Color.black.opacity(0.07) }

    /// Night décor from Maghrib to Fajr when « auto ».
    func night(_ now: Date) -> Bool {
        switch decor {
        case .day: return false
        case .night: return true
        case .none: return theme == .dark
        case .auto:
            let t = Salat.times(for: now)
            let fajr = t.first { $0.0 == .fajr }?.1 ?? now, maghrib = t.first { $0.0 == .maghrib }?.1 ?? now
            return now < fajr || now >= maghrib
        }
    }
}

// MARK: - fonts

/// General Sans for words and Pixelify Sans for numbers when they sit in Resources/Fonts; the system's otherwise.
@MainActor
enum Fonts {
    static var ui = "General Sans"
    static var px = "Pixelify Sans"
    static var hasUI = false, hasPX = false
    static func register() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where ["otf", "ttf"].contains(f.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
        }
        hasUI = NSFont(name: "GeneralSans-Medium", size: 12) != nil || NSFont(name: "General Sans", size: 12) != nil
        hasPX = NSFont(name: "PixelifySans-Bold", size: 12) != nil || NSFont(name: "Pixelify Sans", size: 12) != nil
    }
    static func t(_ size: CGFloat, _ w: Font.Weight = .medium) -> Font {
        let s = size * Prefs.shared.scale
        guard hasUI else { return .system(size: s, weight: w) }
        let name = switch w { case .semibold, .bold, .heavy: "GeneralSans-Semibold"; case .regular, .light: "GeneralSans-Regular"; default: "GeneralSans-Medium" }
        return .custom(NSFont(name: name, size: s) != nil ? name : ui, size: s).weight(w)
    }
    static func n(_ size: CGFloat) -> Font {
        let s = size * Prefs.shared.scale
        guard hasPX else { return .system(size: s, weight: .semibold, design: .rounded).monospacedDigit() }
        return .custom(NSFont(name: "PixelifySans-Bold", size: s) != nil ? "PixelifySans-Bold" : px, size: s)
    }
}

// MARK: - pictures (Resources/Art, pixel art made with Codex)

@MainActor
enum Art {
    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]
    static func image(_ name: String) -> NSImage? {
        if let i = cache[name] { return i }
        let url = Bundle.main.resourceURL?.appendingPathComponent("Art/\(name)")
        let i = url.flatMap { NSImage(contentsOf: $0) }
        cache[name] = i
        return i
    }
    /// Letters for the language icons (same as on Windows).
    static let langGlyph = ["d-lang-ar": "ع", "d-lang-dar": "دا", "d-lang-en": "En", "d-lang-fr": "Fr"]
    /// An icon (d-*): a Hugeicons line glyph (Art/h, made by windows/scripts/mac-icons.mjs) drawn in the text colour,
    /// inside the same h×h box the old 3D icons used. Other names (the logo) stay full-colour pictures.
    static func icon(_ name: String, _ h: CGFloat) -> some View {
        Group {
            if let i = image("h/\(name).png") {
                Image(nsImage: i).renderingMode(.template).interpolation(.high).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: h * 0.8, height: h * 0.8).frame(width: h, height: h)
            } else if let g = langGlyph[name] {
                Text(g).font(Fonts.t(h * 0.36, .semibold))
                    .frame(width: h * 0.8, height: h * 0.8)
                    .background(RoundedRectangle(cornerRadius: h * 0.22, style: .continuous).fill(.primary.opacity(0.1)))
                    .frame(width: h, height: h)
            } else if let i = image("\(name).png") {
                Image(nsImage: i).interpolation(.high).resizable().aspectRatio(contentMode: .fit).frame(height: h)
            }
        }
    }
    /// The Wasla signature: the link + « wasla » (brand kit · Logo principal).
    static func lockup(_ size: CGFloat, mark: String = "wasla-pink", color: Color = Color(red: 247/255, green: 245/255, blue: 250/255)) -> some View {
        HStack(spacing: size * 0.28) {
            icon(mark, size * 1.05 * 345 / 475)
            Text("wasla").font(Fonts.t(size, .semibold)).tracking(-size * 0.045).foregroundStyle(color)
        }
    }
    static func sprite(_ name: String, _ h: CGFloat) -> some View {
        Group {
            if let i = image("\(name).png") { Image(nsImage: i).interpolation(.none).resizable().aspectRatio(contentMode: .fit).frame(height: h) }
        }
    }
    static func backdrop(_ name: String) -> some View {
        Group {
            if let i = image(name) { Image(nsImage: i).interpolation(.none).resizable().aspectRatio(contentMode: .fill) } else { Color.clear }
        }.allowsHitTesting(false)
    }
}

// MARK: - words in four languages

enum L {
    /// [Darija (Latin), Français, English, العربية]
    static let words: [String: [String]] = [
        "home": ["Accueil", "Accueil", "Home", "الرئيسية"],
        "clip": ["Clipboard", "Presse-papiers", "Clipboard", "الحافظة"],
        "tools": ["Outils", "Outils", "Tools", "الأدوات"],
        "cam": ["Caméra · Son", "Caméra · Son", "Camera · Sound", "الكاميرا · الصوت"],
        "agents": ["IA", "IA", "AI", "الذكاء"],
        "quran": ["Quran", "Coran", "Quran", "القرآن"],
        "settings": ["Réglages", "Réglages", "Settings", "الإعدادات"],
        "nextSalat": ["Salat jaya", "Prochaine prière", "Next prayer", "الصلاة القادمة"],
        "claude": ["Claude · semaine", "Claude · semaine", "Claude · week", "Claude · الأسبوع"],
        "nothingSub": ["7ell Spotify ola Musique, ghadi ybanu hna", "Lance Spotify ou Musique, ça s'affiche ici", "Play Spotify or Music, it shows here", "شغّل Spotify أو الموسيقى وستظهر هنا"],
        "nothing": ["Ma kayn 7ta music", "Rien ne joue", "Nothing playing", "لا شيء يُشغَّل"],
        "all": ["Kolchi", "Tout", "All", "الكل"],
        "pinned": ["Mépinglin", "Épinglés", "Pinned", "المثبّتة"],
        "text": ["Texte", "Texte", "Text", "نص"],
        "links": ["Liens", "Liens", "Links", "روابط"],
        "images": ["Images", "Images", "Images", "صور"],
        "colors": ["Couleurs", "Couleurs", "Colors", "ألوان"],
        "code": ["Code", "Code", "Code", "كود"],
        "search": ["Qelleb…", "Rechercher…", "Search…", "ابحث…"],
        "later": ["Mn b3d", "Plus tard", "Later", "لاحقًا"],
        "finished": ["sala", "a fini", "finished", "انتهى"],
        "working": ["khddamin", "en cours", "working", "تعمل"],
        "thisWeek": ["had l-ousbou3", "cette semaine", "this week", "هذا الأسبوع"],
        "resets": ["kayrja3 men", "remise à zéro dans", "resets in", "يتجدد بعد"],
        "lastSeen": ["akhir mrra", "vu il y a", "seen", "آخر نشاط"],
        "closed": ["msddoud", "fermé", "closed", "مغلق"],
        "notInstalled": ["ma mtbbtch", "pas installé", "not installed", "غير مثبت"],
        "whatNow": ["Chno khddamin 3lih daba", "En ce moment", "Right now", "الآن"],
        "week7": ["7 iyam", "7 jours", "7 days", "7 أيام"],
        "light": ["Byed", "Clair", "Light", "فاتح"],
        "back": ["Rje3", "Retour", "Back", "رجوع"],
        "faith": ["Rou7", "Spiritualité", "Spirit", "روحانيات"],
        "adhanVoice": ["Sout l-adhan", "Voix de l'adhan", "Adhan voice", "صوت الأذان"],
        "adhanMine": ["Fichier dyali…", "Mon fichier…", "My file…", "ملف من عندي…"],
        "adhanListen": ["Sme3", "Écouter", "Listen", "استمع"],
        "adhanPick": ["Khtar l-adhan (mp3, m4a…). Ghadi ykhdem f Dohr, 3asr, Maghrib w 3icha; Fajr yb9a b sout Afasy.", "Choisis ton adhan (mp3, m4a…). Il sonnera à Dohr, Asr, Maghrib et Isha ; Fajr garde la voix d'Afasy.", "Choose your adhan (mp3, m4a…). It plays at Dohr, Asr, Maghrib and Isha; Fajr keeps Afasy's voice.", "اختر الأذان (mp3، m4a…). يُرفع في الظهر والعصر والمغرب والعشاء، والفجر بصوت العفاسي."],
        "obHello": ["Mer7ba bik f Wasla", "Bienvenue dans Wasla", "Welcome to Wasla", "مرحبًا بك في وصلة"],
        "obHelloSub": ["L-messages, l-IA, l-fichiers w n-nhar dyalek, kolchi f l-notch. Khtar l-lougha.", "Tes messages, tes IA, tes fichiers et ta journée, dans l'encoche. Choisis ta langue.", "Your messages, AIs, files and day, in the notch. Pick your language.", "رسائلك وذكاؤك الاصطناعي وملفاتك ويومك في الشق. اختر لغتك."],
        "obBegin": ["Yallah nbdaw", "Commencer", "Let's go", "لنبدأ"],
        "obYou": ["Chkoun nta?", "Qui es-tu ?", "Who are you?", "من أنت؟"],
        "obYouSub": ["Chno smiytek? Wasla ghadi ysellem 3lik biha.", "Comment tu t'appelles ? Wasla t'appellera comme ça.", "What's your name? Wasla will greet you with it.", "ما اسمك؟ سيحييك وصلة به."],
        "obName": ["Smiytek", "Ton prénom", "Your first name", "اسمك"],
        "obCity": ["L-mdina", "Ta ville", "Your city", "مدينتك"],
        "obFaith": ["Chno d-din dyalek?", "Ta foi", "Your faith", "ما هو دينك؟"],
        "obFaithSub": ["Bach n3tik l-blasa r-rou7iya li tnasbek. T9der tbeddlha f Réglages.", "Pour t'offrir le coin spirituel qui te ressemble. Modifiable dans Réglages.", "So your spiritual corner fits you. You can change it in Settings.", "لنقدم لك الركن الروحي المناسب. يمكنك تغييره لاحقًا."],
        "obPrivate": ["Kaybqa ghir f l-Mac dyalek, ma kaytsifet l 7ta wa7ed.", "Reste uniquement sur ton Mac, rien n'est envoyé.", "Stays on your Mac only, nothing is sent.", "يبقى على جهازك فقط."],
        "fIslam": ["Islam", "Islam", "Islam", "الإسلام"],
        "fChristian": ["Masi7i", "Christianisme", "Christianity", "المسيحية"],
        "fJewish": ["Yahoudi", "Judaïsme", "Judaism", "اليهودية"],
        "fSpiritual": ["Rou7i bla din", "Spirituel, sans religion", "Spiritual, no religion", "روحاني بلا دين"],
        "fNone": ["Ma kanthemmch", "Aucune", "None", "لا شيء"],
        "fUnsaid": ["Ma bghitch ngoul", "Je préfère ne pas dire", "Prefer not to say", "أفضل عدم القول"],
        "obGoals": ["Chno bghiti t7sen?", "Tes objectifs", "Your goals", "أهدافك"],
        "obGoalsSub": ["Ghadi nfkkrok w nchj3ok kol nhar. Khtar li bghiti.", "Je te rappelle et t'encourage chaque jour. Choisis-en quelques-uns.", "I'll remind and cheer you on every day. Pick a few.", "سأذكرك وأشجعك كل يوم."],
        "gPrayIslam": ["Salat f wa9tha", "Prier à l'heure", "Pray on time", "الصلاة في وقتها"],
        "gPrayChristian": ["Sali w 9ra", "Prier et lire", "Pray and read", "الصلاة والقراءة"],
        "gPrayJewish": ["Sali w t3allem", "Prier et étudier", "Pray and study", "الصلاة والدراسة"],
        "gMeditate": ["Méditation", "Méditer", "Meditate", "التأمل"],
        "gSport": ["Riyada", "Sport", "Exercise", "الرياضة"],
        "gWater": ["Chrob lma", "Boire de l'eau", "Drink water", "شرب الماء"],
        "gFocus": ["Focus f l-khedma", "Focus au travail", "Focus at work", "التركيز"],
        "gPhone": ["Telephone 9lil", "Moins de téléphone", "Less phone", "هاتف أقل"],
        "gFamily": ["L-3a2ila", "Famille", "Family", "العائلة"],
        "gLearn": ["T3llem", "Apprendre", "Learn", "التعلم"],
        "gSleep": ["N3es bkri", "Dormir tôt", "Sleep early", "النوم مبكرًا"],
        "gPrayIslamD": ["Salit l-5 f wa9thom", "J'ai prié à l'heure", "I prayed on time", "صليت في الوقت"],
        "gPrayChristianD": ["Salit w 9rit chwiya", "J'ai prié et lu un peu", "I prayed and read a little", "صليت وقرأت"],
        "gPrayJewishD": ["Salit w t3llemt", "J'ai prié et étudié", "I prayed and studied", "صليت ودرست"],
        "gMeditateD": ["Drt 5 d9aye9 dyal l-hdou2", "5 minutes de calme", "5 calm minutes", "5 دقائق هدوء"],
        "gSportD": ["Drt riyada (20 d9i9a)", "Sport (20 min)", "Exercise (20 min)", "رياضة 20 دقيقة"],
        "gWaterD": ["Chrbt 8 kissan d lma", "8 verres d'eau", "8 glasses of water", "8 أكواب ماء"],
        "gFocusD": ["Kmmelt tâche mohimma", "Tâche importante finie", "Finished an important task", "أنهيت مهمة مهمة"],
        "gPhoneD": ["Ma t7kmtch f t-telephone", "Peu de téléphone", "Little phone time", "هاتف قليل"],
        "gFamilyD": ["Ttaslt b l-3a2ila", "Appelé la famille", "Called family", "اتصلت بالعائلة"],
        "gLearnD": ["T3llemt chi 7aja jdida", "Appris quelque chose", "Learned something", "تعلمت شيئًا"],
        "gSleepD": ["N3est 9bel 23h", "Couché avant 23 h", "In bed before 11 pm", "نمت قبل 11"],
        "obTools": ["Chno bghiti f Wasla?", "Que veux-tu dans Wasla ?", "What do you want in Wasla?", "ماذا تريد في وصلة؟"],
        "obToolsSub": ["Les onglets li ma khtartich ghadi yt7iydou. Trj3hom f Réglages.", "Les onglets non choisis sont masqués. Réactivables dans Réglages.", "Unchosen tabs are hidden. Turn them back on in Settings.", "الأقسام غير المختارة تُخفى."],
        "obStyle": ["L-chkl dyalek", "Ton style", "Your look", "مظهرك"],
        "obStyleSub": ["L-lon w l-thème. Kolchi kaytbeddel f l-blasa.", "Couleur et thème, en direct.", "Color and theme, live.", "اللون والمظهر."],
        "obReady": ["Sala", "C'est prêt", "All set", "جاهز"],
        "obReadySub": ["Dwez l-curseur 3la l-notch bach t7el Wasla. ⌃⇧V l l-clipboard, w jerr ay fichier l l-notch.", "Survole l'encoche pour ouvrir Wasla. ⌃⇧V pour le presse-papiers, glisse un fichier sur l'encoche.", "Hover the notch to open Wasla. ⌃⇧V for the clipboard, drop a file on the notch.", "مرر المؤشر فوق الشق لفتح وصلة."],
        "obStart": ["Yallah!", "C'est parti !", "Let's go!", "هيا!"],
        "breathe": ["Tnffes", "Respire", "Breathe", "تنفس"],
        "breatheIn": ["Dkhel… khrej", "Inspire… expire", "In… out", "شهيق… زفير"],
        "gratitude": ["3lach ana farah l-youm", "Gratitude du jour", "Today's gratitude", "امتنان اليوم"],
        "wordOfDay": ["Kelma dyal l-youm", "Le mot du jour", "Word of the day", "كلمة اليوم"],
        "prayChristian": ["Khod 5 d9aye9 tsali wla t9ra.", "Prends 5 minutes pour prier ou lire.", "Take 5 minutes to pray or read.", "خذ 5 دقائق للصلاة أو القراءة."],
        "prayJewish": ["Khod 5 d9aye9 tsali wla tt3llem.", "Prends 5 minutes pour prier ou étudier.", "Take 5 minutes to pray or study.", "خذ 5 دقائق للصلاة أو الدراسة."],
        "calmLine": ["4 sanya dakhla, 4 khrja. 4 marrat.", "4 secondes d'inspiration, 4 d'expiration. 4 fois.", "4 seconds in, 4 out. 4 times.", "4 ثوان شهيق و4 زفير."],
        "motivation": ["Tahfiz", "Motivation", "Motivation", "تحفيز"],
        "cFiles": ["Fichiers", "Fichiers", "Files", "الملفات"],
        "cImages": ["Tsawer", "Images", "Images", "الصور"],
        "cPdf": ["PDF", "PDF", "PDF", "PDF"],
        "cMedia": ["Video & sot", "Vidéo & son", "Video & audio", "فيديو وصوت"],
        "cCapture": ["Capture", "Capture", "Capture", "التقاط"],
        "cWork": ["Lkhedma", "Travail", "Work", "العمل"],
        "tRename": ["Beddel smiyat", "Renommer en lot", "Batch rename", "إعادة التسمية"],
        "tZip": ["Dir ZIP", "Compresser en ZIP", "Make a ZIP", "ضغط ZIP"],
        "tImgConvert": ["Beddel format", "Changer le format", "Change format", "تغيير الصيغة"],
        "tResize": ["Sgher l'image", "Redimensionner", "Resize", "تصغير"],
        "tCompress": ["Khffef", "Alléger", "Compress", "تخفيف"],
        "tCutout": ["7iyed l'fond", "Détourer", "Remove background", "إزالة الخلفية"],
        "tImgPdf": ["Tsawer → PDF", "Images → PDF", "Images → PDF", "صور ← PDF"],
        "tPdfMerge": ["Jme3 PDF", "Fusionner des PDF", "Merge PDFs", "دمج PDF"],
        "tPdfImg": ["PDF → tsawer", "PDF → images", "PDF → images", "PDF ← صور"],
        "tDocPdf": ["Word → PDF", "Word / texte → PDF", "Word / text → PDF", "وورد ← PDF"],
        "tMp4": ["Video → MP4", "Vidéo → MP4", "Video → MP4", "فيديو ← MP4"],
        "tVidSmall": ["Khffef video", "Alléger une vidéo", "Shrink a video", "تخفيف فيديو"],
        "tGif": ["Video → GIF", "Vidéo → GIF", "Video → GIF", "فيديو ← GIF"],
        "tMp3": ["Khrrej sot MP3", "Extraire le son MP3", "Extract MP3", "استخراج MP3"],
        "tUnzip": ["Fokk ZIP", "Dézipper", "Unzip", "فك الضغط"],
        "tPaths": ["Nsekh chemin", "Copier les chemins", "Copy paths", "نسخ المسارات"],
        "obCitySub": ["Clicki 3la mdintek: 3liha kayt7sbo w9at salat w l-jaw", "Clique sur ta ville : elle sert aux heures de prière et à la météo", "Click your city: it sets prayer times and weather", "اضغط على مدينتك: منها أوقات الصلاة والطقس"],
        "obCountry": ["Bladek", "Ton pays", "Your country", "بلدك"],
        "obSearchCountry": ["9elleb 3la bladek…", "Cherche ton pays…", "Search your country…", "ابحث عن بلدك…"],
        "obCityIn": ["Mdintek f", "Ta ville en/au", "Your city in", "مدينتك في"],
        "obSearchCity": ["Kteb smiyt mdintek…", "Écris le nom de ta ville…", "Type your city…", "اكتب اسم مدينتك…"],
        "obCityFail": ["Ma l9inahach. Chouf l-internet ola kteb-ha b chkel akhor.", "Introuvable. Vérifie internet ou écris-la autrement.", "Not found. Check internet or spell it differently.", "لم نجدها. تحقق من الإنترنت أو اكتبها بشكل آخر."],
        "obMethod": ["W9at salat:", "Heures de prière :", "Prayer times:", "أوقات الصلاة:"],
        "cpTitle": ["Copilote réunion", "Copilote réunion", "Meeting copilot", "مساعد الاجتماع"],
        "cpSub": ["Kaysme3 l-meeting w kay3tik chno tsewwel w chno tjaweb, 3la 7sab l-code dyal l-projet", "Écoute la réunion et te dit quoi demander et quoi répondre, d'après le code du projet", "Listens to the meeting and tells you what to ask and answer, from the project's code", "يستمع للاجتماع ويقترح ما تسأل وما تجيب، حسب كود المشروع"],
        "cpStart": ["Bda", "Démarrer", "Start", "ابدأ"],
        "cpStop": ["Wa9ef", "Arrêter", "Stop", "إيقاف"],
        "cpFast": ["Sri3", "Rapide", "Fast", "سريع"],
        "cpPrecise": ["Dqi9", "Précis", "Precise", "دقيق"],
        "cpOther2": ["Dossier akhor…", "Autre dossier…", "Other folder…", "مجلد آخر…"],
        "cpReading": ["Kan9ra l-projet…", "Je lis le projet…", "Reading the project…", "أقرأ المشروع…"],
        "cpListening": ["Kansme3…", "J'écoute…", "Listening…", "أستمع…"],
        "cpThinking": ["Kanfekker…", "Je réfléchis…", "Thinking…", "أفكر…"],
        "cpAnswer": ["Jaweb b hadi", "Réponds", "Answer", "أجب"],
        "cpAsk": ["Sewwel", "Demande", "Ask", "اسأل"],
        "cpFollow": ["Relances", "Relances", "Follow-ups", "متابعة"],
        "cpHeard": ["Chno tgal", "Ce qui a été dit", "What was said", "ما قيل"],
        "cpMe": ["Ana", "Moi", "Me", "أنا"],
        "cpOther": ["Huwa", "Autre", "Other", "الآخر"],
        "cpSpeak": ["Hder, ana kansme3.", "Parle, j'écoute.", "Talk, I'm listening.", "تكلم، أنا أستمع."],
        "cpNoClaude": ["Claude Code ma kaynch f had l-Mac.", "Claude Code n'est pas installé sur ce Mac.", "Claude Code isn't installed on this Mac.", "Claude Code غير مثبت."],
        "cpHderBusy": ["Hder khddam deja: wa9fo 9bel.", "Hder enregistre déjà : arrête-le d'abord.", "Hder is already recording: stop it first.", "Hder يسجل: أوقفه أولاً."],
        "cpDied": ["Claude t7ebbes. 3awed bda.", "Claude s'est arrêté. Redémarre.", "Claude stopped. Start again.", "توقف Claude. أعد البدء."],
        "scWrite": ["Kteb", "Écrire", "Write", "اكتب"],
        "scOpen": ["7ell", "Ouvrir", "Open", "افتح"],
        "scClean": ["Bla tracking", "Lien propre", "Clean link", "رابط نظيف"],
        "scTracking": ["Had l-lien fih tracking (utm…).", "Ce lien contient du pistage (utm…).", "This link has tracking (utm…).", "هذا الرابط فيه تتبع."],
        "scCall": ["3eyyet", "Appeler", "Call", "اتصل"],
        "scCopyT": ["Copier", "Copier", "Copy", "انسخ"],
        "scTranslate": ["Terjem", "Traduire", "Translate", "ترجم"],
        "cpShort": ["Copilote", "Copilote", "Copilot", "المساعد"],
        "lvDownloaded": ["Tcharja, rah f l-plateau", "Téléchargé, dans le plateau", "Downloaded, in the tray", "تم التنزيل، في الدرج"],
        "lvShow": ["Fin kayn", "Afficher", "Show", "أظهر"],
        "lvJoin": ["Dkhol", "Rejoindre", "Join", "انضم"],
        "lvNow": ["Bdat daba.", "Ça commence maintenant.", "Starting now.", "تبدأ الآن."],
        "lvNowLink": ["Bdat daba. Clicki bach tdkhol.", "Ça commence. Clique pour rejoindre.", "Starting. Click to join.", "تبدأ الآن. اضغط للانضمام."],
        "lvNowShort": ["Daba", "Maint.", "Now", "الآن"],
        "lvHeld": ["%d messages wslo f l-partage", "%d messages pendant ton partage", "%d messages while you shared", "%d رسائل أثناء المشاركة"],
        "lvHeldSub": ["Khbbithom bach ma ybanouch f l-écran.", "Cachés pour ne pas s'afficher à l'écran.", "Hidden so they didn't show on screen.", "أُخفيت حتى لا تظهر على الشاشة."],
        "lvSee": ["Chouf", "Voir", "See", "اعرض"],
        "lvMorning": ["Sba7 l-khir%@ ☀️", "Bonjour%@ ☀️", "Good morning%@ ☀️", "صباح الخير%@ ☀️"],
        "lvNoMeeting": ["Ma kayn 7ta réunion", "Aucune réunion", "No meetings", "لا اجتماعات"],
        "lvMeetings": ["%d réunions", "%d réunions", "%d meetings", "%d اجتماعات"],
        "waitTitle": ["%d messages ma jawbtihomch", "%d messages sans réponse", "%d unanswered messages", "%d رسائل بلا رد"],
        "waitLater": ["Mn b3d", "Plus tard", "Later", "لاحقاً"],
        "fcDone": ["Bravo, %d min dyal focus 🎉", "Bravo, %d min de focus 🎉", "Well done, %d min of focus 🎉", "أحسنت، %d دقيقة تركيز 🎉"],
        "fcHeld": ["%d messages tsennawk", "%d messages t'attendent", "%d messages are waiting", "%d رسائل تنتظرك"],
        "fcNothing": ["Ma wsel walo, kolchi hani.", "Rien n'est arrivé, tout va bien.", "Nothing came in.", "لم يصل شيء."],
        "vhCase": ["Boîte", "Boîtier", "Case", "العلبة"],
        "vhConnected": ["Tconnectaw", "Connectés", "Connected", "متصلة"],
        "tOcr": ["Texte mn l-écran (⌃⌥T)", "Texte de l'écran (⌃⌥T)", "Text from screen (⌃⌥T)", "نص من الشاشة"],
        "ocrCopied": ["Tcopia l-texte ✓", "Texte copié ✓", "Text copied ✓", "نُسخ النص ✓"],
        "ocrNone": ["Ma l9it 7ta texte.", "Aucun texte trouvé.", "No text found.", "لا يوجد نص."],
        "vrListen": ["Kansme3… goul rappel dyalek", "J'écoute… dis ton rappel", "Listening… say your reminder", "أستمع… قل تذكيرك"],
        "vrExample": ["Bhal: « Fakkarni n3iyet l-Karim 3 l-3chiya » · ⌃⌥R bach tsali", "Ex. : « Rappelle-moi d'appeler Karim à 18 h » · ⌃⌥R pour finir", "E.g. « Remind me to call Karim at 6 pm » · ⌃⌥R to finish", "مثال: « ذكرني أتصل بكريم الساعة 6 » · ⌃⌥R للإنهاء"],
        "vrFail": ["Ma fhemtch l-wa9t. 3awed.", "Je n'ai pas compris l'heure. Réessaie.", "Didn't get the time. Try again.", "لم أفهم الوقت."],
        "vrNow": ["Daba wa9tha ⏰", "C'est l'heure ⏰", "It's time ⏰", "حان الوقت ⏰"],
        "vrDone": ["Safi", "Fait", "Done", "تم"],
        "obWhere": ["Fin kayn?", "Tu es où ?", "Where are you?", "أين أنت؟"],
        "obWhereSub": ["Kteb mdintek (ay blad f l-3alam) ola khalli Wasla yl9aha. Menha l-w9at w l-jaw.", "Écris ta ville (n'importe quel pays) ou laisse Wasla la trouver. Elle sert aux horaires et à la météo.", "Type your city (any country) or let Wasla find it. Used for times and weather.", "اكتب مدينتك (أي بلد) أو دع وصلة تجدها."],
        "obLocate": ["L9a fin ana", "Me localiser", "Locate me", "حدد موقعي"],
        "economy": ["Économie", "Économie", "Saver", "توفير"],
        "economyOn": ["Kat3awed tchargi l-page ila tqqlat", "Recharge une page trop lourde", "Refreshes a page that gets heavy", "يعيد تحميل الصفحة الثقيلة"],
        "economyOff": ["Tafya", "Désactivée", "Off", "متوقف"],
        "voiceNote": ["Vocal", "Vocal", "Voice note", "رسالة صوتية"],
        "voiceOpenChat": ["7ell chi conversation 3ad sjjel.", "Ouvre d'abord une conversation.", "Open a chat first.", "افتح محادثة أولاً."],
        "voiceRec": ["Kansjjel…", "J'enregistre…", "Recording…", "أسجل…"],
        "voiceSend": ["Sifet", "Envoyer", "Send", "أرسل"],
        "voiceSent": ["Tsiffet l-vocal", "Vocal envoyé", "Voice note sent", "أُرسل الصوت"],
        "voiceFail": ["Ma l9itch l-micro f WhatsApp: 7ellit lik l-conversation.", "Micro WhatsApp introuvable : j'ai ouvert la conversation.", "Couldn't find WhatsApp's mic: opened the chat.", "لم أجد الميكروفون: فتحت المحادثة."],
        "choose": ["Khtar", "Choisir", "Choose", "اختر"],
        "run": ["Lancer", "Lancer", "Run", "ابدأ"],
        "fromTray": ["Mn plateau", "Du plateau", "From tray", "من الدرج"],
        "newName": ["Smiya jdida", "Nouveau nom", "New name", "الاسم الجديد"],
        "pickTool": ["Khtar outil", "Choisis un outil", "Pick a tool", "اختر أداة"],
        "pickToolSub": ["Mn b3d 7ett l'fichiers hna", "Puis dépose tes fichiers ici", "Then drop your files here", "ثم ضع ملفاتك هنا"],
        "defisToday": ["Défis dyal l-youm", "Défis du jour", "Today's challenges", "تحديات اليوم"],
        "redoOnboarding": ["3awed l-onboarding", "Refaire l'accueil", "Redo onboarding", "إعادة الترحيب"],
        "yes": ["Ah", "Oui", "Yes", "نعم"],
        "no": ["La", "Non", "No", "لا"],
        "messages": ["Messages", "Messages", "Messages", "الرسائل"],
        "accounts": ["Comptes", "Comptes", "Accounts", "الحسابات"],
        "add": ["Zid", "Ajouter", "Add", "إضافة"],
        "noAccounts": ["Zid WhatsApp, Meta wla Gmail. Kol compte bo7do, scanni l-QR mrra w7da.", "Ajoute WhatsApp, Meta ou Gmail. Chaque compte est séparé; scanne le QR une fois.", "Add WhatsApp, Meta or Gmail. Each account is separate; scan the QR once.", "أضف واتساب أو ميتا أو جيميل. كل حساب منفصل."],
        "messagesHello": ["Ga3 l-messages dyalek f blasa w7da", "Tous tes messages au même endroit", "All your messages in one place", "كل رسائلك في مكان واحد"],
        "latest": ["Akhir l-messages", "Derniers messages", "Latest", "آخر الرسائل"],
        "reload": ["3awed", "Recharger", "Reload", "إعادة تحميل"],
        "bigWindow": ["Fenêtre kbira", "Grande fenêtre", "Big window", "نافذة كبيرة"],
        "removeAccount": ["7iyed l-compte", "Retirer le compte", "Remove account", "إزالة الحساب"],
        "replyHere": ["Jaweb hna…", "Répondre…", "Reply…", "رد هنا…"],
        "sent": ["Tsift", "Envoyé", "Sent", "أُرسل"],
        "notSent": ["Ma tsiftch — 7elt l-conversation", "Pas envoyé — conversation ouverte", "Not sent — conversation opened", "لم يُرسل"],
        "files": ["Fichiers", "Fichiers", "Files", "ملفات"],
        "capture": ["Capture", "Capture", "Capture", "التقاط"],
        "area": ["Jiha", "Zone", "Area", "منطقة"],
        "window": ["Fenêtre", "Fenêtre", "Window", "نافذة"],
        "screen": ["L-écran kaml", "Plein écran", "Full screen", "الشاشة"],
        "recordScreen": ["Sjjel l-écran", "Enregistrer l'écran", "Record screen", "تسجيل الشاشة"],
        "stopRec": ["7bes", "Arrêter", "Stop", "إيقاف"],
        "withMic": ["M3a l-micro", "Avec micro", "With mic", "مع الميكروفون"],
        "tray": ["Plateau", "Plateau", "Tray", "الصينية"],
        "paste": ["Coller", "Coller", "Paste", "لصق"],
        "clear": ["Khwi", "Vider", "Clear", "إفراغ"],
        "convert": ["Beddel", "Convertir", "Convert", "تحويل"],
        "open": ["7el", "Ouvrir", "Open", "فتح"],
        "copy": ["Copier", "Copier", "Copy", "نسخ"],
        "remove": ["7iyed", "Retirer", "Remove", "إزالة"],
        "close": ["Sedd", "Fermer", "Close", "إغلاق"],
        "next": ["Li ba3d", "Suivant", "Next", "التالي"],
        "dropSub2": ["wla ⌘V · clicki bach tkhtar · double-clic y7el", "ou ⌘V · clic pour choisir · double-clic pour ouvrir", "or ⌘V · click to select · double-click to open", "أو ⌘V · انقر للاختيار"],
        "drop": ["Lo7 hna chi fichier", "Dépose un fichier ici", "Drop a file here", "اسحب ملفًا هنا"],
        "dropSub": ["w jerro mnin ma bghiti", "et ressors-le où tu veux", "and drag it out anywhere", "واسحبه إلى أي مكان"],
        "copied": ["Tcopia ✓", "Copié ✓", "Copied ✓", "نُسخ ✓"],
        "emptyClip": ["Copi chi 7aja w ghatban hna", "Copie quelque chose, ça apparaît ici", "Copy something, it shows up here", "انسخ شيئًا وسيظهر هنا"],
        "tasks": ["Tâches", "Tâches", "Tasks", "المهام"],
        "newTask": ["+ Tâche", "+ Tâche", "+ Task", "+ مهمة"],
        "board": ["Board", "Tableau", "Board", "اللوحة"],
        "focus": ["Focus", "Focus", "Focus", "تركيز"],
        "timer": ["Minuteur", "Minuteur", "Timer", "مؤقت"],
        "alarm": ["Alarme", "Alarme", "Alarm", "منبه"],
        "start": ["Bda", "Démarrer", "Start", "ابدأ"],
        "pause": ["W9ef", "Pause", "Pause", "إيقاف"],
        "reset": ["3awed", "Réinit.", "Reset", "إعادة"],
        "notes": ["Notes", "Notes", "Notes", "ملاحظات"],
        "notesHint": ["Kteb hna…", "Écris ici…", "Write here…", "اكتب هنا…"],
        "agenda": ["Agenda", "Agenda", "Calendar", "المواعيد"],
        "today": ["Lyoum", "Aujourd'hui", "Today", "اليوم"],
        "noMeetings": ["Ma kayn 7ta rendez-vous", "Aucun rendez-vous", "No meetings", "لا مواعيد"],
        "connectCal": ["Connecter le calendrier", "Connecter le calendrier", "Connect calendar", "ربط التقويم"],
        "sound": ["Son", "Son", "Sound", "الصوت"],
        "output": ["Sortie", "Sortie", "Output", "الإخراج"],
        "input": ["Micro", "Micro", "Microphone", "الميكروفون"],
        "camOff": ["Caméra msdouda", "Caméra éteinte", "Camera off", "الكاميرا مطفأة"],
        "camOn": ["7el l-caméra", "Allumer la caméra", "Turn camera on", "شغّل الكاميرا"],
        "camAsk": ["3ti Wasla l-caméra f Réglages macOS", "Autorise la caméra dans Réglages macOS", "Allow the camera in macOS Settings", "اسمح بالكاميرا في إعدادات macOS"],
        "mirror": ["Miroir", "Miroir", "Mirror", "مرآة"],
        "sessionsN": ["sessions", "sessions", "sessions", "جلسات"],
        "noSessions": ["Ma kayn 7ta session daba", "Aucune session", "No session right now", "لا توجد جلسات"],
        "answerHere": ["Jaweb Claude mn hna", "Répondre à Claude ici", "Answer Claude here", "أجب Claude من هنا"],
        "recordings": ["Tsjilat", "Enregistrements", "Recordings", "التسجيلات"],
        "page": ["Page", "Page", "Page", "صفحة"],
        "plusPage": ["+1 page", "+1 page", "+1 page", "+1 صفحة"],
        "khatma": ["Khatma", "Khatma", "Khatma", "الختمة"],
        "adhkarS": ["Adhkar s-sbah", "Adhkar du matin", "Morning adhkar", "أذكار الصباح"],
        "adhkarM": ["Adhkar l-3chiya", "Adhkar du soir", "Evening adhkar", "أذكار المساء"],
        "lang": ["Lougha", "Langue", "Language", "اللغة"],
        "place": ["Blasa", "Position", "Position", "المكان"],
        "placeTop": ["Fou9 (notch)", "En haut (notch)", "Top (notch)", "أعلى (النوتش)"],
        "placeEdge": ["Jenb limn", "Bord droit", "Right edge", "الحافة اليمنى"],
        "align": ["Alignement", "Alignement", "Alignment", "المحاذاة"],
        "left": ["Isser", "Gauche", "Left", "يسار"],
        "center": ["Wst", "Centre", "Center", "وسط"],
        "right": ["Limn", "Droite", "Right", "يمين"],
        "color": ["Lawn", "Couleur", "Color", "اللون"],
        "theme": ["Thème", "Thème", "Theme", "المظهر"],
        "dark": ["K7el", "Sombre", "Dark", "داكن"],
        "lightT": ["Byed", "Clair", "Light", "فاتح"],
        "decor": ["Décor", "Décor", "Backdrop", "الخلفية"],
        "auto": ["Auto", "Auto", "Auto", "تلقائي"],
        "day": ["Nhar", "Jour", "Day", "نهار"],
        "night": ["Lil", "Nuit", "Night", "ليل"],
        "noneD": ["Bla", "Aucun", "None", "بدون"],
        "motion": ["Animation", "Animation", "Motion", "الحركة"],
        "best": ["Best", "Max", "Best", "كاملة"],
        "balanced": ["Moyen", "Équilibré", "Balanced", "متوازنة"],
        "lightM": ["Khfif", "Léger", "Light", "خفيفة"],
        "still": ["Wa9ef", "Fixe", "Still", "ثابتة"],
        "size": ["Taille", "Taille", "Size", "الحجم"],
        "normal": ["3adi", "Normal", "Normal", "عادي"],
        "large": ["Kbir", "Grand", "Large", "كبير"],
        "sprites": ["Lou3ibat", "Petits personnages", "Little characters", "الشخصيات"],
        "lyricsP": ["Paroles (lrclib.net)", "Paroles (lrclib.net)", "Lyrics (lrclib.net)", "كلمات الأغاني"],
        "on": ["On", "On", "On", "تشغيل"],
        "off": ["Off", "Off", "Off", "إيقاف"],
        "quit": ["Sedd Wasla", "Quitter Wasla", "Quit Wasla", "إغلاق وصلة"],
        "done": ["Sala!", "Terminé !", "Done!", "انتهى!"],
        "min": ["min", "min", "min", "د"],
    ]
    @MainActor static func t(_ k: String) -> String {
        let i = switch Prefs.shared.lang { case .dar: 0; case .fr: 1; case .en: 2; case .ar: 3 }
        return words[k]?[i] ?? k
    }
}

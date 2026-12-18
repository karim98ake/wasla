import AppKit
import Combine

/// The blocks the island can hold, top to bottom. He picks which ones show (right click on the island).
enum Block: String, CaseIterable, Identifiable {
    case claude, sessions, player, taches, defis, salat, quran, rappels, hder
    var id: String { rawValue }
    var title: String { switch self {
        case .claude: "Limit Claude"; case .sessions: "Sessions"; case .player: "Player (ghir mli kayn chi 7aja khddama)"
        case .taches: "Tâches"; case .defis: "Défis"
        case .salat: "Salat"; case .quran: "Quran"; case .rappels: "Rappels"; case .hder: "Hder" } }
    /// A thin line under these, as in the approved mockup.
    var lineAfter: Bool { self == .claude || self == .sessions }
}

/// What pops out to the left of the island on its own (a session that finished, the adhan…).
struct Alert: Equatable {
    enum Kind { case label, adhan, waiting, ayah, rappel, defis, tahfiz, adhkar, permission, notice, meeting }
    var kind: Kind
    var block: Block
    var text: String
    var detail: String = ""
    /// The session it is about, for « 7el session ».
    var pid: Int? = nil
    /// The reminder it comes from, to mark it done.
    var rappel: String? = nil
    /// The permission request it answers (Permissions.swift).
    var ask: String? = nil
    /// A lower one never replaces a higher one: adhan > a session waiting > done/limit > Quran, adhkar,
    /// défis > tahfiz.
    /// Reading the adhkar (he opened it) gives way only to the adhan and a session that waits for him.
    var prio: Int { switch kind { case .adhan: 6; case .waiting, .adhkar, .permission: 5; case .label, .notice, .meeting: 4; case .ayah, .rappel, .defis: 3; case .tahfiz: 1 } }
}

/// What the island's bulge shows: a block he points at, or an alert.
enum Pane: Hashable { case block(Block), alert }

/// Where the black shape is, in the window's coordinates (top-left origin). The view draws it,
/// the window uses it to know where clicks belong to the island.
struct Geo: Equatable {
    var railTop: CGFloat, railH: CGFloat
    var bulgeW: CGFloat, bulgeH: CGFloat, bulgeY: CGFloat
}

@MainActor
final class Model: ObservableObject {
    static let khatmaPages = 604

    @Published var visible: [Block] { didSet { UserDefaults.standard.set(visible.map(\.rawValue), forKey: "blocks") } }
    @Published var sessions: [ClaudeSession] = []
    @Published var now = Date()
    @Published var pagesRead: Int { didSet { UserDefaults.standard.set(pagesRead, forKey: "pagesRead") } }
    /// Claude accounts and their limits, from claude-swap; nil until it answers (or when it is missing).
    @Published var accounts: [ClaudeAccount]?
    @Published var accountsAt: Date?
    @Published var playing: NowPlaying? { didSet { if playing == nil, hovered == .player { hovered = nil } } }
    let player = NowPlayingProvider()
    @Published var defis: [Defi] = Defis.list()
    @Published var answers: [String: [String: Bool]] = Defis.answers()
    @Published var taches: [Tache] = []
    /// The « Rapport du jour » text while the Tâches pane shows it.
    @Published var rapport: String?
    private var tachesStamp: Date?
    /// The adhkar being read (kept when the bulge closes, so he goes on where he stopped).
    @Published var reader: AdhkarReader?
    /// Today's tasbih while Claude works.
    @Published var tasbih: Int = UserDefaults.standard.integer(forKey: "tasbih-\(Store.day())") {
        didSet { UserDefaults.standard.set(tasbih, forKey: "tasbih-\(Store.day())") }
    }
    /// « Jaweb Claude mn l-Island »: permission requests show here with Allow / Deny.
    @Published var answerFromIsland = Permissions.on { didSet { Permissions.set(answerFromIsland) } }
    private var shownAsks: Set<String> = []
    /// Opens the tasks board window (set by the app delegate).
    var openBoard: (() -> Void)?
    /// « Hder »: the mic and its notes.
    let hder = HderRecorder()
    /// Meetings from the Mac's Calendar.
    let agenda = Agenda()
    private var meetingsTold: Set<String> = []
    /// Opens the notes window on a recording (set by the app delegate).
    var openNotes: ((URL?) -> Void)?

    // what the island shows to its left
    @Published var hovered: Block? { didSet { if let h = hovered { lastPane = .block(h) }; if hovered != .taches, rapport != nil { rapport = nil } } }
    @Published var alert: Alert? { didSet { if alert != nil, hovered == nil { lastPane = .alert } } }
    @Published var centers: [Block: CGFloat] = [:]   // each block's middle, from the island's top
    @Published var railHeight: CGFloat = 200
    @Published var sizes: [Pane: CGSize] = [:]       // each bulge's content, measured ahead
    /// Kept after closing, so the bulge shrinks back into the block it came from.
    private(set) var lastPane: Pane?
    /// ISLAND_SHOW: stays open without the pointer (screenshots).
    var pinned = false

    private var timers: [Timer] = []
    private var openWork: DispatchWorkItem?
    private var pendingOpen: Block?
    private var closeWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?
    private var announced: Set<String> = []

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: "blocks")?.compactMap(Block.init(rawValue:))
        var v = saved ?? [.claude, .sessions, .player, .taches, .defis, .salat, .quran, .rappels, .hder]
        // blocks added on 10 Dec reach a list he saved before them
        if saved != nil, UserDefaults.standard.integer(forKey: "blocksVersion") < 2 {
            v = Block.allCases.filter { v.contains($0) || [.taches, .defis, .rappels].contains($0) }
        }
        UserDefaults.standard.set(2, forKey: "blocksVersion")
        visible = v
        pagesRead = UserDefaults.standard.integer(forKey: "pagesRead")
        sessions = Prefs.aiOn ? SessionReader.read() : []
        // prayers already past at launch are not announced (a relaunch within 2 minutes of one still is)
        for (p, t) in Salat.times(for: now) where t <= now.addingTimeInterval(-120) { announced.insert(key(p, t)) }
        Taches.ensureFolder()
        readTaches()
        timers = [
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.pollSessions() } },
            Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } },
            Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in Task { @MainActor in self?.readTaches() } },
        ]
        timers.forEach { RunLoop.main.add($0, forMode: .common) }
        player.onChange = { [weak self] in self?.playing = $0 }
        player.start()
        Task { await refreshAccounts() }
        // claude-swap asks Anthropic for the limits: once every 2 minutes is plenty
        let usage = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in Task { @MainActor in await self?.refreshAccounts() } }
        RunLoop.main.add(usage, forMode: .common)
        timers.append(usage)
    }

    /// The blocks on the rail now: the player only while something is playing or paused.
    var shown: [Block] { visible.filter { $0 != .player || playing != nil } }

    // MARK: Claude usage (claude-swap)
    var active: ClaudeAccount? { accounts?.first { $0.active } ?? accounts?.first }
    private var warnedAt: Double = 0
    func refreshAccounts() async {
        guard Prefs.aiOn else { accounts = nil; return }
        guard let list = await ClaudeSwap.accounts() else { return }
        accounts = list
        accountsAt = Date()
        // one word when the account in use crosses 80 % and 95 %
        guard let pct = active?.worst?.pct else { return }
        for step in [80.0, 95.0] where pct >= step && warnedAt < step {
            warnedAt = step
            notify(Alert(kind: .label, block: .claude, text: "CLAUDE \(Int(pct))%"), for: 6, sound: .waiting)
        }
        if pct < 80 { warnedAt = 0 }
    }
    func switchAccount(_ a: ClaudeAccount) {
        Task { await ClaudeSwap.switchTo(a.number); await refreshAccounts() }
    }

    func isOn(_ b: Block) -> Bool { visible.contains(b) }
    func toggle(_ b: Block) {
        if isOn(b) { visible.removeAll { $0 == b } } else { visible = Block.allCases.filter { visible.contains($0) || $0 == b } }
    }

    // MARK: sessions: a sound and a word when one finishes or starts waiting
    /// Reading the sessions (and the end of their transcripts) happens off the main thread: a busy
    /// transcript grows all the time and re-reading it there made the island stutter.
    private static let reader = DispatchQueue(label: "island.sessions", qos: .utility)
    private var reading = false
    private func pollSessions() {
        guard !reading else { return }
        reading = true
        let on = Prefs.aiOn, ask = on && answerFromIsland
        Self.reader.async {
            let pending = ask ? Permissions.pending() : []
            let fresh = on ? SessionReader.read() : []
            onMain { [weak self] in self?.reading = false; self?.applySessions(fresh, pending, ask) }
        }
    }
    private func applySessions(_ fresh: [ClaudeSession], _ pending: [PermissionAsk], _ ask: Bool) {
        defer { if ask { showPermissions(pending) } }
        let old = Dictionary(uniqueKeysWithValues: sessions.map { ($0.pid, $0.state) })
        for s in fresh {
            guard let was = old[s.pid], was != s.state else { continue }
            switch s.state {
            case .done where was == .working:
                // the question can land in the transcript a moment after the status: wait one poll,
                // so a turn that ends on a question says « kaysowlek » and not « SALA »
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    guard let self, self.sessions.first(where: { $0.pid == s.pid })?.state == .done else { return }
                    self.notify(Alert(kind: .label, block: .sessions, text: "\(s.name.uppercased()) SALA", pid: s.pid), for: 5, sound: .done)
                }
            case .asks(let q):
                notify(Alert(kind: .waiting, block: .sessions, text: "\(s.name) kaysowlek", detail: q, pid: s.pid), for: 20, sound: .waiting)
            case .waiting(let word):
                // the hook already handed this request to the island: its Allow / Deny alert says more
                if pending.contains(where: { $0.sessionId == s.sessionId }) { continue }
                notify(Alert(kind: .waiting, block: .sessions, text: "\(s.name) kaytsnna l-OK dyalk", detail: word, pid: s.pid), for: 20, sound: .waiting)
            default: break
            }
        }
        if fresh != sessions { sessions = fresh }
    }

    // MARK: salat
    private func key(_ p: Salat.Prayer, _ t: Date) -> String { "\(p.rawValue)-\(Int(t.timeIntervalSince1970))" }
    private func tick() {
        now = Date()
        for (p, t) in Salat.times(for: now) where Prefs.muslimNow && p.isPrayer && t <= now && now.timeIntervalSince(t) < 120 {
            guard announced.insert(key(p, t)).inserted else { continue }
            let kind: Sound.Kind = p == .fajr ? .adhanFajr : .adhan
            notify(Alert(kind: .adhan, block: .salat, text: "Adhan · \(p.label)", detail: Self.clock(t)),
                   for: (Sound.duration(kind) ?? 180) + 3, sound: kind)
            lastSoft = now   // no reminder right after the adhan
        }
        meetingAlerts()
        rappels()
    }

    // MARK: meetings: 10 minutes before, and when it starts
    private func meetingAlerts() {
        if Calendar.current.component(.second, from: now) < 10 { agenda.refresh() }   // once a minute
        for mt in agenda.meetings {
            let left = mt.start.timeIntervalSince(now)
            let key: String? = left > 0 && left <= 600 ? "\(mt.id)-10" : (left <= 0 && left > -120 ? "\(mt.id)-0" : nil)
            guard let key, !meetingsTold.contains(key) else { continue }
            let soon = key.hasSuffix("-10")
            if notify(Alert(kind: .meeting, block: .rappels, text: soon ? "Réunion f \(Int((left / 60).rounded(.up))) d9i9a" : "Réunion bdat",
                            detail: "\(Self.clock(mt.start)) · \(mt.title)", rappel: mt.link?.absoluteString), for: soon ? 60 : 90, sound: .waiting) {
                meetingsTold.insert(key)
            }
            return
        }
    }

    // MARK: reminders (Rappels.swift): one at a time, the first one due
    private func rappels() {
        guard alert == nil || (alert?.prio ?? 0) < 3 else { return }
        for r in Rappels.today(now) where Rappels.due(r, now: now) {
            if r.kind == .quran, !visible.contains(.quran) { continue }
            if r.kind == .defis, answeredToday == defis.count { Rappels.markDone(r.id); continue }
            if notify(alert(for: r), for: r.kind == .tahfiz ? 12 : 40) { Rappels.markShown(r) }
            return
        }
    }
    private func alert(for r: Rappel) -> Alert {
        switch r.kind {
        case .quran:
            let aya = Quran.page(nextPage).first
            return Alert(kind: .ayah, block: .quran, text: "Page \(nextPage) · \(aya?.suraName ?? "")", detail: aya?.text ?? "", rappel: r.id)
        case .adhkarSabah:
            return Alert(kind: .rappel, block: .rappels, text: r.title, detail: "Wa9thom daba, mn Fajr 7ta Dohr.", rappel: r.id)
        case .adhkarMasa:
            return Alert(kind: .rappel, block: .rappels, text: r.title, detail: "Wa9thom daba, mn l-3asr 7ta l-Maghrib.", rappel: r.id)
        case .sport:
            return Alert(kind: .rappel, block: .rappels, text: r.title, detail: "20 d9i9a: mchi, jri wla tmrin. Jism dyalek kaykhdem m3ak.", rappel: r.id)
        case .defis:
            return Alert(kind: .defis, block: .defis, text: r.title, rappel: r.id)
        case .tahfiz:
            return Alert(kind: .tahfiz, block: .rappels, text: Rappels.tahfizText(for: r), rappel: r.id)
        }
    }
    func done(_ a: Alert) {
        if let id = a.rappel { markRappel(id) }
        Store.log("done \(a.kind)")
        dismissAlert()
    }
    /// « Mn b3d »: it comes back in 45 minutes (the ones that nag) or not today (the others).
    func later(_ a: Alert) { Store.log("later \(a.kind)"); dismissAlert() }

    func markRappel(_ id: String) { Rappels.markDone(id); objectWillChange.send(); Store.log("rappel \(id) done") }
    /// The Rappels pane: the day's main reminders, then the Quran hours.
    var rappelRows: [(Rappel, String)] {
        Rappels.today(now).filter { $0.kind != .tahfiz && $0.kind != .quran }.map { r in
            (r, Rappels.isDone(r) ? "Drtha" : now < r.start ? "Mazal" : now < r.end ? "Daba" : "Fatet")
        }
    }
    /// Quran hours done / hours started so far today.
    var quranHours: (Int, Int) {
        let q = Rappels.today(now).filter { $0.kind == .quran && $0.start <= now }
        return (q.filter { Rappels.isDone($0) }.count, q.count)
    }

    // MARK: permission requests from the hook
    func showPermissions(_ pending: [PermissionAsk]) {
        if let a = alert, a.kind == .permission, let id = a.ask, !pending.contains(where: { $0.id == id }) { dismissAlert() }   // answered in the editor
        guard let next = pending.first(where: { !shownAsks.contains($0.id) }) else { return }
        let s = sessions.first { $0.sessionId == next.sessionId }
        if notify(Alert(kind: .permission, block: .sessions, text: "\(s?.name ?? "Claude") bgha \(next.tool)", detail: next.summary,
                        pid: s?.pid, ask: next.id), for: 26, sound: .waiting) { shownAsks.insert(next.id) }
    }
    func answer(_ a: Alert, allow: Bool) {
        if let id = a.ask { Permissions.answer(id, allow: allow) }
        dismissAlert()
    }

    // MARK: adhkar reading
    func openAdhkar(sabah: Bool) {
        if reader?.sabah != sabah || reader?.day != Store.day() { reader = AdhkarReader(sabah: sabah) }
        hovered = nil; openWork?.cancel(); pendingOpen = nil
        show(Alert(kind: .adhkar, block: .rappels, text: sabah ? "Adhkar s-sbah" : "Adhkar l-3chiya",
                   rappel: sabah ? "adhkar-sabah" : "adhkar-masa"), for: 300)
        Store.log("adhkar open \(sabah ? "sabah" : "masa") at \(reader?.index ?? 0)")
    }
    /// One more time said; at its count, the next one.
    func countDhikr() {
        guard var r = reader, let d = r.current else { return }
        r.counted += 1
        if r.counted >= d.count { reader = r; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.nextDhikr() } }
        else { reader = r }
    }
    func nextDhikr() {
        guard var r = reader else { return }
        r.index += 1; r.counted = 0
        if r.current == nil {
            let id = r.sabah ? "adhkar-sabah" : "adhkar-masa"
            markRappel(id); reader = nil
            show(Alert(kind: .label, block: .rappels, text: "TAQABBAL ALLAH"), for: 4)
        } else { reader = r }
    }

    // MARK: défis
    var answeredToday: Int { answers[Store.day(now)]?.count ?? 0 }
    func answer(_ d: Defi, _ yes: Bool) {
        Defis.record(d.id, yes)
        answers = Defis.answers()
        Store.log("defi \(d.id) \(yes ? "ah" : "la")")
        if answeredToday == defis.count, alert?.kind == .defis {
            if let id = alert?.rappel { Rappels.markDone(id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.alert?.kind == .defis { self?.dismissAlert() } }
        }
    }

    // MARK: tâches
    func readTaches() {
        let st = Taches.stamp()
        guard st != tachesStamp else { return }
        tachesStamp = st
        let t = Taches.all()
        if t != taches { taches = t }
    }
    func addTache(_ titre: String, projet: String) {
        let t = Taches.add(titre, projet: projet); tachesStamp = nil; readTaches(); Store.log("tache \(t.id) added")
    }
    func move(_ t: Tache, to s: Tache.Statut) { Taches.move(t, to: s); tachesStamp = nil; readTaches(); Store.log("tache \(t.id) → \(s.rawValue)") }
    /// Each project's task to do next: the one going on, else the oldest to do.
    var nextByProject: [(String, Tache?, Int)] {
        let open = taches.filter { $0.statut != .fait }
        let byProject: [String: [Tache]] = Dictionary(grouping: open, by: { $0.projet })
        var out: [(String, Tache?, Int)] = []
        for (p, ts) in byProject {
            let next: Tache? = ts.first(where: { $0.statut == .enCours }) ?? ts.first(where: { $0.statut == .aFaire })
            let blocked: Int = ts.filter({ $0.statut == .bloque }).count
            out.append((p, next, blocked))
        }
        return out.sorted { $0.0 < $1.0 }
    }
    var doneToday: Int { taches.filter { $0.statut == .fait && $0.fait == Store.day(now) }.count }
    func makeRapport() {
        let t = taches
        Task.detached {
            let text = Rapport.make(taches: t)
            await MainActor.run { self.rapport = text; Store.log("rapport \(text.count) chars") }
        }
    }

    var nextPage: Int { min(Quran.pages, pagesRead + 1) }
    var nextPrayer: (Salat.Prayer, Date) { Salat.next(after: now) }
    var today: [(Salat.Prayer, Date)] { Salat.times(for: now) }

    // MARK: the bulge to the left (timings from LiveIsland: open after 0.12 s, close 0.35 s after leaving)
    var pane: Pane? { hovered.map { .block($0) } ?? (alert != nil ? .alert : nil) }

    /// The pointer is on the rail, next to block b.
    func pointAt(_ b: Block) {
        guard !pinned else { return }   // ISLAND_SHOW: the pointer doesn't move it
        closeWork?.cancel(); closeWork = nil
        guard hovered != b else { return }
        // already open: follow the pointer at once; closed: wait a moment so passing by doesn't open it
        if pane != nil { openWork?.cancel(); pendingOpen = nil; hovered = b; return }
        guard pendingOpen != b else { return }   // scheduled once on entering, not pushed back by every move
        openWork?.cancel()
        pendingOpen = b
        let w = DispatchWorkItem { [weak self] in self?.hovered = b; self?.pendingOpen = nil }
        openWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }
    /// The pointer is inside the open bulge: keep it.
    func pointInside() {
        closeWork?.cancel(); closeWork = nil
        // an alert with buttons stays while he reads it (not the adhan: its length is the sound's)
        if let a = alert, a.kind != .adhan, !alertHeld { alertWork?.cancel(); alertHeld = true }
    }
    private var alertHeld = false
    /// The pointer left the island.
    func pointAway() {
        if alertHeld {
            alertHeld = false
            if alert != nil {
                let w = DispatchWorkItem { [weak self] in self?.dismissAlert() }
                alertWork = w
                // the adhkar wait longer: he may look away to say them
                DispatchQueue.main.asyncAfter(deadline: .now() + (alert?.kind == .adhkar ? 30 : 6), execute: w)
            }
        }
        openWork?.cancel(); openWork = nil; pendingOpen = nil
        guard hovered != nil, closeWork == nil, !pinned else { return }
        let w = DispatchWorkItem { [weak self] in self?.hovered = nil; self?.closeWork = nil }
        closeWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }

    /// The black shape for what is open now. The bulge sits on its block, inside the rail's straight
    /// part; when it is taller than the room left, the rail grows down to hold it.
    func geo(top: CGFloat, maxHeight: CGFloat) -> Geo {
        let fillet = K.fillet, joint = K.joint
        let open = pane.flatMap { sizes[$0] }
        let center = lastPane.flatMap(center(of:)) ?? railHeight / 2
        guard let open else {
            // closed: a thin sliver on the block, so opening grows out of it
            let y = max(top + fillet + joint, top + center - 17)
            return Geo(railTop: top, railH: railHeight, bulgeW: 0, bulgeH: 34, bulgeY: y)
        }
        var y = max(top + fillet + joint + 2, top + center - open.height / 2)
        y = min(y, maxHeight - open.height - fillet - joint - 10)
        let needed = y + open.height + joint + fillet + 2 - top
        return Geo(railTop: top, railH: max(railHeight, needed), bulgeW: open.width, bulgeH: open.height, bulgeY: y)
    }
    private func center(of p: Pane) -> CGFloat? {
        switch p {
        case .block(let b): centers[b]
        case .alert: alert.flatMap { centers[$0.block] } ?? lastAlertCenter
        }
    }
    private var lastAlertCenter: CGFloat?

    /// An alert with its sound. While the adhan plays nothing replaces it or talks over it
    /// (the rail still shows the sessions' state).
    @discardableResult
    func notify(_ a: Alert, for seconds: Double, sound: Sound.Kind? = nil) -> Bool {
        if let cur = alert, cur.prio > a.prio {
            // a session that finishes while another one asks: no picture, but still its sound
            if let sound, cur.kind != .adhan { Sound.play(sound) }
            Store.log("alert held back \(a.kind)")
            return false
        }
        if alert?.kind == .adhan, a.kind != .adhan, Sound.adhanPlaying { return false }
        // soft ones (Quran, adhkar, défis, tahfiz) keep 4 minutes between them
        if a.prio <= 3, let last = lastSoft, Date().timeIntervalSince(last) < 240 { return false }
        show(a, for: seconds)
        if a.prio <= 3 { lastSoft = Date() }
        if let sound { Sound.play(sound) }
        Store.log("alert \(a.kind)")
        return true
    }
    private var lastSoft: Date?
    func show(_ a: Alert, for seconds: Double) {
        alertWork?.cancel(); Sound.stop(); alertHeld = false
        alert = a
        let w = DispatchWorkItem { [weak self] in self?.dismissAlert() }
        alertWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }
    func dismissAlert() {
        alertWork?.cancel(); alertHeld = false
        if let a = alert { lastAlertCenter = centers[a.block]; if a.kind == .adhan { Sound.stopAdhan() } }
        alert = nil; Sound.stop()
    }

    /// Clicking a session opens the app it runs in (sessions inside the editor open the editor).
    func open(_ s: ClaudeSession) {
        let apps = s.entrypoint.contains("vscode")
            ? ["/Applications/Antigravity IDE.app", "/Applications/Visual Studio Code.app"]
            : ["/Applications/Utilities/Terminal.app"]
        if let path = apps.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        }
    }

    // MARK: words
    nonisolated static func clock(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d) }
    nonisolated static func left(_ from: Date, _ to: Date) -> String {
        let m = max(0, Int(ceil(to.timeIntervalSince(from) / 60)))
        return m < 60 ? "\(m)m" : "\(m / 60)h\(String(format: "%02d", m % 60))"
    }
    /// "45m", "6h20", "1j 7h": how long until a limit starts again.
    nonisolated static func span(_ from: Date, _ to: Date) -> String {
        let m = max(0, Int(ceil(to.timeIntervalSince(from) / 60)))
        return m < 60 ? "\(m)m" : m < 1440 ? "\(m / 60)h\(String(format: "%02d", m % 60))" : "\(m / 1440)j \(m % 1440 / 60)h"
    }
    nonisolated static func ago(_ d: Date, now: Date) -> String {
        let m = max(0, Int(now.timeIntervalSince(d) / 60))
        return m < 1 ? "daba" : m < 60 ? "\(m) min" : "\(m / 60) h"
    }
}

enum Sound {
    enum Kind { case done, waiting, adhan, adhanFajr }
    /// Short sounds (a session done, a question): a new one replaces the last.
    private static var current: NSSound?
    /// The adhan: only « Sekket » or its own end stops it.
    private static var adhan: NSSound?

    private static func url(_ k: Kind) -> URL? {
        if k == .adhan, let mine = Prefs.adhanFileNow { return mine }
        return Bundle.main.url(forResource: k == .adhanFajr ? "adhan-fajr" : "adhan", withExtension: "mp3", subdirectory: "Audio")
    }
    static func play(_ k: Kind) {
        // the adhan recordings are in Resources/Audio (see Resources/SOURCES.md); a system sound if one is missing
        if k == .adhan || k == .adhanFajr, let u = url(k), let s = NSSound(contentsOf: u, byReference: true) {
            adhan?.stop(); adhan = s; s.play(); return
        }
        let name = switch k { case .done: "Glass"; case .waiting: "Ping"; case .adhan, .adhanFajr: "Hero" }
        current = NSSound(named: NSSound.Name(name)); current?.play()
    }
    static func stop() { current?.stop() }
    static func stopAdhan() { adhan?.stop(); adhan = nil }
    static var adhanPlaying: Bool { adhan?.isPlaying == true }
    static func duration(_ k: Kind) -> TimeInterval? { url(k).flatMap { NSSound(contentsOf: $0, byReference: true)?.duration } }
}

import Foundation

/// The day's reminders, each a time window computed from the prayer times. One fires when "now" is
/// inside its window and it isn't done yet, so a Mac that wakes at 9 still gets the morning adhkar.
/// Done and shown states are kept on disk by day (Application Support/Island/rappels.json).
struct Rappel: Identifiable, Equatable {
    enum Kind: String { case quran, adhkarSabah, adhkarMasa, tahfiz, sport, defis }
    let id: String          // unique within the day: "quran-14", "adhkar-sabah", "tahfiz-12"…
    let kind: Kind
    let start: Date
    let end: Date
    let title: String
    /// Asked again (every 45 min, 3 times at most) until he says it's done; the others show once.
    var nags: Bool { kind == .adhkarSabah || kind == .adhkarMasa || kind == .defis || kind == .sport }
}

enum Rappels {
    static func today(_ now: Date, calendar: Calendar = .current) -> [Rappel] {
        let t = Dictionary(uniqueKeysWithValues: Salat.times(for: now))
        guard let fajr = t[.fajr], let dhuhr = t[.dhuhr], let asr = t[.asr], let maghrib = t[.maghrib], let isha = t[.isha] else { return [] }
        let day = calendar.startOfDay(for: now)
        func at(_ h: Int, _ m: Int = 0) -> Date { calendar.date(byAdding: .minute, value: h * 60 + m, to: day)! }
        let min = 60.0
        var out = [
            Rappel(id: "adhkar-sabah", kind: .adhkarSabah, start: fajr + 10 * min, end: dhuhr, title: "Adhkar s-sbah"),
            Rappel(id: "adhkar-masa", kind: .adhkarMasa, start: asr + 15 * min, end: maghrib + 30 * min, title: "Adhkar l-3chiya"),
            Rappel(id: "sport", kind: .sport, start: asr + 60 * min, end: isha + 90 * min, title: "Riyada dyal l-youm"),
            Rappel(id: "defis", kind: .defis, start: isha + 30 * min, end: at(23, 59), title: "Défis dyal l-youm"),
        ]
        // Quran: one per hour, from half an hour after Fajr to an hour after 3icha
        for h in 0..<24 {
            let s = max(at(h), fajr + 30 * min), e = Swift.min(at(h + 1), isha + 60 * min)
            if s < e { out.append(Rappel(id: "quran-\(h)", kind: .quran, start: s, end: e, title: "Waqt l-Quran")) }
        }
        // a word to keep going: every two hours from 9:30 to 21:30
        for h in stride(from: 9, through: 21, by: 2) {
            out.append(Rappel(id: "tahfiz-\(h)", kind: .tahfiz, start: at(h, 30), end: at(h + 2), title: "Tahfiz"))
        }
        // the faith-only reminders follow the onboarding choice
        if !Prefs.muslimNow { out.removeAll { [.adhkarSabah, .adhkarMasa, .quran].contains($0.kind) } }
        return out.sorted { $0.start < $1.start }
    }

    // MARK: state on disk: [day: [id: "done" | "shown:<count>:<epoch>"]]
    private static var state: [String: [String: String]] = Store.readJSON("rappels.json", as: [String: [String: String]].self) ?? [:]
    private static func save() {
        // keep two weeks
        let keep = Set((0..<14).map { Store.day(Date().addingTimeInterval(-Double($0) * 86400)) })
        state = state.filter { keep.contains($0.key) }
        Store.writeJSON("rappels.json", state)
    }
    static func isDone(_ r: Rappel, on day: String = Store.day()) -> Bool { state[day]?[r.id] == "done" }
    static func markDone(_ id: String, on day: String = Store.day()) { state[day, default: [:]][id] = "done"; save() }
    static func markShown(_ r: Rappel, on day: String = Store.day()) {
        let n = shownCount(r, on: day) + 1
        state[day, default: [:]][r.id] = "shown:\(n):\(Int(Date().timeIntervalSince1970))"; save()
    }
    static func shownCount(_ r: Rappel, on day: String = Store.day()) -> Int {
        guard let v = state[day]?[r.id], v.hasPrefix("shown:") else { return 0 }
        return Int(v.split(separator: ":")[1]) ?? 0
    }
    static func lastShown(_ r: Rappel, on day: String = Store.day()) -> Date? {
        guard let v = state[day]?[r.id], v.hasPrefix("shown:"), let s = Double(v.split(separator: ":").last ?? "") else { return nil }
        return Date(timeIntervalSince1970: s)
    }
    /// Due now: inside its window, not done, and (for the ones that nag) not shown in the last 45 min, 3 times at most.
    static func due(_ r: Rappel, now: Date) -> Bool {
        guard r.start <= now, now < r.end, !isDone(r) else { return false }
        let shown = shownCount(r)
        if !r.nags { return shown == 0 }
        guard shown < 3 else { return false }
        return lastShown(r).map { now.timeIntervalSince($0) >= 45 * 60 } ?? true
    }

    /// Words to keep going. Written for him: work, body, niyya. One per two-hour slot, turning by day.
    static let tahfiz: [String] = [
        "Kmmel chi 7aja wa7da daba, 9bel ma tbda okhra. L-focus howa l-flous.",
        "Nod t7errek 5 d9aye9: mchi, tmedd, chrob kas d lma. Jism dyalek howa l-outil lowel.",
        "Chouf b3id 20 sanya. 3inik khdamin m3ak mn sbah.",
        "Niyya: had l-khedma 3la l-flous l-7alal w 3la dar dyalek. Ajr f kol ster.",
        "Kas d lma daba. Ma tsennach 7ta t3tech.",
        "Ga3 lli bnit l-youm, ghda ghaykhdem bla bik. Hadi hiya l-9iima.",
        "Gles mzyan: dhar 9ad, l-écran f mostawa 3inik.",
        "Ila t3tlti f chi bug, bdel l-blasa 5 d9aye9. L-7all kayji mli kat7bes.",
        "Riyada l-youm: 20 d9i9a mchi wla tmrin. Kat3tik tak lli Claude ma y9derch y3tik.",
        "Sowel rask: chno l-7aja lli ila salat l-youm, nhar kamel mzyan?",
        "Sedd chi onglet ma 3ndkch bih chghol. Ras khawi, khedma n9iya.",
        "Nfes mzyan: 4 sanya dakhla, 4 khrja, 4 marrat.",
        "Kol commit sghir 7sen mn wa7ed kbir ma kaytkmmelch.",
        "Ttsel b chi wa7ed mn l-3a2ila l-youm. Khedma kat9dar tsenna 5 d9aye9.",
        "Akl khfif, ma t3mmerch 7ta tthe9el. L-3chiya kaykhssha ras fay9.",
        "L-manager kay7eb y3ref fin wselti, machi kolchi: 3 stour f l-akhir dyal n-nhar kafyin.",
        "Nod mn l-korsi. Kol sa3a, d9i9tin wa9ef.",
        "Lli bditih ghir b niyya mzyana, kaykml b baraka. Bismillah w kmmel.",
    ]
    static func tahfizText(for r: Rappel) -> String {
        let doy = Calendar.current.ordinality(of: .day, in: .year, for: r.start) ?? 0
        let slot = Int(r.id.split(separator: "-").last ?? "") ?? 0
        let pool = Prefs.muslimNow ? tahfiz : tahfiz.filter { !["Niyya", "Bismillah", "Ajr"].contains(where: $0.contains) }
        return pool[(doy * 7 + slot) % pool.count]
    }
}

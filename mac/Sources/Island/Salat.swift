import Foundation

/// Prayer times computed on the Mac, no internet: the PrayTimes.org algorithm with the Moroccan ministry's
/// settings (Fajr 19°, Isha 17°, Asr shadow factor 1). The ministry's timetable adds a few minutes of
/// precaution to some prayers; `Salat.adjust` holds them (checked against habous.gov.ma, see verify()).
enum Salat {
    struct Place { var name: String; var lat: Double; var lng: Double }
    static let rabat = Place(name: "Rabat", lat: 34.0209, lng: -6.8416)
    /// The city chosen in the onboarding (Rabat until then).
    static var here: Place {
        let d = UserDefaults.standard
        guard let n = d.string(forKey: "n.city"), let la = d.object(forKey: "n.lat") as? Double, let lo = d.object(forKey: "n.lng") as? Double else { return rabat }
        return Place(name: n, lat: la, lng: lo)
    }

    enum Prayer: String, CaseIterable { case fajr, shuruq, dhuhr, asr, maghrib, isha
        var label: String { switch self {
            case .fajr: "Fajr"; case .shuruq: "Chourouq"; case .dhuhr: "Dohr"
            case .asr: "3asr"; case .maghrib: "Maghrib"; case .isha: "3icha" } }
        /// The five prayers (the sunrise line is shown, never announced).
        var isPrayer: Bool { self != .shuruq }
    }

    /// Minutes added after the astronomical time, then rounded up to the minute: fitted on the ministry's
    /// Rabat table for 1–22 Dec 2026 (130 of 132 times exact; 3asr 10 Dec and Dohr 15 Dec 1 min off). Re-check in summer.
    static let adjust: [Prayer: Double] = [.fajr: -55/60, .shuruq: -215/60, .dhuhr: 4.5, .asr: -10/60, .maghrib: 3.5, .isha: -0.5]

    /// How each country computes: Fajr/Isha angles, or Isha a fixed time after Maghrib; Morocco keeps the ministry's offsets.
    struct Method { let name: String; let fajr: Double; let isha: Double; let ishaMinutes: Double?; let moroccan: Bool
        static let morocco = Method(name: "Maroc (Habous)", fajr: 19, isha: 17, ishaMinutes: nil, moroccan: true)
        static func `for`(_ cc: String) -> Method {
            switch cc {
            case "MA": morocco
            case "SA", "YE": Method(name: "Umm al-Qura", fajr: 18.5, isha: 0, ishaMinutes: 90, moroccan: false)
            case "QA": Method(name: "Qatar", fajr: 18, isha: 0, ishaMinutes: 90, moroccan: false)
            case "AE": Method(name: "Dubaï", fajr: 18.2, isha: 18.2, ishaMinutes: nil, moroccan: false)
            case "KW": Method(name: "Koweït", fajr: 18, isha: 17.5, ishaMinutes: nil, moroccan: false)
            case "US", "CA": Method(name: "ISNA", fajr: 15, isha: 15, ishaMinutes: nil, moroccan: false)
            case "FR": Method(name: "UOIF", fajr: 12, isha: 12, ishaMinutes: nil, moroccan: false)
            case "EG", "SD", "LY": Method(name: "Égypte", fajr: 19.5, isha: 17.5, ishaMinutes: nil, moroccan: false)
            case "TR": Method(name: "Diyanet", fajr: 18, isha: 17, ishaMinutes: nil, moroccan: false)
            case "PK", "IN", "BD", "AF": Method(name: "Karachi", fajr: 18, isha: 18, ishaMinutes: nil, moroccan: false)
            case "DZ": Method(name: "Algérie", fajr: 18, isha: 17, ishaMinutes: nil, moroccan: false)
            case "TN": Method(name: "Tunisie", fajr: 18, isha: 18, ishaMinutes: nil, moroccan: false)
            case "SG", "MY", "ID", "BN": Method(name: "MUIS / JAKIM", fajr: 20, isha: 18, ishaMinutes: nil, moroccan: false)
            default: Method(name: "Ligue islamique mondiale", fajr: 18, isha: 17, ishaMinutes: nil, moroccan: false)
            }
        }
        static var here: Method { self.for(UserDefaults.standard.string(forKey: "n.country") ?? "MA") }
    }

    static func times(for day: Date, at p: Place = here, method m: Method = Method.here, calendar: Calendar = .current, rounded: Bool = true) -> [(Prayer, Date)] {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        let tz = Double(calendar.timeZone.secondsFromGMT(for: calendar.date(from: c)! + 12 * 3600)) / 3600
        let jd = julian(c.year!, c.month!, c.day!) - p.lng / (15 * 24)

        func sun(_ t: Double) -> (decl: Double, eqt: Double) {
            let d = jd + t - 2451545.0
            let g = fixAngle(357.529 + 0.98560028 * d), q = fixAngle(280.459 + 0.98564736 * d)
            let l = fixAngle(q + 1.915 * dsin(g) + 0.020 * dsin(2 * g))
            let e = 23.439 - 0.00000036 * d
            let ra = darctan2(dcos(e) * dsin(l), dcos(l)) / 15
            return (darcsin(dsin(e) * dsin(l)), q / 15 - fixHour(ra))
        }
        func midDay(_ t: Double) -> Double { fixHour(12 - sun(t).eqt) }
        func angleTime(_ angle: Double, _ t: Double, ccw: Bool = false) -> Double {
            let decl = sun(t).decl
            let x = (-dsin(angle) - dsin(decl) * dsin(p.lat)) / (dcos(decl) * dcos(p.lat))
            let tt = darccos(max(-1, min(1, x))) / 15
            return midDay(t) + (ccw ? -tt : tt)
        }
        func asr(_ t: Double) -> Double {
            let decl = sun(t).decl
            return angleTime(-darccot(1 + dtan(abs(p.lat - decl))), t)
        }
        // one refinement pass from rough guesses, as PrayTimes does
        let g: [Double] = [5, 6, 12, 13, 18, 18].map { $0 / 24 }
        var h: [Double] = [
            angleTime(m.fajr, g[0], ccw: true), angleTime(0.833, g[1], ccw: true), midDay(g[2]),
            asr(g[3]), angleTime(0.833, g[4]), angleTime(m.isha, g[5]),
        ]
        if let mins = m.ishaMinutes { h[5] = h[4] + mins / 60 }
        h = h.map { $0 + tz - p.lng / 15 }
        let start = calendar.date(from: c)!
        return zip(Prayer.allCases, h).map { pr, hour in
            let extra = m.moroccan ? (adjust[pr] ?? 0) : (pr == .dhuhr || pr == .maghrib ? 1 : 0)
            let secs = (hour * 60 + extra) * 60
            return (pr, start.addingTimeInterval(rounded ? ceil(secs / 60) * 60 : secs))
        }
    }

    /// The next prayer from `now` (tomorrow's Fajr after Isha).
    static func next(after now: Date = Date()) -> (Prayer, Date) {
        let today = times(for: now).filter { $0.0.isPrayer }
        if let n = today.first(where: { $0.1 > now }) { return n }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        return times(for: tomorrow).first { $0.0 == .fajr }!
    }

    // MARK: maths in degrees
    static func julian(_ y: Int, _ m: Int, _ d: Int) -> Double {
        var y = y, m = m
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(Double(y) / 100), b = 2 - a + floor(a / 4)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(d) + b - 1524.5
    }
    static func dsin(_ d: Double) -> Double { sin(d * .pi / 180) }
    static func dcos(_ d: Double) -> Double { cos(d * .pi / 180) }
    static func dtan(_ d: Double) -> Double { tan(d * .pi / 180) }
    static func darcsin(_ x: Double) -> Double { asin(x) * 180 / .pi }
    static func darccos(_ x: Double) -> Double { acos(x) * 180 / .pi }
    static func darctan2(_ y: Double, _ x: Double) -> Double { atan2(y, x) * 180 / .pi }
    static func darccot(_ x: Double) -> Double { atan(1 / x) * 180 / .pi }
    static func fixAngle(_ a: Double) -> Double { let r = a.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }
    static func fixHour(_ a: Double) -> Double { let r = a.truncatingRemainder(dividingBy: 24); return r < 0 ? r + 24 : r }
}

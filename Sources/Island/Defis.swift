import Foundation

/// The day's challenges: he answers « Ah » or « La » for each, and the island keeps the history.
/// The list is a file he can edit (Application Support/Island/defis.json); the answers are an
/// append-only log (defis-log.jsonl), the last answer of a day counting, so he can correct one.
/// Private: never in the manager's report.
struct Defi: Codable, Identifiable, Equatable {
    let id: String
    var text: String
    /// true for the one he asked for himself; the others are proposals he can remove.
    var sienne: Bool = false
}

struct DefiAnswer: Codable {
    let day: String
    let id: String
    let answer: Bool
    let at: Date
}

enum Defis {
    static let defaults: [Defi] = [
        Defi(id: "kdeb", text: "Ma kdebtch l-youm", sienne: true),
        Defi(id: "salat", text: "Salit l-5 f wa9thom"),
        Defi(id: "quran", text: "9rit chi page mn l-Quran"),
        Defi(id: "riyada", text: "Drt riyada (20 d9i9a)"),
        Defi(id: "ghiba", text: "Ma tkellemtch 3la chi wa7ed mn wrah"),
        Defi(id: "tache", text: "Kmmelt tâche mohimma"),
    ]

    /// His list; written out on first use so he can edit it.
    static func list() -> [Defi] {
        if let l = Store.readJSON("defis.json", as: [Defi].self), !l.isEmpty { return l }
        Store.writeJSON("defis.json", defaults)
        return defaults
    }

    /// day → id → answer (the last one given that day).
    static func answers() -> [String: [String: Bool]] {
        guard let text = try? String(contentsOf: Store.dir.appendingPathComponent("defis-log.jsonl"), encoding: .utf8) else { return [:] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        var out: [String: [String: Bool]] = [:]
        for line in text.split(separator: "\n") {
            guard let a = try? d.decode(DefiAnswer.self, from: Data(line.utf8)) else { continue }
            out[a.day, default: [:]][a.id] = a.answer
        }
        return out
    }

    static func record(_ id: String, _ answer: Bool, day: String = Store.day()) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        guard let data = try? e.encode(DefiAnswer(day: day, id: id, answer: answer, at: Date())) else { return }
        Store.append("defis-log.jsonl", line: String(decoding: data, as: UTF8.self))
    }

    /// Days in a row answered « Ah », counting back from today (or yesterday, if today isn't answered yet).
    static func streak(_ id: String, in answers: [String: [String: Bool]], now: Date = Date()) -> Int {
        var n = 0
        var day = now
        if answers[Store.day(day)]?[id] == nil { day = day.addingTimeInterval(-86400) }
        while answers[Store.day(day)]?[id] == true { n += 1; day = day.addingTimeInterval(-86400) }
        return n
    }

    /// The last 7 days, oldest first: true, false, or nil when not answered.
    static func week(_ id: String, in answers: [String: [String: Bool]], now: Date = Date()) -> [Bool?] {
        (0..<7).reversed().map { answers[Store.day(now.addingTimeInterval(-Double($0) * 86400))]?[id] }
    }
}

import AppKit
import SwiftUI

/// What each AI does on this Mac: Claude (claude-swap + live sessions, already in Model), Codex (its own session
/// files in ~/.codex/sessions carry the weekly limit and what each session works on), Google Antigravity and
/// Cursor (running or not, last activity). Read from local files only; nothing is sent anywhere.
@MainActor
final class AIWatch: ObservableObject {
    static let shared = AIWatch()

    struct CodexLimit: Equatable { var pct: Double; var windowMin: Int; var resetsAt: Date?; var plan: String }
    struct Run: Identifiable, Equatable {
        var id: String          // file path
        var tool: String        // "Codex"
        var project: String     // folder name
        var title: String       // the first thing asked
        var last: Date
        var live: Bool { Date().timeIntervalSince(last) < 120 }
    }
    @Published var codexWeek: CodexLimit?
    @Published var codexFive: CodexLimit?
    @Published var codexRuns: [Run] = []
    /// A Codex session that just stopped writing (shown at the notch for a few seconds).
    @Published var finished: Run?
    private var wasLive: Set<String> = []
    private var started = false
    /// Sessions per day, oldest first (7 days), per tool.
    @Published var week: [String: [Int]] = [:]
    @Published var antigravityOn = false
    @Published var antigravityLast: Date?
    @Published var cursorInstalled = false
    @Published var cursorOn = false
    private var timer: Timer?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in onMain { self?.refresh() } }
    }

    func refresh() {
        guard Prefs.aiOn else {
            codexWeek = nil; codexFive = nil; codexRuns = []; week = [:]; antigravityOn = false; cursorOn = false
            return
        }
        Task.detached(priority: .utility) {
            let r = Self.scan()
            await MainActor.run {
                self.codexWeek = r.week; self.codexFive = r.five; self.codexRuns = r.runs; self.week = r.days
                let live = Set(r.runs.filter(\.live).map(\.id))
                if self.started, let done = r.runs.first(where: { self.wasLive.contains($0.id) && !live.contains($0.id) }) {
                    self.finished = done
                    NSSound(named: "Glass")?.play()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 7) { if self.finished == done { self.finished = nil } }
                }
                self.wasLive = live; self.started = true
                self.antigravityOn = r.agOn; self.antigravityLast = r.agLast
                self.cursorInstalled = r.cursorInstalled; self.cursorOn = r.cursorOn
            }
        }
    }

    struct Scan: Sendable {
        var week: CodexLimit?; var five: CodexLimit?; var runs: [Run] = []; var days: [String: [Int]] = [:]
        var agOn = false; var agLast: Date?; var cursorInstalled = false; var cursorOn = false
    }

    nonisolated static func scan() -> Scan {
        var s = Scan()
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        // Codex: one folder per day, one file per session.
        var codexFiles: [(URL, Date)] = []
        var codexDays = Array(repeating: 0, count: 7)
        for back in 0..<7 {
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            let c = cal.dateComponents([.year, .month, .day], from: d)
            let dir = home.appendingPathComponent(String(format: ".codex/sessions/%04d/%02d/%02d", c.year!, c.month!, c.day!))
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let js = files.filter { $0.pathExtension == "jsonl" }
            codexDays[6 - back] = js.count
            for f in js { codexFiles.append((f, (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)) }
        }
        s.days["Codex"] = codexDays
        codexFiles.sort { $0.1 > $1.1 }
        // limits: the newest file that has them
        for (f, _) in codexFiles.prefix(25) {
            guard let tail = readTail(f, 400_000), let r = tail.range(of: "\"rate_limits\":", options: .backwards) else { continue }
            let obj = balanced(String(tail[r.upperBound...]))
            if let d = obj.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                let plan = j["plan_type"] as? String ?? ""
                func lim(_ k: String) -> CodexLimit? {
                    guard let w = j[k] as? [String: Any], let p = w["used_percent"] as? Double else { return nil }
                    let mins = w["window_minutes"] as? Int ?? 0
                    return CodexLimit(pct: p, windowMin: mins, resetsAt: (w["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) }, plan: plan)
                }
                for l in [lim("primary"), lim("secondary")].compactMap({ $0 }) {
                    if l.windowMin >= 1440 { s.week = l } else { s.five = l }
                }
                break
            }
        }
        // sessions of the last hour: which folder, what was asked
        for (f, m) in codexFiles where Date().timeIntervalSince(m) < 3600 {
            guard let head = readHead(f, 300_000) else { continue }
            let cwd = match(head, #""cwd":"([^"]+)""#) ?? ""
            var title = ""
            for t in matches(head, #""type":"input_text","text":"((?:[^"\\]|\\.){1,400})"#) where !t.hasPrefix("<") && !t.hasPrefix("#") {
                title = t.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\\"", with: "\""); break
            }
            s.runs.append(Run(id: f.path, tool: "Codex", project: URL(fileURLWithPath: cwd).lastPathComponent, title: title, last: m))
        }
        // Claude Code: session files touched per day
        var claudeDays = Array(repeating: 0, count: 7)
        let proj = home.appendingPathComponent(".claude/projects")
        for dir in (try? fm.contentsOfDirectory(at: proj, includingPropertiesForKeys: nil)) ?? [] {
            for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where f.pathExtension == "jsonl" {
                guard let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
                let days = cal.dateComponents([.day], from: cal.startOfDay(for: m), to: today).day ?? 99
                if days >= 0 && days < 7 { claudeDays[6 - days] += 1 }
            }
        }
        s.days["Claude"] = claudeDays
        // Google Antigravity
        let running = NSWorkspace.shared.runningApplications
        s.agOn = running.contains { ($0.localizedName ?? "").localizedCaseInsensitiveContains("Antigravity") }
        let brain = home.appendingPathComponent(".gemini/antigravity/brain")
        var agDays = Array(repeating: 0, count: 7)
        for f in (try? fm.contentsOfDirectory(at: brain, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            guard let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            if s.agLast == nil || m > s.agLast! { s.agLast = m }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: m), to: today).day ?? 99
            if days >= 0 && days < 7 { agDays[6 - days] += 1 }
        }
        s.days["Google"] = agDays
        // Cursor
        s.cursorInstalled = fm.fileExists(atPath: "/Applications/Cursor.app") || fm.fileExists(atPath: home.appendingPathComponent(".cursor").path)
        s.cursorOn = running.contains { $0.bundleIdentifier == "com.todesktop.230313mzl4w4u92" || ($0.localizedName ?? "") == "Cursor" }
        s.days["Cursor"] = Array(repeating: 0, count: 7)
        return s
    }

    nonisolated static func readTail(_ u: URL, _ n: Int) -> String? {
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > UInt64(n) ? size - UInt64(n) : 0)
        return (try? h.readToEnd()).flatMap { String(decoding: $0, as: UTF8.self) }
    }
    nonisolated static func readHead(_ u: URL, _ n: Int) -> String? {
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? h.close() }
        return (try? h.read(upToCount: n)).flatMap { String(decoding: $0, as: UTF8.self) }
    }
    /// The JSON object at the start of s (counts braces, skips strings).
    nonisolated static func balanced(_ s: String) -> String {
        var depth = 0, inStr = false, esc = false, out = ""
        for ch in s {
            out.append(ch)
            if inStr { if esc { esc = false } else if ch == "\\" { esc = true } else if ch == "\"" { inStr = false }; continue }
            if ch == "\"" { inStr = true } else if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1; if depth == 0 { break } }
        }
        return out
    }
    nonisolated static func match(_ s: String, _ p: String) -> String? { matches(s, p).first }
    nonisolated static func matches(_ s: String, _ p: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: p) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range(at: 1), in: s).map { String(s[$0]) } }
    }
}

// MARK: - the « IA » tab

struct AITab: View {
    @ObservedObject var m: Model
    @ObservedObject var w = AIWatch.shared
    @ObservedObject var p = Prefs.shared
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let codex = Color(red: 0.36, green: 0.62, blue: 1.0)
    static let google = Color(red: 0.27, green: 0.76, blue: 0.5)
    static let cursor = Color(white: 0.75)

    var body: some View {
        VStack(spacing: 12) {
            CopilotStart()
            HStack(spacing: 10) {
                let a = m.active
                tool("Claude", Self.claude, week: a?.sevenDay?.pct, five: a?.fiveHour?.pct, resets: a?.sevenDay?.resetsAt,
                     line: "\(m.sessions.filter { if case .working = $0.state { true } else { false } }.count) \(L.t("working")) · \(m.sessions.count) sessions")
                tool("Codex", Self.codex, week: w.codexWeek?.pct, five: w.codexFive?.pct, resets: w.codexWeek?.resetsAt,
                     line: "\(w.codexRuns.filter(\.live).count) \(L.t("working"))\(w.codexWeek.map { " · " + $0.plan } ?? "")")
                tool("Google", Self.google, week: nil, five: nil, resets: nil,
                     line: w.antigravityOn ? "Antigravity \(L.t("open"))" : (w.antigravityLast.map { "\(L.t("lastSeen")) \(Model.ago($0, now: m.now))" } ?? "—"))
                tool("Cursor", Self.cursor, week: nil, five: nil, resets: nil,
                     line: w.cursorInstalled ? (w.cursorOn ? L.t("open") : L.t("closed")) : L.t("notInstalled"))
            }
            .frame(height: 150 * p.scale)
            HStack(alignment: .top, spacing: 12) {
                Card(pad: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(L.t("whatNow")).font(Fonts.t(15, .semibold)); Spacer()
                            Chip(label: L.t("board"), icon: "rectangle.split.3x1.fill") { m.openBoard?() } }
                        Scroller() {
                            VStack(spacing: 6) {
                                ForEach(m.sessions) { s in runRow("Claude", Self.claude, s.name, s.title, state(s), hot: { if case .working = s.state { true } else { false } }()) { m.open(s) } }
                                ForEach(w.codexRuns) { r in runRow("Codex", Self.codex, r.project, r.title, r.live ? L.t("working") : Model.ago(r.last, now: m.now), hot: r.live) {} }
                                if m.sessions.isEmpty && w.codexRuns.isEmpty { Text(L.t("noSessions")).font(Fonts.t(13)).foregroundStyle(p.muted).padding(.top, 20) }
                            }
                        }
                    }
                }
                Card(pad: 14) { weekChart }.frame(width: 330 * p.scale)
            }
            .frame(height: 280 * p.scale)
        }
    }

    func state(_ s: ClaudeSession) -> String {
        switch s.state {
        case .working: L.t("working")
        case .done: "\(L.t("done")) · \(Model.ago(s.since, now: m.now))"
        case .waiting(let x): "⏳ \(x)"
        case .asks(let q): "? \(q)"
        }
    }

    func tool(_ name: String, _ c: Color, week: Double?, five: Double?, resets: Date?, line: String) -> some View {
        Card(pad: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) { Circle().fill(c).frame(width: 9, height: 9); Text(name).font(Fonts.t(15, .semibold)); Spacer()
                    if let five { Text("5h \(Int(five)) %").font(Fonts.n(11)).foregroundStyle(p.muted) } }
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(week.map { "\(Int($0))" } ?? "—").font(Fonts.n(34)).foregroundStyle(week.map { $0 >= 80 ? K.amber : p.text } ?? p.muted)
                    if week != nil { Text("% \(L.t("thisWeek"))").font(Fonts.t(12)).foregroundStyle(p.muted) }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.card2)
                        Capsule().fill(c).frame(width: g.size.width * CGFloat(min(1, (week ?? 0) / 100)))
                    }
                }.frame(height: 6)
                Text(resets.map { "\(L.t("resets")) \(Model.left(m.now, $0))" } ?? line).font(Fonts.t(11.5)).foregroundStyle(p.muted).lineLimit(1)
                if resets != nil { Text(line).font(Fonts.t(11.5)).foregroundStyle(p.muted).lineLimit(1) }
            }
        }
    }

    func runRow(_ tool: String, _ c: Color, _ project: String, _ title: String, _ state: String, hot: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                Circle().fill(hot ? c : p.muted.opacity(0.5)).frame(width: 8, height: 8).overlay(Circle().stroke(c.opacity(0.3), lineWidth: hot ? 6 : 0))
                Text(tool).font(Fonts.t(11, .semibold)).foregroundStyle(c).frame(width: 46, alignment: .leading)
                Text(project).font(Fonts.t(13.5, .semibold)).lineLimit(1).frame(width: 130, alignment: .leading)
                Text(title).font(Fonts.t(12.5)).foregroundStyle(p.muted).lineLimit(1)
                Spacer(minLength: 6)
                Text(state).font(Fonts.t(12, .medium)).foregroundStyle(hot ? c : p.muted).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(hot ? c.opacity(0.1) : p.card2.opacity(0.5)))
        }.buttonStyle(.island)
    }

    var weekChart: some View {
        let tools: [(String, Color)] = [("Claude", Self.claude), ("Codex", Self.codex), ("Google", Self.google), ("Cursor", Self.cursor)]
        let totals = (0..<7).map { i in tools.reduce(0) { $0 + (w.week[$1.0]?[i] ?? 0) } }
        let top = max(1, totals.max() ?? 1)
        let f = DateFormatter(); f.dateFormat = "EEEEE"; f.locale = Locale(identifier: p.lang == .en ? "en" : "fr")
        return VStack(alignment: .leading, spacing: 10) {
            HStack { Text(L.t("week7")).font(Fonts.t(15, .semibold)); Spacer(); Text("\(totals.reduce(0, +)) sessions").font(Fonts.n(12)).foregroundStyle(p.muted) }
            HStack(alignment: .bottom, spacing: 9) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 5) {
                        Text("\(totals[i])").font(Fonts.n(10)).foregroundStyle(p.muted)
                        VStack(spacing: 2) {
                            ForEach(tools, id: \.0) { t in
                                let v = w.week[t.0]?[i] ?? 0
                                if v > 0 { RoundedRectangle(cornerRadius: 3).fill(t.1).frame(height: max(3, CGFloat(v) / CGFloat(top) * 150)) }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        Text(f.string(from: Calendar.current.date(byAdding: .day, value: i - 6, to: Date())!).uppercased()).font(Fonts.t(10.5, .semibold)).foregroundStyle(i == 6 ? p.text : p.muted)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            HStack(spacing: 10) { ForEach(tools, id: \.0) { t in HStack(spacing: 4) { Circle().fill(t.1).frame(width: 7, height: 7); Text(t.0).font(Fonts.t(11)).foregroundStyle(p.muted) } } }
        }
    }
}

import Foundation
import Darwin

/// One running Claude Code session, read from ~/.claude/sessions/<pid>.json.
/// That folder is Claude Code's own (not a public format): the reader keeps only the fields it knows
/// and skips anything it cannot read, so a format change hides a session instead of crashing.
struct ClaudeSession: Identifiable, Equatable {
    /// waiting = Claude Code waits for a permission; asks = the turn ended on a question to him.
    enum State: Equatable { case working, done, waiting(String), asks(String) }
    var id: Int { pid }
    let pid: Int
    let name: String
    let cwd: String
    let entrypoint: String
    let state: State
    let since: Date
    /// What it is about: Claude's own title for the conversation, else his last message.
    var title: String = ""
    var sessionId: String = ""

    /// Chip text on the rail: "store-5b" → "5B", "kits" → "KI".
    var chip: String {
        if let dash = name.lastIndex(of: "-"), name.index(after: dash) < name.endIndex {
            return String(name[name.index(after: dash)...].prefix(3)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
    var folder: String { (cwd as NSString).lastPathComponent }
}

enum SessionReader {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")

    static func read() -> [ClaudeSession] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = o["pid"] as? Int, alive(pid) else { return nil }
            // Claude Code writes busy, shell, idle or waiting (+ waitingFor) in this file;
            // the transcript says what it waits on, and whether a finished turn asked him something.
            let status = (o["status"] as? String) ?? "?"
            let tail = (o["sessionId"] as? String).map(Transcript.tail) ?? Transcript.Tail()
            let state: ClaudeSession.State = switch status {
                case "busy", "shell": .working
                case "idle": tail.question.map { .asks($0) } ?? .done
                default: .waiting(tail.request ?? (o["waitingFor"] as? String) ?? status)
            }
            let ms = (o["statusUpdatedAt"] as? Double) ?? (o["updatedAt"] as? Double) ?? 0
            return ClaudeSession(pid: pid, name: (o["name"] as? String) ?? "session \(pid)",
                                 cwd: (o["cwd"] as? String) ?? "", entrypoint: (o["entrypoint"] as? String) ?? "",
                                 state: state, since: Date(timeIntervalSince1970: ms / 1000),
                                 title: tail.title, sessionId: (o["sessionId"] as? String) ?? "")
        }.filter { !$0.cwd.hasPrefix(Store.dir.path) }   // the summaries « Hder » asks Claude for
         .sorted { $0.name < $1.name }
    }

    /// A file can outlive its session: keep only pids that still run.
    static func alive(_ pid: Int) -> Bool { kill(pid_t(pid), 0) == 0 || errno == EPERM }
}

/// Reads the end of a session's transcript (~/.claude/projects/*/<sessionId>.jsonl): what it is about,
/// what it waits on, and whether its last answer ended on a question. Only the last 256 KB, and only
/// again when the file grew. (The question rule is LiveIsland's: the last line of the last text ends with ?.)
enum Transcript {
    struct Tail: Equatable {
        /// His last message, else Claude's own title (titles are set early and go stale).
        var title = ""
        /// The tool waiting for his OK: "Bash: npm test".
        var request: String?
        /// The question the finished turn ended on.
        var question: String?
    }

    private static var cache: [String: (size: Int, tail: Tail)] = [:]
    private static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")

    private static var paths: [String: String] = [:]
    static func tail(_ sessionId: String) -> Tail {
        let fm = FileManager.default
        if let p = paths[sessionId], !fm.fileExists(atPath: p) { paths[sessionId] = nil }
        if paths[sessionId] == nil, let dirs = try? fm.contentsOfDirectory(atPath: root.path) {
            paths[sessionId] = dirs.lazy.map({ root.appendingPathComponent($0).appendingPathComponent(sessionId + ".jsonl").path }).first(where: { fm.fileExists(atPath: $0) })
        }
        guard let path = paths[sessionId],
              let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? Int else { return Tail() }
        if let c = cache[path], c.size == size { return c.tail }
        guard let h = FileHandle(forReadingAtPath: path) else { return Tail() }
        defer { try? h.close() }
        let take = min(size, 256 * 1024)
        try? h.seek(toOffset: UInt64(size - take))
        let text = String(decoding: h.readDataToEndOfFile(), as: UTF8.self)

        var ai = "", prompt = ""
        var lastAssistant: Substring?   // nil again once a tool result or a new message follows it
        for line in text.split(separator: "\n") {
            if line.contains("\"type\":\"ai-title\"") || line.contains("\"type\":\"last-prompt\"") {
                guard let o = object(line) else { continue }
                if let t = o["aiTitle"] as? String { ai = t }
                if let t = o["lastPrompt"] as? String { prompt = t }
                continue
            }
            // subagents write in the same file; their turns are not the session's
            if line.contains("\"isSidechain\":true") || line.contains("\"isMeta\":true") { continue }
            if line.contains("\"type\":\"assistant\"") { lastAssistant = line }
            else if line.contains("\"type\":\"user\"") { lastAssistant = nil }
        }
        var tail = Tail(title: (prompt.isEmpty ? ai : prompt).replacingOccurrences(of: "\n", with: " "))
        if let line = lastAssistant, let o = object(line),
           let blocks = (o["message"] as? [String: Any])?["content"] as? [[String: Any]], let last = blocks.last {
            switch last["type"] as? String {
            case "tool_use": tail.request = request(last)
            case "text": tail.question = question(last["text"] as? String ?? "")
            default: break
            }
        }
        cache[path] = (size, tail)
        return tail
    }

    private static func object(_ line: Substring) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
    }

    /// "Bash: run the tests", or the question of AskUserQuestion.
    private static func request(_ use: [String: Any]) -> String? {
        guard let name = use["name"] as? String else { return nil }
        let input = use["input"] as? [String: Any] ?? [:]
        if name == "AskUserQuestion", let q = (input["questions"] as? [[String: Any]])?.first?["question"] as? String { return q }
        let what = ["description", "command", "file_path", "url", "query", "prompt"].lazy.compactMap { input[$0] as? String }.first
        return what.map { "\(name): \($0)" } ?? name
    }

    /// The last line of the answer, when it asks something (? or the Arabic ؟).
    private static func question(_ text: String) -> String? {
        guard let last = text.split(whereSeparator: \.isNewline).last?
            .trimmingCharacters(in: CharacterSet(charactersIn: " *_>`")) else { return nil }
        return last.hasSuffix("?") || last.hasSuffix("؟") ? last : nil
    }
}

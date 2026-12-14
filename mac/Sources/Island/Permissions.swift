import Foundation

/// « Jaweb Claude mn l-Island ». The PermissionRequest hook (scripts/hook-permission.sh) writes each
/// request to Application Support/Island/permissions/<id>.json and waits up to 25 s for <id>.answer
/// (« allow » or « deny »). No answer, or the switch off: the hook says nothing and Claude Code's own
/// dialog decides, as before. The switch is the file « answer-from-island ».
struct PermissionAsk: Identifiable, Equatable {
    let id: String
    let sessionId: String
    let tool: String
    let summary: String
    let at: Date
}

enum Permissions {
    static let dir = Store.dir.appendingPathComponent("permissions")
    static let flag = Store.dir.appendingPathComponent("answer-from-island")

    static var on: Bool { FileManager.default.fileExists(atPath: flag.path) }
    static func set(_ on: Bool) {
        if on { try? Data().write(to: flag) } else { try? FileManager.default.removeItem(at: flag) }
        Store.log("answer-from-island \(on ? "on" : "off")")
    }

    /// Requests still waiting (younger than 30 s, no answer yet).
    static func pending() -> [PermissionAsk] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url -> PermissionAsk? in
            let id = url.deletingPathExtension().lastPathComponent
            guard !FileManager.default.fileExists(atPath: dir.appendingPathComponent(id + ".answer").path),
                  let at = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  Date().timeIntervalSince(at) < 30,
                  let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let tool = o["tool_name"] as? String ?? "?"
            let input = o["tool_input"] as? [String: Any] ?? [:]
            let summary = (input["command"] ?? input["file_path"] ?? input["url"] ?? input["description"]).map { "\($0)" }
                ?? String(describing: input).prefix(200).description
            return PermissionAsk(id: id, sessionId: o["session_id"] as? String ?? "", tool: tool, summary: summary, at: at)
        }.sorted { $0.at < $1.at }
    }

    static func answer(_ id: String, allow: Bool) {
        try? (allow ? "allow" : "deny").write(to: dir.appendingPathComponent(id + ".answer"), atomically: true, encoding: .utf8)
        Store.log("permission \(id) \(allow ? "allow" : "deny")")
    }
}

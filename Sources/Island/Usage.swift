import AppKit

/// Claude usage and accounts, through claude-swap (`cswap`, installed with `uv tool install claude-swap`).
/// claude-swap holds the logins and asks Anthropic for each account's limits; the island only runs
/// it and reads its JSON (the way LiveIsland does, github.com/charonova/LiveIsland).
struct LimitWindow: Equatable {
    var pct: Double
    var resetsAt: Date?
}

struct ClaudeAccount: Identifiable, Equatable {
    var number: Int
    var email: String
    var alias: String?
    var active: Bool
    var status: String          // "ok", "relogin_required", "token_expired"…
    var error: String?
    var fiveHour: LimitWindow?
    var sevenDay: LimitWindow?
    var id: Int { number }
    var name: String { alias ?? email.components(separatedBy: "@").first ?? email }
    var needsLogin: Bool { status == "relogin_required" || status == "token_expired" }
    /// The limit that runs out first: the higher of the two.
    var worst: LimitWindow? { [fiveHour, sevenDay].compactMap { $0 }.max { $0.pct < $1.pct } }
}

enum ClaudeSwap {
    static var path: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/cswap", "/opt/homebrew/bin/cswap", "/usr/local/bin/cswap"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `cswap list --json`, off the main thread. nil when claude-swap is missing or says nothing readable.
    static func accounts() async -> [ClaudeAccount]? {
        guard let out = await run(["list", "--json"]) else { return nil }
        return parse(out)
    }

    /// `cswap switch <n>`: Claude Code's next session uses that account.
    @discardableResult
    static func switchTo(_ number: Int) async -> Bool { await run(["switch", String(number)]) != nil }

    static func parse(_ data: Data) -> [ClaudeAccount]? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = o["accounts"] as? [[String: Any]] else { return nil }
        return rows.compactMap { r in
            guard let n = r["number"] as? Int, let email = r["email"] as? String else { return nil }
            let usage = r["usage"] as? [String: Any]
            func window(_ v: Any?) -> LimitWindow? {
                guard let v = v as? [String: Any], let pct = (v["pct"] as? NSNumber)?.doubleValue else { return nil }
                return LimitWindow(pct: pct, resetsAt: (v["resetsAt"] as? String).flatMap(ISO8601DateFormatter.flexible))
            }
            return ClaudeAccount(number: n, email: email,
                                 alias: (r["alias"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                 active: r["active"] as? Bool ?? false,
                                 status: r["usageStatus"] as? String ?? "unavailable",
                                 error: r["usageError"] as? String,
                                 fiveHour: window(usage?["fiveHour"]), sevenDay: window(usage?["sevenDay"]))
        }
    }

    private static func run(_ args: [String]) async -> Data? {
        guard let path else { return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<Data?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { c.resume(returning: nil); return }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                c.resume(returning: p.terminationStatus == 0 ? data : nil)
            }
        }
    }

    /// Signing in goes through the browser and needs a terminal: a small .command file opens one
    /// (no Automation permission needed). `number` signs in again as that stored account.
    static func openLoginInTerminal(_ number: Int? = nil) {
        guard let path else { return }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Island")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("cswap-login.command")
        let script = "#!/bin/zsh\n\(path) login\(number.map { " \($0)" } ?? "")\necho\necho 'Sala. T9der tsedd had l-fenêtre.'\n"
        guard (try? script.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }
}

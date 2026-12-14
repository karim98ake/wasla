import Foundation

/// The Darija transcriber: scripts/darija/serve.py (whisper-large-v3-turbo + the anaszil Darija LoRA)
/// in its own Python, started when « Hder » starts and stopped 5 minutes after the last use (it holds
/// about 3 GB). Until it is loaded (~20 s) pieces stay with whisper alone.
final class Darija: @unchecked Sendable {
    static let shared = Darija()
    static let dir = Store.dir.appendingPathComponent("darija")
    static var python: String { dir.appendingPathComponent("venv/bin/python").path }
    static var baseModel: Bool {
        let snaps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub/models--openai--whisper-large-v3-turbo/snapshots")
        return ((try? FileManager.default.contentsOfDirectory(atPath: snaps.path)) ?? [])
            .contains { FileManager.default.fileExists(atPath: snaps.appendingPathComponent($0).appendingPathComponent("model.safetensors").path) }
    }
    static var installed: Bool { FileManager.default.isExecutableFile(atPath: python) && baseModel }
    /// He can turn it off (then whisper alone, as before).
    static var wanted: Bool {
        get { UserDefaults.standard.object(forKey: "darija") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "darija") }
    }

    private let q = DispatchQueue(label: "darija")
    private var proc: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var lastUse = Date()
    private(set) var ready = false
    private var starting = false

    /// Load it in the background (called when a recording starts).
    func warm() {
        guard Self.installed, Self.wanted else { return }
        q.async { self.start() }
    }

    /// Text of one piece and the model's mean confidence (0…1), or nil when it isn't loaded (yet) or fails.
    /// Blocking; called from Hder's queue.
    func transcribe(_ wav: URL) -> (text: String, p: Double)? {
        guard Self.installed, Self.wanted else { return nil }
        return q.sync { () -> (text: String, p: Double)? in
            guard ready, let input else { if !starting { q.async { self.start() } }; return nil }
            lastUse = Date()
            input.write(Data((wav.path + "\n").utf8))
            // one answer per question, in order
            guard let line = readLine(timeout: 90), let d = line.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { stopNow(); return nil }
            if let e = o["error"] as? String { Store.log("darija error \(e.prefix(160))"); return nil }
            guard let t = (o["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            return (t, o["p"] as? Double ?? 1)
        }
    }

    /// Stop it now (he turned it off).
    func stop() { q.async { self.stopNow() } }

    /// Stop it once nobody has used it for 5 minutes.
    func release() {
        q.asyncAfter(deadline: .now() + 300) {
            if Date().timeIntervalSince(self.lastUse) >= 290 { self.stopNow() }
        }
    }

    // MARK: on q
    private func start() {
        guard proc == nil, !starting else { return }
        guard let script = Bundle.main.url(forResource: "serve", withExtension: "py", subdirectory: "Darija")
                ?? Optional(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/Karim/island/scripts/darija/serve.py")),
              FileManager.default.fileExists(atPath: script.path) else { return }
        starting = true
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: Self.python)
        p.arguments = ["-u", script.path]
        var env = ProcessInfo.processInfo.environment
        env["HF_HUB_OFFLINE"] = "1"; env["TRANSFORMERS_OFFLINE"] = "1"; env["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        p.environment = env
        p.standardInput = i; p.standardOutput = o
        let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Island-darija.log")
        if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); p.standardError = h }
        let t0 = Date()
        do { try p.run() } catch { starting = false; Store.log("darija failed to start: \(error.localizedDescription)"); return }
        proc = p; input = i.fileHandleForWriting; output = o.fileHandleForReading; buffer = Data()
        if let l = readLine(timeout: 240), l.contains("\"ready\"") {
            ready = true; lastUse = Date()
            Store.log(String(format: "darija ready in %.0f s %@", Date().timeIntervalSince(t0), l))
        } else {
            Store.log("darija did not load (see Island-darija.log)"); stopNow()
        }
        starting = false
    }

    private func stopNow() {
        if let p = proc, p.isRunning { p.terminate() }
        proc = nil; input = nil; output = nil; ready = false; buffer = Data()
        Store.log("darija stopped")
    }

    private func readLine(timeout: Double) -> String? {
        guard let output, let p = proc else { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        defer { killer.cancel() }
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...nl)
                if line.hasPrefix("{") { return line } else { continue }   // a library's own print: skip it
            }
            let d = output.availableData
            if d.isEmpty { return nil }   // ended
            buffer.append(d)
        }
    }
}

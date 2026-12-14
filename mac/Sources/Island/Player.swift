// Adapted from LiveIsland (github.com/charonova/LiveIsland), MIT, © 2026 Aissam Irhir:
// NowPlaying and NowPlayingProvider. See ThirdParty/LiveIsland-LICENSE.txt.
import AppKit

/// What's playing, from the media adapter's stream (one JSON object per line).
struct NowPlaying: Equatable {
    var title: String
    var artist = ""
    var album = ""
    var bundleIdentifier: String?
    var duration: Double?
    /// Position when `timestamp` was taken.
    var elapsed: Double?
    var timestamp: Date?
    var playbackRate: Double = 1
    var isPlaying = false
    var artwork: Data?

    /// The current position, moving forward from the last report while playing.
    func position(at now: Date) -> Double? {
        guard let elapsed else { return nil }
        var p = elapsed
        if isPlaying, let timestamp { p += now.timeIntervalSince(timestamp) * (playbackRate == 0 ? 1 : playbackRate) }
        if let duration, duration > 0 { p = min(p, duration) }
        return max(0, p)
    }
    func progress(at now: Date) -> Double? {
        guard let duration, duration > 0, let p = position(at: now) else { return nil }
        return p / duration
    }

    /// The app it plays in, by name ("Spotify", "Brave Browser"), when the system knows it.
    var appName: String? {
        guard let id = bundleIdentifier else { return nil }
        // a web app installed from Brave or Chrome is "com.brave.Browser.app.<id>": name the browser
        let base = id.components(separatedBy: ".app.").first ?? id
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: base)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    /// One stream line on top of the previous state: a diff changes only its keys, an empty full
    /// payload means nothing plays, anything else leaves the state as it was.
    static func applying(_ line: Data, to previous: NowPlaying?, now: Date = Date()) -> NowPlaying? {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              o["type"] as? String == "data", let payload = o["payload"] as? [String: Any] else { return previous }
        let isDiff = o["diff"] as? Bool ?? false
        if !isDiff && payload.isEmpty { return nil }
        var info = isDiff ? (previous ?? NowPlaying(title: "")) : NowPlaying(title: "")
        func has(_ k: String) -> Bool { payload.keys.contains(k) }
        if has("title") { info.title = payload["title"] as? String ?? "" }
        if has("artist") { info.artist = payload["artist"] as? String ?? "" }
        if has("album") { info.album = payload["album"] as? String ?? "" }
        if has("bundleIdentifier") { info.bundleIdentifier = payload["bundleIdentifier"] as? String }
        if has("duration") { info.duration = (payload["duration"] as? NSNumber)?.doubleValue }
        if has("elapsedTime") { info.elapsed = (payload["elapsedTime"] as? NSNumber)?.doubleValue }
        if has("timestamp") { info.timestamp = (payload["timestamp"] as? String).flatMap { ISO8601DateFormatter.flexible($0) } }
        if has("elapsedTime"), !has("timestamp") || info.timestamp == nil { info.timestamp = now }
        if has("playbackRate") { info.playbackRate = (payload["playbackRate"] as? NSNumber)?.doubleValue ?? 1 }
        if has("playing") { info.isPlaying = payload["playing"] as? Bool ?? false }
        if has("artworkData") { info.artwork = (payload["artworkData"] as? String).flatMap { Data(base64Encoded: $0) } }
        return info.title.isEmpty ? nil : info
    }
}

extension ISO8601DateFormatter {
    static func flexible(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

/// What's playing in any app (Music, Spotify, YouTube in a browser…), through the bundled
/// open-source mediaremote-adapter. Since macOS 15.4 only Apple-signed processes may read
/// MediaRemote, so the adapter runs inside the system's /usr/bin/perl.
@MainActor
final class NowPlayingProvider {
    enum Command: Int { case play = 0, pause = 1, togglePlayPause = 2, nextTrack = 4, previousTrack = 5 }

    var onChange: ((NowPlaying?) -> Void)?
    private(set) var current: NowPlaying?
    private var process: Process?
    private var pending = Data()
    private var restartDelay: TimeInterval = 1
    private var stopped = false
    /// Counts launches, so late output from an adapter that's been replaced never lands.
    private var generation = 0

    private var script: URL? { Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl") }
    private var framework: URL? { Bundle.main.url(forResource: "MediaRemoteAdapter", withExtension: "framework") }

    func start() {
        stopped = false
        guard process == nil, let script, let framework else { return }
        generation += 1
        let launch = generation
        pending = Data()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            Self.endOrphans(of: script)
            DispatchQueue.main.async {
                guard let self, !self.stopped, self.process == nil, self.generation == launch else { return }
                self.launch(script: script, framework: framework, generation: launch)
            }
        }
    }

    private func launch(script: URL, framework: URL, generation launch: Int) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script.path, framework.path, "stream", "--no-diff", "--debounce=60"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.receive(chunk, from: launch) }
        }
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.adapterExited(launch) } }
        if (try? p.run()) != nil { process = p }
    }

    func stop() { stopped = true; process?.terminate(); process = nil }

    func send(_ c: Command) {
        run(["send", String(c.rawValue)])
        // feels instant before the next update arrives
        if c == .togglePlayPause, var info = current {
            info.elapsed = info.position(at: Date()); info.timestamp = Date(); info.isPlaying.toggle()
            publish(info)
        }
    }

    /// An adapter left behind by an island killed outright keeps running under launchd: end it.
    private nonisolated static func endOrphans(of script: URL) {
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-axo", "pid=,ppid=,command="]
        let out = Pipe()
        ps.standardOutput = out
        guard (try? ps.run()) != nil else { return }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") where line.contains(script.path) {
            let f = line.split(separator: " ", maxSplits: 2)
            guard f.count == 3, f[1] == "1", let pid = pid_t(f[0]) else { continue }
            kill(pid, SIGTERM)
        }
    }

    private func run(_ args: [String]) {
        guard let script, let framework else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script.path, framework.path] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    private func receive(_ chunk: Data, from launch: Int) {
        guard launch == generation else { return }
        pending.append(chunk)
        var latest = current
        while let nl = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<nl]
            if !line.isEmpty { latest = NowPlaying.applying(Data(line), to: latest) }
            pending.removeSubrange(pending.startIndex...nl)
        }
        restartDelay = 1
        if latest != current { publish(latest) }
    }

    private func publish(_ info: NowPlaying?) { current = info; onChange?(info) }

    /// The adapter shouldn't exit; if it does, bring it back with growing delays.
    private func adapterExited(_ launch: Int) {
        guard launch == generation else { return }
        process = nil
        pending = Data()
        if current != nil { publish(nil) }
        guard !stopped else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + restartDelay) { [weak self] in
            guard let self, !self.stopped, self.process == nil, self.generation == launch else { return }
            self.start()
        }
        restartDelay = min(restartDelay * 2, 60)
    }
}

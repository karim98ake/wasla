import AVFoundation
import Foundation

/// « Hder »: one click starts it, it keeps writing what is said (Darija, French, English, Arabic, mixed),
/// and on stop it asks Claude for a summary, the actions and the questions to ask next.
///
/// How: the mic is cut into pieces at pauses (4–20 s), so each piece has one language and whisper can
/// follow him switching. Pieces without a voice are dropped (whisper invents « you » on silence).
/// Each piece is kept as a WAV next to the transcript, so a better Darija model can redo them later.
/// Everything lives in Application Support/Island/hder/<day-time>/ (about 2 MB a minute).
struct HderLine: Identifiable, Equatable, Codable {
    let id: Int
    let at: Double          // seconds from the start
    let lang: String
    let text: String
    /// « moi » (the mic) or « autre » (the Mac's sound: the other side of a call).
    var who: String? = nil
    /// What plain whisper wrote, when the Darija model's text replaced it (to compare).
    var alt: String? = nil
}

struct HderAction: Codable, Equatable, Hashable {
    var quoi: String
    var qui: String?
    var quand: String?
}

struct HderNote: Codable, Equatable {
    var titre: String
    var resume: String
    var actions: [HderAction]
    var questions: [String]
    var langues: [String]?
}

enum Hder {
    static let root = Store.dir.appendingPathComponent("hder")
    /// Present while a recording runs: scripts/run.sh refuses to restart the island then.
    static let marker = root.appendingPathComponent("recording")
    static let whisper = "/opt/homebrew/bin/whisper-cli"
    static let model = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/share/whisper-models/ggml-large-v3-turbo-q5_0.bin").path
    /// Whisper's usual inventions on noise.
    static let ghosts: Set<String> = ["you", ".", "thank you.", "thanks for watching!", "merci.", "sous-titres réalisés par la communauté d'amara.org",
                                     "ترجمة نانسي قنقر", "شكرا لكم على المشاهدة", "شكرا للمشاهدة", "اشتركوا في القناة"]

    /// One piece through whisper: its text and language. A language outside ar/fr/en is redone as Arabic
    /// (Darija is often taken for Persian or Urdu).
    static func transcribe(_ wav: URL) -> (String, String)? {
        transcribeBoth(wav).map { ($0.0, $0.1) }
    }
    /// Whisper first (it tells the language), then the Darija model when it is there. Returns text, language,
    /// and whisper's own text when Darija replaced it.
    /// Measured on his recordings (11 Dec): Darija heard as Arabic → Darija p 0.81; Darija heard as
    /// confident English (« What's the deal number? », whisper p 0.90) → Darija p 0.56–0.59; real English →
    /// Darija p 0.28 and nonsense; French → Darija loops (« نجيب نجيب… »). So: Arabic always goes to Darija,
    /// confident French never does, anything else only when Darija is fairly sure and not looping.
    static func transcribeBoth(_ wav: URL) -> (String, String, String?)? {
        guard let w = whisperOnly(wav) else { return nil }
        if w.1 == "fr" && w.2 >= 0.45 { return (w.0, w.1, nil) }
        guard let d = Darija.shared.transcribe(wav), !d.text.isEmpty, d.text != w.0,
              !ghosts.contains(d.text.lowercased()), !looping(d.text),
              w.1 == "ar" || d.p >= 0.45 else { return (w.0, w.1, nil) }
        return (d.text, "ar", w.0)
    }
    /// A model stuck repeating one word (« نجيب نجيب نجيب… »).
    static func looping(_ t: String) -> Bool {
        let words = t.split(whereSeparator: { $0.isWhitespace })
        guard words.count >= 8 else { return false }
        var run = 1, best = 1
        for i in 1..<words.count { run = words[i] == words[i - 1] ? run + 1 : 1; best = max(best, run) }
        return best >= 5
    }
    /// Text, language, and whisper's mean confidence over its words (0…1).
    static func whisperOnly(_ wav: URL) -> (String, String, Double)? {
        func run(_ lang: String) -> (String, String, Double)? {
            let out = wav.deletingPathExtension()
            let p = Process()
            p.executableURL = URL(fileURLWithPath: whisper)
            p.arguments = ["-m", model, "-f", wav.path, "-l", lang, "-nt", "-np", "-ojf", "-of", out.path, "-t", "6"]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return nil }
            p.waitUntilExit()
            guard let data = try? Data(contentsOf: out.appendingPathExtension("json")),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let detected = (o["result"] as? [String: Any])?["language"] as? String ?? lang
            let segs = (o["transcription"] as? [[String: Any]]) ?? []
            let text = segs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            let ps = segs.flatMap { ($0["tokens"] as? [[String: Any]]) ?? [] }
                .filter { !(($0["text"] as? String) ?? "").hasPrefix("[_") }.compactMap { $0["p"] as? Double }
            return (text, detected, ps.isEmpty ? 1 : ps.reduce(0, +) / Double(ps.count))
        }
        guard var r = run("auto") else { return nil }
        if !["ar", "fr", "en", "es"].contains(r.1), let again = run("ar") { r = again }
        if r.0.isEmpty || ghosts.contains(r.0.lowercased()) { return nil }
        return r
    }

    /// 16 kHz mono 16-bit WAV.
    static func writeWAV(_ samples: [Int16], to url: URL) {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let bytes = UInt32(samples.count * 2)
        d.append("RIFF".data(using: .ascii)!); u32(36 + bytes); d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(bytes)
        samples.withUnsafeBufferPointer { d.append(Data(buffer: $0)) }
        try? d.write(to: url)
    }

    static func transcriptText(_ lines: [HderLine]) -> String {
        lines.map { "[\(clock($0.at))] (\($0.lang)) " + ($0.who == "autre" ? "autre: " : "") + $0.text
            + ($0.alt.map { " {whisper: \($0)}" } ?? "") }.joined(separator: "\n")
    }
    static func clock(_ s: Double) -> String { String(format: "%02d:%02d", Int(s) / 60, Int(s) % 60) }

    // MARK: summary by Claude (his own Claude Code login, no tools, nothing saved as a session)
    static var claude: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let stable = home + "/.local/bin/claude"
        if FileManager.default.isExecutableFile(atPath: stable) { return stable }
        let roots = [home + "/.antigravity-ide/extensions", home + "/.vscode/extensions"]
        let found = roots.flatMap { r in ((try? FileManager.default.contentsOfDirectory(atPath: r)) ?? [])
            .filter { $0.hasPrefix("anthropic.claude-code-") }.map { r + "/" + $0 + "/resources/native-binary/claude" } }
        return found.filter { FileManager.default.isExecutableFile(atPath: $0) }.sorted().last
    }

    static let prompt = """
    Tu reçois la transcription automatique d'un enregistrement (réunion, appel ou notes à voix haute). \
    On y parle darija marocaine (écrite en arabe ou en lettres latines), français, anglais et arabe, souvent mélangés. \
    La transcription a des erreurs : devine le sens, ne recopie pas les erreurs. N'invente rien qui n'a pas été dit. \
    Les lignes marquées « autre: » viennent du son de l'ordinateur (l'autre personne dans un appel) ; les autres, du micro. \
    Quand une ligne finit par {whisper: …}, c'est une deuxième lecture du même passage par un autre modèle : garde celle qui a du sens. \
    Réponds en français simple et court. \
    « titre » : 3 à 6 mots. « resume » : l'essentiel en 3 à 6 phrases. \
    « actions » : chaque chose à faire, avec qui la fait et quand si c'est dit. \
    « questions » : 3 à 6 questions utiles à poser ensuite (ce qui reste flou, ce qu'il faut vérifier, ce qu'il faut décider). \
    « langues » : les langues entendues.
    """
    static let schema = #"{"type":"object","properties":{"titre":{"type":"string"},"resume":{"type":"string"},"actions":{"type":"array","items":{"type":"object","properties":{"quoi":{"type":"string"},"qui":{"type":"string"},"quand":{"type":"string"}},"required":["quoi"]}},"questions":{"type":"array","items":{"type":"string"}},"langues":{"type":"array","items":{"type":"string"}}},"required":["titre","resume","actions","questions"]}"#

    static func arguments() -> [String] {
        ["-p", "--model", "sonnet", "--tools", "", "--setting-sources", "project", "--strict-mcp-config",
         "--no-session-persistence", "--disable-slash-commands", "--output-format", "json",
         "--json-schema", schema, "--system-prompt", prompt]
    }

    /// The note out of Claude's answer: its structured output, else JSON in its text, else nil.
    static func parse(_ data: Data) -> HderNote? {
        let dec = JSONDecoder()
        if let n = try? dec.decode(HderNote.self, from: data) { return n }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in ["structured_output", "structuredOutput", "output"] {
            if let s = o[key], let d = try? JSONSerialization.data(withJSONObject: s), let n = try? dec.decode(HderNote.self, from: d) { return n }
        }
        if let text = o["result"] as? String {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), let n = try? dec.decode(HderNote.self, from: Data(t[a...b].utf8)) { return n }
        }
        return nil
    }

    /// Runs Claude on a transcript, in the recording's folder; nil with the reason when it fails.
    static func summarize(_ transcript: String, in dir: URL) -> (HderNote?, String) {
        guard let bin = claude else { return (nil, "Claude Code ma l9itouch f had l-Mac.") }
        let p = Process(), out = Pipe(), err = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = arguments()
        p.currentDirectoryURL = dir
        p.standardInput = inp; p.standardOutput = out; p.standardError = err
        do { try p.run() } catch { return (nil, "Claude ma bghach ybda: \(error.localizedDescription)") }
        inp.fileHandleForWriting.write(Data(transcript.utf8)); try? inp.fileHandleForWriting.close()
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 240, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit(); killer.cancel()
        try? data.write(to: dir.appendingPathComponent("claude-raw.json"))
        if let n = parse(data) { return (n, "") }
        let raw = String(decoding: data, as: UTF8.self)
        return (nil, "Claude jawb b chi 7aja ma fhemtha (exit \(p.terminationStatus)). \(errText.prefix(300))\(raw.prefix(300))")
    }

    // MARK: past recordings
    static func folders() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.hasDirectoryPath && $0.lastPathComponent != "dictees" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    static func lines(in dir: URL) -> [HderLine] {
        (try? JSONDecoder().decode([HderLine].self, from: Data(contentsOf: dir.appendingPathComponent("lines.json")))) ?? []
    }
    static func note(in dir: URL) -> HderNote? {
        try? JSONDecoder().decode(HderNote.self, from: Data(contentsOf: dir.appendingPathComponent("note.json")))
    }
    static func save(_ note: HderNote, lines: [HderLine], in dir: URL) {
        if let d = try? JSONEncoder().encode(note) { try? d.write(to: dir.appendingPathComponent("note.json")) }
        var md = "# \(note.titre)\n\n## Résumé\n\(note.resume)\n\n## Actions\n"
        md += note.actions.map { "- [ ] \($0.quoi)" + ($0.qui.map { " — \($0)" } ?? "") + ($0.quand.map { " (\($0))" } ?? "") }.joined(separator: "\n")
        md += "\n\n## Questions à poser\n" + note.questions.map { "- \($0)" }.joined(separator: "\n")
        md += "\n\n## Transcription\n" + transcriptText(lines) + "\n"
        try? md.write(to: dir.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
    }
}

/// One sound source (the mic, or the Mac's own sound), cut at pauses. Each piece with a voice in it is
/// written as a WAV and handed to `onPiece` (with its start time). Used on its own queue only.
final class Chunker: @unchecked Sendable {
    let who: String
    let queue: DispatchQueue
    private let folder: URL
    private let prefix: String
    var onPiece: ((URL, Double, String) -> Void)?
    /// Copilot: short pieces (cut after 1.5 s at the first small pause, 8 s at most), so text comes fast.
    var fast = false
    var onLevel: ((Float) -> Void)?
    private var piece: [Int16] = []
    private var voiced = 0          // samples above the voice level in this piece
    private var quiet = 0           // samples of silence at the end of the piece
    private var pieceStart = 0
    private var total = 0
    private var count = 0
    private var floor: Float = 0.004
    private var lastLevel = Date.distantPast
    private var converter: AVAudioConverter?
    private var inFormat: AVAudioFormat?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    init(who: String, prefix: String, folder: URL) {
        self.who = who; self.prefix = prefix; self.folder = folder
        queue = DispatchQueue(label: "hder.\(prefix)")
    }

    func feed(_ buf: AVAudioPCMBuffer) {
        if inFormat != buf.format { inFormat = buf.format; converter = AVAudioConverter(from: buf.format, to: target) }
        guard let converter else { return }
        let ratio = 16000 / buf.format.sampleRate
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(Double(buf.frameLength) * ratio) + 32) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return buf
        }
        guard let ch = out.floatChannelData?[0] else { return }
        let n = Int(out.frameLength)
        // loudness in 20 ms frames: voice when well above the room's own noise
        var i = 0, peak: Float = 0
        while i < n {
            let m = min(320, n - i)
            var s: Float = 0
            for k in i..<(i + m) { s += ch[k] * ch[k] }
            let rms = (s / Float(m)).squareRoot()
            peak = max(peak, rms)
            floor = rms < floor ? rms : floor * 0.999 + rms * 0.001
            if rms > max(0.012, floor * 3) { voiced += m; quiet = 0 } else { quiet += m }
            i += m
        }
        for k in 0..<n { piece.append(Int16(max(-1, min(1, ch[k])) * 32767)) }
        total += n
        if Date().timeIntervalSince(lastLevel) > 0.2 { lastLevel = Date(); onLevel?(min(1, peak * 8)) }
        // cut at a pause once the piece has 4 s, or at 20 s whatever happens
        if fast {
            if (piece.count >= 16000 * 3 / 2 && quiet >= 16000 * 35 / 100) || piece.count >= 16000 * 8 { cut() }
        } else if (piece.count >= 16000 * 4 && quiet >= 16000 * 6 / 10) || piece.count >= 16000 * 20 { cut() }
    }

    /// The piece so far, if a voice is in it.
    func cut() {
        let samples = piece, hadVoice = voiced >= 16000 * 3 / 10, at = Double(pieceStart) / 16000
        piece = []; voiced = 0; quiet = 0; pieceStart = total
        guard hadVoice, samples.count >= 16000 * 8 / 10 else { return }
        count += 1
        let url = folder.appendingPathComponent(String(format: "%@-%03d.wav", prefix, count))
        Hder.writeWAV(samples, to: url)
        onPiece?(url, at, who)
    }
}

/// The mic (and, when asked, the Mac's own sound: the other side of a call), each piece written down as
/// soon as it ends. Two modes: « Notes » ends with Claude's summary; « Dictée » types the text where
/// the cursor is (Claude's box in the editor…).
@MainActor
final class HderRecorder: ObservableObject {
    enum Phase: Equatable { case idle, asking, recording, writing, summarizing, done, failed(String) }
    enum Mode: String { case notes, dictee, copilot }
    @Published var phase: Phase = .idle
    @Published var mode: Mode = .notes
    @Published var lines: [HderLine] = []
    @Published var level: Float = 0
    @Published var started: Date?
    @Published var dir: URL?
    @Published var note: HderNote?
    /// Also the Mac's own sound in « Notes » (needs the screen-recording permission).
    @Published var withSystem = UserDefaults.standard.bool(forKey: "hderSystem") { didSet { UserDefaults.standard.set(withSystem, forKey: "hderSystem") } }
    @Published var systemOn = false
    /// Called when the note is ready (the app opens the notes window).
    var onNote: ((URL) -> Void)?
    /// Called with the text of a dictation.
    var onDictee: ((String) -> Void)?
    /// Told when the Mac's sound could not be added (the recording goes on with the mic).
    var onWarning: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let work = DispatchQueue(label: "hder.whisper")   // one piece at a time, in order
    private var mic: Chunker?
    private var sys: Chunker?
    private var system: SystemAudio?
    /// The lines as the whisper queue wrote them (touched on that queue only).
    nonisolated(unsafe) private var written: [HderLine] = []
    nonisolated(unsafe) private var lineCount = 0

    var recording: Bool { phase == .recording }

    func toggle() { recording ? stop() : start(.notes) }
    func toggleDictee() { recording ? stop() : start(.dictee) }

    func start(_ m: Mode = .notes) {
        guard phase != .recording, phase != .writing, phase != .summarizing, phase != .asking else { return }
        guard FileManager.default.isExecutableFile(atPath: Hder.whisper), FileManager.default.fileExists(atPath: Hder.model) else {
            phase = .failed("whisper wla l-modèle ma kaynch f had l-Mac."); return
        }
        mode = m
        phase = .asking
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            Task { @MainActor in
                if ok { self.begin() }
                else { self.phase = .failed("L-micro msdoud: Réglages Système → Confidentialité → Micro → Island.") }
            }
        }
    }

    private func begin() {
        let f = DateFormatter(); f.dateFormat = mode == .dictee ? "yyyy-MM-dd-HHmmss" : "yyyy-MM-dd-HHmm"
        let d = (mode == .dictee ? Hder.root.appendingPathComponent("dictees") : mode == .copilot ? Hder.root.appendingPathComponent("copilote") : Hder.root).appendingPathComponent(f.string(from: Date()))
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try? Data().write(to: Hder.marker)
        lines = []; note = nil; dir = d; written = []; lineCount = 0; systemOn = false

        let micChunker = Chunker(who: "moi", prefix: "piece", folder: d)
        micChunker.fast = mode == .copilot
        hook(micChunker, folder: d, showLevel: true)
        mic = micChunker
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0 else { phase = .failed("Ma l9itch l-micro."); return }
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { buf, _ in micChunker.queue.async { micChunker.feed(buf) } }
        do { try engine.start() } catch {
            input.removeTap(onBus: 0); try? FileManager.default.removeItem(at: Hder.marker)
            phase = .failed("L-micro ma bghach ybda: \(error.localizedDescription)"); return
        }
        started = Date(); phase = .recording
        Darija.shared.warm()
        Store.log("hder start \(mode.rawValue) \(d.lastPathComponent) input \(Int(inFormat.sampleRate)) Hz")

        // the other side of a call: the Mac's own sound, in its own pieces
        if (mode == .notes && withSystem) || mode == .copilot {
            let c = Chunker(who: "autre", prefix: "autre", folder: d)
            c.fast = mode == .copilot
            hook(c, folder: d, showLevel: false)
            sys = c
            let cap = SystemAudio()
            cap.onBuffer = { buf in c.queue.async { c.feed(buf) } }
            system = cap
            Task {
                do { try await cap.start(); self.systemOn = true; Store.log("hder system sound on") }
                catch {
                    self.sys = nil; self.system = nil
                    Store.log("hder system sound failed: \(error.localizedDescription)")
                    self.onWarning?("S-sout dyal l-PC ma tzadch (khass permission « Enregistrement de l'écran » l-Island). L-micro khddam.")
                }
            }
        }
    }

    private func hook(_ c: Chunker, folder d: URL, showLevel: Bool) {
        if showLevel { c.onLevel = { l in Task { @MainActor in self.level = l } } }
        c.onPiece = { url, at, who in
            self.work.async {
                guard let (text, lang, alt) = Hder.transcribeBoth(url) else { return }
                self.lineCount += 1
                self.written.append(HderLine(id: self.lineCount, at: at, lang: lang, text: text, who: who, alt: alt))
                self.written.sort { $0.at < $1.at }
                let l = self.written
                // on disk at once: a crash or a restart keeps what was said
                if let data = try? JSONEncoder().encode(l) { try? data.write(to: d.appendingPathComponent("lines.json")) }
                try? Hder.transcriptText(l).write(to: d.appendingPathComponent("transcript.txt"), atomically: true, encoding: .utf8)
                Task { @MainActor in self.lines = l }
            }
        }
    }

    func stop() {
        guard phase == .recording else { return }
        engine.inputNode.removeTap(onBus: 0); engine.stop()
        let cap = system; system = nil
        Task { await cap?.stop() }
        phase = .writing
        let g = DispatchGroup()
        for c in [mic, sys].compactMap({ $0 }) { g.enter(); c.queue.async { c.cut(); g.leave() } }
        // after every piece queued before it: the full transcript
        g.notify(queue: work) { let l = self.written; Task { @MainActor in self.lines = l; self.finish() } }
        mic = nil; sys = nil; systemOn = false
        Darija.shared.release()
        Store.log("hder stop after \(Int(Date().timeIntervalSince(started ?? Date()))) s")
    }

    /// The last pieces are written: type the dictation, or ask Claude for the note.
    private func finish() {
        try? FileManager.default.removeItem(at: Hder.marker)
        guard let d = dir else { phase = .idle; return }
        if mode == .copilot { phase = .idle; return }
        if mode == .dictee {
            phase = .idle
            let text = lines.map(\.text).joined(separator: " ")
            if text.isEmpty { phase = .failed("Ma tsme3 7ta klam.") } else { onDictee?(text) }
            return
        }
        if lines.isEmpty { phase = .failed("Ma tsme3 7ta klam f had t-tsjjil."); return }
        phase = .summarizing
        let text = Hder.transcriptText(lines), l = lines
        Task.detached {
            let (n, why) = Hder.summarize(text, in: d)
            await MainActor.run {
                if let n { self.note = n; Hder.save(n, lines: l, in: d); self.phase = .done; Store.log("hder note \(n.titre)"); self.onNote?(d) }
                else { self.phase = .failed(why); Store.log("hder summary failed: \(why.prefix(200))") }
            }
        }
    }

    /// Redo the summary of a recording (after a failure, or later).
    func summarizeAgain(_ d: URL) {
        let l = Hder.lines(in: d)
        guard !l.isEmpty else { return }
        dir = d; lines = l; mode = .notes; phase = .summarizing
        Task.detached {
            let (n, why) = Hder.summarize(Hder.transcriptText(l), in: d)
            await MainActor.run {
                if let n { self.note = n; Hder.save(n, lines: l, in: d); self.phase = .done; self.onNote?(d) } else { self.phase = .failed(why) }
            }
        }
    }

    /// The same cutting and writing on a sound file, without the mic: `Island --transcribe <file>`
    /// (tests, and redoing a recording with another model later).
    nonisolated static func run(file: URL, into d: URL) -> [HderLine] {
        guard let f = try? AVAudioFile(forReading: file) else { return [] }
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let c = Chunker(who: "moi", prefix: "piece", folder: d)
        var out: [HderLine] = []
        c.onPiece = { url, at, who in
            if let (text, lang, alt) = Hder.transcribeBoth(url) { out.append(HderLine(id: out.count + 1, at: at, lang: lang, text: text, who: who, alt: alt)) }
        }
        c.queue.sync {
            while let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4096), (try? f.read(into: buf)) != nil, buf.frameLength > 0 {
                c.feed(buf)
            }
            c.cut()
        }
        return out
    }
}

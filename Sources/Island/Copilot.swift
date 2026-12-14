import AppKit
import Combine
import SwiftUI

/// Meeting copilot: while he talks with someone about a project, it listens (his mic + the Mac's sound,
/// through Hder's copilot mode) and, live, tells him what to ask, how to answer what he was just asked,
/// and the follow-ups. The brain is ONE Claude Code session that stays open for the whole meeting, started
/// in the project's folder: it reads the project once at the start, then only gets the new sentences, so
/// each answer comes in seconds. It may read the code (Read, Grep, Glob), never change it.
@MainActor
final class Copilot: ObservableObject {
    static let shared = Copilot()
    struct Project: Hashable, Identifiable { var id: String { path }; let path: String; var name: String { (path as NSString).lastPathComponent } }

    @Published var active = false
    @Published var project: Project?
    @Published var ready = false
    @Published var thinking = false
    @Published var topic = ""
    @Published var ask: [String] = []
    @Published var answer = ""
    @Published var follow: [String] = []
    @Published var fresh: Date?
    /// The panel comes down by itself for a while when something new arrives.
    @Published var showing = false
    @Published var copied: String?
    @Published var error: String?
    @Published var turns = 0
    @Published var lastSeconds: Double?
    /// Fast model by default; « Précis » uses the bigger one.
    @Published var precise = UserDefaults.standard.bool(forKey: "n.copilotPrecise") { didSet { UserDefaults.standard.set(precise, forKey: "n.copilotPrecise") } }

    weak var rec: HderRecorder?
    private var proc: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var sentUpTo = 0
    private var waiting = false
    private var askedAt = Date()
    private var sub: AnyCancellable?
    private var debounce: DispatchWorkItem?

    // MARK: projects
    var recent: [Project] {
        (UserDefaults.standard.stringArray(forKey: "n.copilotRecent") ?? []).filter { FileManager.default.fileExists(atPath: $0) }.map(Project.init)
    }
    /// Folders that look like projects in the usual places (Desktop/Dev, Desktop/Karim, two levels).
    var found: [Project] {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser.path
        var out: [String] = []
        func isProject(_ p: String) -> Bool {
            ["package.json", ".git", "Package.swift", "CLAUDE.md", "pyproject.toml", "go.mod", "Cargo.toml"].contains { fm.fileExists(atPath: p + "/" + $0) }
        }
        for root in [home + "/Desktop/Dev", home + "/Desktop/Karim", home + "/Projects", home + "/Developer"] {
            for a in ((try? fm.contentsOfDirectory(atPath: root)) ?? []).sorted() where !a.hasPrefix(".") {
                let p = root + "/" + a
                if isProject(p) { out.append(p) }
                else { for b in ((try? fm.contentsOfDirectory(atPath: p)) ?? []).sorted() where !b.hasPrefix(".") && isProject(p + "/" + b) { out.append(p + "/" + b) } }
            }
        }
        let r = Set(recent.map(\.path))
        return out.filter { !r.contains($0) }.map(Project.init)
    }
    func chooseFolder() {
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false
        NSApp.activate(ignoringOtherApps: true)
        if o.runModal() == .OK, let u = o.url { start(Project(path: u.path)) }
    }

    // MARK: start / stop
    func start(_ p: Project) {
        guard !active else { return }
        guard let rec else { return }
        guard let bin = Hder.claude else { error = L.t("cpNoClaude"); return }
        if rec.recording { error = L.t("cpHderBusy"); return }
        var r = recent.map(\.path).filter { $0 != p.path }; r.insert(p.path, at: 0)
        UserDefaults.standard.set(Array(r.prefix(6)), forKey: "n.copilotRecent")
        project = p; active = true; ready = false; thinking = true; error = nil; showing = true
        ask = []; answer = ""; follow = []; topic = ""; sentUpTo = 0; turns = 0; lastSeconds = nil; buffer = Data()

        let pr = Process(), inp = Pipe(), out = Pipe()
        pr.executableURL = URL(fileURLWithPath: bin)
        pr.currentDirectoryURL = URL(fileURLWithPath: p.path)
        pr.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                        "--model", precise ? "sonnet" : "haiku",
                        "--tools", "Read,Grep,Glob", "--allowedTools", "Read", "Grep", "Glob",
                        "--setting-sources", "project", "--strict-mcp-config", "--no-session-persistence",
                        "--disable-slash-commands", "--system-prompt", Self.prompt]
        pr.standardInput = inp; pr.standardOutput = out; pr.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            onMain { self.received(d) }
        }
        pr.terminationHandler = { t in onMain { if self.proc === t, self.active { self.error = L.t("cpDied"); self.thinking = false } } }
        do { try pr.run() } catch { self.error = error.localizedDescription; active = false; return }
        proc = pr; input = inp.fileHandleForWriting
        waiting = true; askedAt = Date()
        send("""
        Projet : « \(p.name) » (dossier courant). Avant la réunion, prends-en connaissance VITE : lis CLAUDE.md ou README s'il y en a, \
        et regarde la structure (Glob à la racine et un niveau). 4 outils au plus. Puis réponds seulement le JSON avec « sujet » = ce que fait ce projet en 5 mots, \
        « demander » = 3 questions utiles pour une réunion sur ce projet, « reponse » = "", « relances » = [].
        """)
        // the ears: Hder in copilot mode, and every new sentence goes to the session
        rec.start(.copilot)
        sub = rec.$lines.receive(on: RunLoop.main).sink { [weak self] _ in self?.linesChanged() }
        Store.log("copilot start \(p.name) model \(precise ? "sonnet" : "haiku")")
    }

    func stop() {
        guard active else { return }
        active = false; thinking = false; showing = false
        sub = nil; debounce?.cancel()
        rec?.stop()
        try? input?.close(); input = nil
        if let p = proc, p.isRunning { p.terminate() }
        proc = nil
        Store.log("copilot stop after \(turns) turns")
    }

    private func linesChanged() {
        debounce?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        debounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    /// Sends what was said since the last turn (one turn at a time; what comes meanwhile waits for the next).
    private func flush() {
        guard active, ready, !waiting, let rec else { return }
        let new = rec.lines.filter { $0.id > sentUpTo }
        guard !new.isEmpty else { return }
        sentUpTo = new.map(\.id).max() ?? sentUpTo
        let text = new.map { "\($0.who == "autre" ? "AUTRE" : "MOI"): \($0.text)" }.joined(separator: "\n")
        waiting = true; thinking = true; askedAt = Date()
        send("Nouvelles phrases :\n\(text)\n\nRéponds le JSON maintenant.")
    }

    private func send(_ text: String) {
        let msg: [String: Any] = ["type": "user", "message": ["role": "user", "content": [["type": "text", "text": text]]]]
        guard let d = try? JSONSerialization.data(withJSONObject: msg) else { return }
        input?.write(d + Data("\n".utf8))
    }

    private func received(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = o["type"] as? String else { continue }
            if type == "result" { finished(o["result"] as? String ?? "") }
        }
    }

    private func finished(_ text: String) {
        waiting = false; thinking = false; turns += 1
        lastSeconds = Date().timeIntervalSince(askedAt)
        if let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"),
           let o = try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8)) as? [String: Any] {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                if let s = o["sujet"] as? String, !s.isEmpty { topic = s }
                if let q = o["demander"] as? [String], !q.isEmpty { ask = Array(q.prefix(3)) }
                answer = (o["reponse"] as? String) ?? ""
                if let f = o["relances"] as? [String] { follow = Array(f.prefix(2)) }
                fresh = Date()
                showing = true
            }
            let at = fresh
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { if self.fresh == at { withAnimation { self.showing = false } } }
        }
        if !ready { ready = true }
        flush()
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        withAnimation(.spring) { copied = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if self.copied == s { withAnimation { self.copied = nil } } }
    }

    static let prompt = """
    Tu es le copilote de l'utilisateur pendant une réunion EN DIRECT sur le projet du dossier courant. \
    Tu reçois au fil de l'eau ce qui est dit : « MOI » = l'utilisateur (son micro), « AUTRE » = la personne en face (le son de l'ordinateur). \
    C'est une transcription automatique : darija marocaine, français, anglais, arabe mélangés, avec des erreurs ; devine le sens. \
    But : l'aider à mener la discussion. VITESSE AVANT TOUT : réponds en quelques secondes. \
    N'utilise Read/Grep/Glob que si une question précise demande un fait du code (fichier, fonction, valeur), 2 outils au plus par tour ; sinon réponds de ce que tu sais déjà. \
    Ne modifie jamais rien. \
    Réponds UNIQUEMENT un objet JSON, sans texte autour : \
    {"sujet": "de quoi on parle, 3 à 6 mots", \
    "demander": ["jusqu'à 3 questions courtes et précises que l'utilisateur devrait poser MAINTENANT pour avancer"], \
    "reponse": "si AUTRE vient de poser une question à l'utilisateur : la réponse courte qu'il peut dire (1 à 3 phrases, appuyée sur le projet/le code), sinon une chaîne vide", \
    "relances": ["jusqu'à 2 questions de suivi sur ce qui vient d'être dit"]}. \
    Écris dans la langue de la conversation (darija en lettres latines si on parle darija), phrases courtes, rien d'inventé sur le code : si tu n'es pas sûr, dis « à vérifier ».
    """
}

// MARK: - the panel in the notch

struct CopilotView: View {
    @ObservedObject var c = Copilot.shared
    @ObservedObject var rec: HderRecorder
    @ObservedObject var p = Prefs.shared
    @ObservedObject var m: Model
    static let color = Color(red: 0.55, green: 0.42, blue: 1)
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            HStack(alignment: .top, spacing: 12) {
                heard.frame(width: 250)
                VStack(alignment: .leading, spacing: 10) {
                    if !c.ready {
                        HStack(spacing: 10) { ProgressView().controlSize(.small); Text(L.t("cpReading")).font(Fonts.t(14, .semibold)) }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
                    }
                    if !c.answer.isEmpty {
                        section(L.t("cpAnswer"), "text.bubble.fill", [c.answer], strong: true)
                    }
                    if !c.ask.isEmpty { section(L.t("cpAsk"), "questionmark.bubble.fill", c.ask) }
                    if !c.follow.isEmpty { section(L.t("cpFollow"), "arrow.turn.down.right", c.follow) }
                    if let e = c.error { Text(e).font(Fonts.t(13, .semibold)).foregroundStyle(K.red) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(16)
        .frame(width: 880)
    }

    var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Self.color.opacity(0.25)).frame(width: 38, height: 38)
                Art.icon("d-ai", 30)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Circle().fill(K.red).frame(width: 8, height: 8).opacity(rec.recording ? 1 : 0.3)
                    Text(L.t("cpTitle")).font(Fonts.t(15, .semibold)).foregroundStyle(.white)
                    Text("· \(c.project?.name ?? "")").font(Fonts.t(15, .semibold)).foregroundStyle(Self.color)
                }
                Text(c.topic.isEmpty ? L.t("cpListening") : c.topic).font(Fonts.t(12.5)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            Spacer()
            if c.thinking { HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(L.t("cpThinking")).font(Fonts.t(12)) }.foregroundStyle(.white.opacity(0.8)) }
            else if let s = c.lastSeconds { Text(String(format: "%.1f s", s)).font(Fonts.n(12)).foregroundStyle(.white.opacity(0.6)) }
            Capsule().fill(Color.white.opacity(0.15)).frame(width: 44, height: 6)
                .overlay(alignment: .leading) { Capsule().fill(Self.color).frame(width: 44 * CGFloat(rec.level), height: 6) }
            Button { c.stop() } label: {
                HStack(spacing: 6) { Image(systemName: "stop.fill"); Text(L.t("cpStop")) }
                    .font(Fonts.t(13, .semibold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 32)
                    .background(Capsule().fill(K.red))
            }.buttonStyle(.island)
        }
    }

    var heard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("cpHeard")).font(Fonts.t(12, .semibold)).foregroundStyle(.white.opacity(0.6))
            ForEach(rec.lines.suffix(5)) { l in
                HStack(alignment: .top, spacing: 6) {
                    Text(l.who == "autre" ? L.t("cpOther") : L.t("cpMe"))
                        .font(Fonts.t(10.5, .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 6).frame(height: 18)
                        .background(Capsule().fill(l.who == "autre" ? Self.color : Color.white))
                    Text(l.text).font(Fonts.t(12.5)).foregroundStyle(.white).lineLimit(3)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if rec.lines.isEmpty { Text(L.t("cpSpeak")).font(Fonts.t(12.5)).foregroundStyle(.white.opacity(0.6)) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: rec.lines.count)
    }

    func section(_ title: String, _ icon: String, _ items: [String], strong: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(Fonts.t(12, .semibold)).foregroundStyle(strong ? Self.color : .white.opacity(0.7))
            ForEach(Array(items.enumerated()), id: \.offset) { i, s in
                Button { c.copy(s) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Text(s).font(Fonts.t(strong ? 15 : 14, .semibold)).foregroundStyle(.white).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: c.copied == s ? "checkmark" : "doc.on.doc").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(c.copied == s ? K.green : .white.opacity(0.5))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(strong ? Self.color.opacity(0.28) : Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(strong ? Self.color.opacity(0.8) : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.island)
                .appearIn(Double(i) * 0.05)
            }
        }
        .id(items.joined())
    }
}

/// The start card (in the IA tab): pick the project, then « Démarrer ».
struct CopilotStart: View {
    @ObservedObject var c = Copilot.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Card(pad: 14) {
            HStack(spacing: 14) {
                ZStack { Circle().fill(CopilotView.color.opacity(0.25)).frame(width: 56, height: 56); Art.icon("d-ai", 44) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(L.t("cpTitle")).font(Fonts.t(17, .semibold))
                    Text(L.t("cpSub")).font(Fonts.t(12.5)).foregroundStyle(p.muted).lineLimit(2)
                }
                Spacer()
                Chip(label: c.precise ? L.t("cpPrecise") : L.t("cpFast"), on: c.precise, icon: c.precise ? "scope" : "bolt.fill") { c.precise.toggle() }
                if c.active {
                    Chip(label: L.t("cpStop"), on: true, icon: "stop.fill") { c.stop() }
                } else {
                    PopButton(key: "copilot", items: {
                        c.recent.map { pr in Pop.Item(symbol: "clock.arrow.circlepath", title: pr.name, tint: CopilotView.color) { c.start(pr) } }
                        + c.found.prefix(14).map { pr in Pop.Item(symbol: "folder.fill", title: pr.name) { c.start(pr) } }
                        + [Pop.Item(symbol: "folder.badge.plus", title: L.t("cpOther2")) { c.chooseFolder() }]
                    }) {
                        HStack(spacing: 8) { Image(systemName: "waveform"); Text(L.t("cpStart")); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
                            .font(Fonts.t(14, .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 38)
                            .background(Capsule().fill(CopilotView.color))
                            .shadow(color: CopilotView.color.opacity(0.6), radius: 10, y: 2)
                    }
                }
            }
        }
        .frame(height: 84)
    }
}

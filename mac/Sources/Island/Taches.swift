import Foundation

/// Tasks as one Markdown file each in the tasks folder (Taches.dir; outside his repos, so they stay clean).
/// The island reads the folder every few seconds; Claude, or he, can write and move tasks by editing
/// the files. Format, top of each file:
///
///     ---
///     titre: Lier la carte à KAST
///     projet: pay
///     statut: a-faire | en-cours | bloque | fait
///     cree: 2026-12-10
///     fait: 2026-12-11
///     ---
///     notes…
struct Tache: Identifiable, Equatable {
    enum Statut: String, CaseIterable { case aFaire = "a-faire", enCours = "en-cours", bloque, fait
        var label: String { switch self { case .aFaire: "À faire"; case .enCours: "En cours"; case .bloque: "Bloqué"; case .fait: "Fait" } }
    }
    let id: String          // the file name
    var titre: String
    var projet: String
    var statut: Statut
    var cree: String
    var fait: String?
    var notes: String
}

enum Taches {
    /// ISLAND_TACHES_DIR (tests), else the folder he picked (n.tachesDir), else the app's own folder.
    static let dir = ProcessInfo.processInfo.environment["ISLAND_TACHES_DIR"].map { URL(fileURLWithPath: $0) }
        ?? UserDefaults.standard.string(forKey: "n.tachesDir").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        ?? Store.dir.appendingPathComponent("taches")

    static let readme = """
    # Tâches

    Une tâche = un fichier `.md` ici. L'Island (bord droit de l'écran) les lit toutes les 5 secondes.

    ```
    ---
    titre: Ce qu'il faut faire, en une ligne
    projet: le nom court du projet (perso, boutique…)
    statut: a-faire | en-cours | bloque | fait
    cree: AAAA-MM-JJ
    fait: AAAA-MM-JJ   (quand statut = fait)
    ---
    Notes, liens, ce qui bloque.
    ```

    Pour Claude : quand tu finis une tâche, mets `statut: fait` et `fait:` à la date du jour.
    Quand tu es bloqué, `statut: bloque` et écris pourquoi dans les notes.
    """

    static func ensureFolder() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let r = dir.appendingPathComponent("README.md")
        if !FileManager.default.fileExists(atPath: r.path) { try? readme.write(to: r, atomically: true, encoding: .utf8) }
    }

    /// The newest modification time in the folder, to read it again only when something changed.
    static func stamp() -> Date? {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return ([dir] + files).compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max()
    }

    static func all() -> [Tache] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" && $0.lastPathComponent != "README.md" }.compactMap(read).sorted { $0.cree < $1.cree }
    }

    static func read(_ url: URL) -> Tache? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var fields: [String: String] = [:], notes = text
        let lines = text.components(separatedBy: "\n")
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---", let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            for l in lines[1..<end] {
                guard let c = l.firstIndex(of: ":") else { continue }
                fields[l[..<c].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
            }
            notes = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let titre = fields["titre"] ?? url.deletingPathExtension().lastPathComponent
        return Tache(id: url.lastPathComponent, titre: titre, projet: (fields["projet"] ?? "perso").lowercased(),
                     statut: Tache.Statut(rawValue: fields["statut"] ?? "") ?? .aFaire,
                     cree: fields["cree"] ?? "", fait: fields["fait"], notes: notes)
    }

    static func write(_ t: Tache) {
        var s = "---\ntitre: \(t.titre)\nprojet: \(t.projet)\nstatut: \(t.statut.rawValue)\ncree: \(t.cree)\n"
        if let f = t.fait { s += "fait: \(f)\n" }
        s += "---\n\(t.notes)\n"
        try? s.write(to: dir.appendingPathComponent(t.id), atomically: true, encoding: .utf8)
    }

    /// A new task « à faire », in a file named after the day and its title.
    @discardableResult
    static func add(_ titre: String, projet: String) -> Tache {
        let folded = titre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        var slug = String(folded.map { $0.isLetter || $0.isNumber ? $0 : "-" }).split(separator: "-").joined(separator: "-")
        slug = String(slug.prefix(40)); if slug.isEmpty { slug = "tache" }
        var name = "\(Store.day())-\(slug).md", n = 2
        while FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) { name = "\(Store.day())-\(slug)-\(n).md"; n += 1 }
        let t = Tache(id: name, titre: titre, projet: projet, statut: .aFaire, cree: Store.day(), fait: nil, notes: "")
        write(t)
        return t
    }

    static func move(_ t: Tache, to statut: Tache.Statut) {
        var t = t
        t.statut = statut
        t.fait = statut == .fait ? Store.day() : nil
        write(t)
    }
}

/// « Rapport du jour » for his manager: French, short, from today's commits and the tasks moved to
/// Fait, plus what is still going on or blocked. Never sent: he copies it.
enum Rapport {
    /// The git repositories in the folders he picked (Prefs.projectRoots, three levels down). None picked: none read.
    static var repos: [URL] {
        var out: [URL] = []
        for root in Prefs.projectRoots {
            var level = [root]
            for _ in 0..<3 {
                var next: [URL] = []
                for d in level {
                    if FileManager.default.fileExists(atPath: d.appendingPathComponent(".git").path) { out.append(d); continue }
                    let subs = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
                    next += subs.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && $0.lastPathComponent != "node_modules" }
                }
                level = next
            }
        }
        return out
    }

    static func commits(in repo: URL) -> [String] {
        func git(_ args: [String]) -> String {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", repo.path] + args
            let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return "" }
            let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return String(decoding: d, as: UTF8.self)
        }
        let me = git(["config", "user.email"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !me.isEmpty else { return [] }
        let subjects = git(["log", "--all", "--no-merges", "--since=midnight", "--author=\(me)", "--format=%s"])
            .split(separator: "\n").map(String.init)
        // "fix(web): the window says…" → "the window says…", each once
        var seen = Set<String>()
        return subjects.map { s in s.range(of: #"^\w+(\([^)]*\))?!?:\s*"#, options: .regularExpression).map { String(s[$0.upperBound...]) } ?? s }
            .filter { seen.insert($0).inserted }
    }

    static func make(taches: [Tache], now: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM yyyy"
        var s = "Point du \(f.string(from: now))\n"
        let today = Store.day(now)
        var fait: [String] = [], seen = Set<String>()
        for repo in repos {
            let c = commits(in: repo).filter { !seen.contains($0) }   // a second clone of a repo says nothing new
            if c.isEmpty { continue }
            seen.formUnion(c)
            fait.append("- \(repo.lastPathComponent) : " + c.prefix(5).joined(separator: " ; ") + (c.count > 5 ? " (+\(c.count - 5))" : ""))
        }
        for t in taches where t.statut == .fait && t.fait == today { fait.append("- [\(t.projet)] \(t.titre)") }
        s += "\nFait\n" + (fait.isEmpty ? "- (rien de livré aujourd'hui)\n" : fait.joined(separator: "\n") + "\n")
        let enCours = taches.filter { $0.statut == .enCours }
        if !enCours.isEmpty { s += "\nEn cours\n" + enCours.map { "- [\($0.projet)] \($0.titre)" }.joined(separator: "\n") + "\n" }
        let bloque = taches.filter { $0.statut == .bloque }
        if !bloque.isEmpty { s += "\nBloqué\n" + bloque.map { "- [\($0.projet)] \($0.titre)" + ($0.notes.isEmpty ? "" : " — " + ($0.notes.components(separatedBy: "\n").first ?? "")) }.joined(separator: "\n") + "\n" }
        return s
    }
}

import SwiftUI

/// The tasks board, in its own window. Layout after the « Task Management » shot he bookmarked
/// (abu_uiuxdesign, 23 Nov): a coloured bar and a count on each column head, a summary line under it,
/// then one card per task. Cards move by dragging them to another column, or by right click.
struct KanbanView: View {
    var taches: [Tache]
    var now: Date
    var onMove: (Tache, Tache.Statut) -> Void = { _, _ in }
    var onAdd: (String, String) -> Void = { _, _ in }
    var onReport: () -> Void = {}
    var onFolder: () -> Void = {}
    /// For a picture of the board: no scroll views (they draw empty off screen).
    var still = false

    /// What he is doing on the board (filter, new card, a drag over a column). A class, as @State is a
    /// macro the command-line toolchain can't expand.
    @ObservedObject var ui: KanbanUI

    static let columns: [Tache.Statut] = [.aFaire, .enCours, .bloque, .fait]
    static func color(_ s: Tache.Statut) -> Color {
        switch s { case .aFaire: K.blue; case .enCours: K.amber; case .bloque: K.red; case .fait: K.green }
    }
    /// One colour per project, by its place in the board's list: up to five projects never share one.
    func color(projet p: String) -> Color {
        let palette = [K.orange, K.purple, K.blue, K.green, K.cyan]
        guard let i = projets.firstIndex(of: p) else { return K.gray2 }
        return palette[i % palette.count]
    }

    var projets: [String] { Array(Set(taches.map(\.projet))).sorted() }
    var shown: [Tache] { taches.filter { ui.projet == nil || $0.projet == ui.projet } }
    /// « Fait » keeps the last 7 days only.
    func items(_ s: Tache.Statut) -> [Tache] {
        let weekAgo = Store.day(now.addingTimeInterval(-6 * 86400))
        return shown.filter { $0.statut == s && (s != .fait || ($0.fait ?? "") >= weekAgo) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if still { board } else { ScrollView(showsIndicators: false) { board } }
        }
        .padding(24)
        .frame(minWidth: 1100, maxHeight: still ? nil : .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { if let r = ui.rapport { rapportPanel(r) } }
        .background(Color(white: 0.045))
        .foregroundStyle(.white)
        .font(.system(size: 12))
    }

    var board: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Self.columns, id: \.self) { s in column(s) }
        }
    }

    /// « Rapport du jour »: the text for his manager, to copy.
    func rapportPanel(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Rapport du jour").font(.system(size: 15, weight: .semibold))
                Spacer()
                pill("Copier", symbol: "doc.on.doc", filled: true) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                    ui.copied = true; Store.log("rapport copied (board)")
                }
                pill("Fermer") { ui.rapport = nil; ui.copied = false }
            }
            if ui.copied { Text("Copié. Colle-le dans le message à ton manager.").font(.system(size: 11)).foregroundStyle(K.green) }
            ScrollView { Text(text).font(.system(size: 12)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .padding(18)
        .frame(width: 460).frame(maxHeight: 560)
        .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(white: 0.2), lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 24, y: 8)
        .padding(.top, 86).padding(.trailing, 24)
    }

    // MARK: top: title, day, projects, actions
    var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.dayTitle(now)).font(.system(size: 12)).foregroundStyle(K.gray2)
                Text("Tâches").font(.system(size: 24, weight: .semibold))
            }
            HStack(spacing: 4) {
                tab("Tous", ui.projet == nil) { ui.projet = nil }
                ForEach(projets, id: \.self) { p in tab(p, ui.projet == p) { ui.projet = p } }
            }
            .padding(3).background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 9))
            Spacer()
            pill("Dossier", symbol: "folder") { onFolder() }
            pill("Rapport du jour", symbol: "doc.text") { onReport() }
            pill("Tâche", symbol: "plus", filled: true) { ui.adding = true }
        }
    }

    // MARK: a column
    func column(_ s: Tache.Statut) -> some View {
        let list = items(s)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(Self.color(s)).frame(width: 3, height: 14)
                Text(s == .fait ? "Fait · 7 jours" : s.label).font(.system(size: 13, weight: .semibold))
                Text("\(list.count)").font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(K.gray2)
                    .padding(.horizontal, 6).frame(height: 18).background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 5))
                Spacer()
            }
            summary(s, list)
            if s == .aFaire, ui.adding { newCard }
            cards(list)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
        .background(Color(white: ui.target == s ? 0.1 : 0.07), in: RoundedRectangle(cornerRadius: 14))
        .modifier(DropOn(enabled: !still) { ids in
            for id in ids { if let t = taches.first(where: { $0.id == id }), t.statut != s { onMove(t, s) } }
        } targeted: { on in ui.target = on ? s : (ui.target == s ? nil : ui.target) })
    }

    func cards(_ list: [Tache]) -> some View {
        VStack(spacing: 8) {
            ForEach(list) { t in card(t) }
            if list.isEmpty { Text("—").foregroundStyle(Color(white: 0.3)).frame(maxWidth: .infinity).padding(.vertical, 18) }
        }
    }

    /// The line under each head: how many, and the one thing worth knowing about them.
    func summary(_ s: Tache.Statut, _ list: [Tache]) -> some View {
        let total = max(1, shown.count)
        let note: String = switch s {
        case .aFaire: { let old = list.filter { Self.days($0.cree, now) >= 3 }.count; return old > 0 ? "\(old) depuis 3 j+" : "" }()
        case .enCours: list.count > 3 ? "trop en même temps" : ""
        case .bloque: list.isEmpty ? "" : "à débloquer"
        case .fait: "\(list.filter { $0.fait == Store.day(now) }.count) aujourd'hui"
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(list.count)").font(.system(size: 20, weight: .semibold).monospacedDigit())
                Text(list.count == 1 ? "tâche" : "tâches").foregroundStyle(K.gray2)
                Spacer()
                if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(K.gray2) }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.16))
                    Capsule().fill(Self.color(s)).frame(width: g.size.width * CGFloat(list.count) / CGFloat(total))
                }
            }.frame(height: 4)
        }
        .padding(12)
        .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: a card
    func card(_ t: Tache) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t.titre).font(.system(size: 13, weight: .medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if let first = t.notes.split(separator: "\n").first, !first.isEmpty {
                Text(String(first)).font(.system(size: 11)).foregroundStyle(K.gray2).lineLimit(t.statut == .bloque ? 2 : 1)
            }
            HStack(spacing: 6) {
                Text(t.projet).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color(projet: t.projet))
                    .padding(.horizontal, 7).frame(height: 18)
                    .background(color(projet: t.projet).opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                Spacer()
                if t.statut == .fait {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(K.green)
                } else {
                    Image(systemName: "clock").font(.system(size: 10)).foregroundStyle(K.gray2)
                    Text("\(Self.days(t.cree, now)) j").font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Self.days(t.cree, now) >= 3 && t.statut == .aFaire ? K.amber : K.gray2)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(t.statut == .bloque ? K.red.opacity(0.35) : .clear, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .draggable(t.id)
        .contextMenu {
            ForEach(Self.columns.filter { $0 != t.statut }, id: \.self) { s in Button("Passer en « \(s.label) »") { onMove(t, s) } }
        }
    }

    var newCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Ce qu'il faut faire", text: $ui.draft).textFieldStyle(.plain).font(.system(size: 13, weight: .medium))
                .onSubmit { add() }
            HStack(spacing: 6) {
                Text(ui.projet ?? "perso").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(K.gray2)
                Spacer()
                pill("Annuler") { ui.adding = false; ui.draft = "" }
                pill("Ajouter", filled: true) { add() }
            }
        }
        .padding(12)
        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(K.blue.opacity(0.6), lineWidth: 1))
    }
    func add() {
        let t = ui.draft.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        onAdd(t, ui.projet ?? "perso"); ui.draft = ""; ui.adding = false
    }

    // MARK: small parts
    func tab(_ s: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? .white : K.gray2)
                .padding(.horizontal, 10).frame(height: 26)
                .background(on ? Color(white: 0.2) : .clear, in: RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.island)
    }
    func pill(_ s: String, symbol: String? = nil, filled: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(s).font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 12).frame(height: 30)
            .background(filled ? Color.white : Color(white: 0.13), in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(filled ? .black : .white)
        }.buttonStyle(.island)
    }

    static func days(_ day: String, _ now: Date) -> Int {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return 0 }
        return max(0, Calendar.current.dateComponents([.day], from: d, to: Calendar.current.startOfDay(for: now)).day ?? 0)
    }
    static func dayTitle(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM"
        let s = f.string(from: d)   // « jeudi 10 décembre »: only the first letter up
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Made-up cards for the `--render taches` picture (main.swift); never shown in the app.
    static let sample: [Tache] = {
        func t(_ n: Int, _ titre: String, _ p: String, _ s: Tache.Statut, _ cree: String, _ notes: String = "", fait: String? = nil) -> Tache {
            Tache(id: "ex-\(n).md", titre: titre, projet: p, statut: s, cree: cree, fait: fait, notes: notes)
        }
        return [
            t(1, "Envoyer le devis au client", "boutique", .aFaire, "2026-12-06", "Prix et délai de livraison."),
            t(2, "Photos des nouveaux produits", "boutique", .aFaire, "2026-12-09"),
            t(3, "Préparer la réunion de lundi", "perso", .aFaire, "2026-12-10", "Trois questions à poser."),
            t(4, "Page d'accueil : nouvelle version", "site", .enCours, "2026-12-08", "Hero et section prix."),
            t(5, "Board des tâches dans Wasla", "wasla", .enCours, "2026-12-10"),
            t(6, "Mise à jour du serveur", "site", .bloque, "2026-12-09", "En attente de l'accès."),
            t(7, "Facture de novembre", "perso", .fait, "2026-12-08", fait: "2026-12-10"),
            t(8, "Statut des sessions Claude", "wasla", .fait, "2026-12-09", fait: "2026-12-10"),
            t(9, "Traduction en arabe", "wasla", .fait, "2026-12-03", fait: "2026-12-05"),
        ]
    }()
}

final class KanbanUI: ObservableObject {
    @Published var projet: String? = nil
    @Published var adding = false
    @Published var draft = ""
    @Published var target: Tache.Statut? = nil
    @Published var rapport: String? = nil
    @Published var copied = false
}

/// The board with the model's live tasks: what the window shows.
struct BoardRoot: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: KanbanUI
    var body: some View {
        KanbanView(taches: m.taches, now: m.now,
                   onMove: { t, s in m.move(t, to: s) },
                   onAdd: { titre, projet in m.addTache(titre, projet: projet) },
                   onReport: {
                       let t = m.taches
                       Task.detached { let text = Rapport.make(taches: t); await MainActor.run { ui.rapport = text; ui.copied = false } }
                   },
                   onFolder: { NSWorkspace.shared.open(Taches.dir) },
                   ui: ui)
    }
}

/// Dropping a card on a column (left out of the picture: off screen it draws as a placeholder).
struct DropOn: ViewModifier {
    var enabled: Bool
    var drop: ([String]) -> Void
    var targeted: (Bool) -> Void
    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: String.self) { ids, _ in drop(ids); return true } isTargeted: { targeted($0) }
        } else { content }
    }
}

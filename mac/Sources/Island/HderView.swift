import SwiftUI

/// Which recording the notes window shows, and what he already did with it.
@MainActor
final class NotesUI: ObservableObject {
    @Published var folders: [URL] = []
    @Published var current: URL?
    @Published var note: HderNote?
    @Published var lines: [HderLine] = []
    @Published var added: Set<String> = []
    @Published var copied: String?
    @Published var showTranscript = false

    func open(_ d: URL?) {
        current = d; added = []; copied = nil
        note = d.flatMap(Hder.note(in:)); lines = d.map(Hder.lines(in:)) ?? []
    }
    func copy(_ s: String, tag: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string); copied = tag
    }
    static func label(_ d: URL) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmm"
        guard let date = f.date(from: d.lastPathComponent) else { return d.lastPathComponent }
        let o = DateFormatter(); o.locale = Locale(identifier: "fr_FR"); o.dateFormat = "EEEE d MMMM · HH:mm"
        let s = o.string(from: date)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

/// The notes of one recording, in the board's style: summary, actions (each can become a task),
/// questions to ask next, and the transcript.
struct NotesView: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: NotesUI

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) { content }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(white: 0.045))
        .foregroundStyle(.white)
        .font(.system(size: 13))
        .onChange(of: m.hder.phase) { _, p in if p == .done, ui.current == m.hder.dir { ui.open(ui.current) } }
    }

    var header: some View {
        HStack(alignment: .bottom, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(ui.current.map(NotesUI.label) ?? "Hder").font(.system(size: 12)).foregroundStyle(K.gray2)
                Text(ui.note?.titre ?? (ui.current == nil ? "Ma kayn 7ta tsjjil" : "Bla résumé")).font(.system(size: 24, weight: .semibold)).lineLimit(1)
            }
            Spacer()
            if !ui.folders.isEmpty {
                Menu {
                    ForEach(ui.folders, id: \.self) { d in Button(NotesUI.label(d) + (Hder.note(in: d).map { " — " + $0.titre } ?? "")) { ui.open(d) } }
                } label: { Label("Tsjilat", systemImage: "clock.arrow.circlepath") }
                .menuStyle(.borderlessButton).fixedSize()
            }
            if let d = ui.current { pill("Dossier", symbol: "folder") { NSWorkspace.shared.open(d) } }
            if let n = ui.note { pill(ui.copied == "all" ? "Copié ✓" : "Copier tout", symbol: "doc.on.doc", filled: true) { ui.copy(all(n), tag: "all") } }
        }
    }

    @ViewBuilder var content: some View {
        let busy = ui.current != nil && ui.current == m.hder.dir
        if busy, m.hder.phase == .summarizing {
            card { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Claude kaylekhkhes… (nos d9i9a ta d9i9a)").foregroundStyle(K.gray2) } }
        }
        if busy, case .failed(let why) = m.hder.phase {
            card {
                Text(why).foregroundStyle(K.amber).fixedSize(horizontal: false, vertical: true)
                if let d = ui.current, !ui.lines.isEmpty { pill("3awed l-résumé", symbol: "arrow.clockwise", filled: true) { m.hder.summarizeAgain(d) }.padding(.top, 8) }
            }
        }
        if let n = ui.note {
            card {
                section("Résumé", "text.alignleft", K.blue)
                Text(n.resume).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            card {
                HStack {
                    section("Actions · \(n.actions.count)", "checklist", K.green)
                    Spacer()
                    if !n.actions.isEmpty {
                        pill(n.actions.allSatisfy { ui.added.contains($0.quoi) } ? "Kolhom f l-board ✓" : "Kolhom → Tâches") {
                            for a in n.actions where !ui.added.contains(a.quoi) { m.addTache(a.quoi, projet: "perso"); ui.added.insert(a.quoi) }
                        }
                    }
                }
                if n.actions.isEmpty { Text("Ma kayn 7ta action.").foregroundStyle(K.gray2) }
                ForEach(n.actions, id: \.self) { a in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: ui.added.contains(a.quoi) ? "checkmark.circle.fill" : "circle").foregroundStyle(ui.added.contains(a.quoi) ? K.green : K.gray2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(a.quoi).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                if let q = a.qui, !q.isEmpty { chip(q, systemImage: "person") }
                                if let w = a.quand, !w.isEmpty { chip(w, systemImage: "calendar") }
                            }
                        }
                        Spacer(minLength: 8)
                        if !ui.added.contains(a.quoi) { pill("+ Tâche") { m.addTache(a.quoi, projet: "perso"); ui.added.insert(a.quoi) } }
                    }
                    .padding(.vertical, 4)
                }
            }
            card {
                section("Questions à poser · \(n.questions.count)", "questionmark.bubble", K.purple)
                ForEach(Array(n.questions.enumerated()), id: \.offset) { i, q in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(K.gray2).frame(width: 16, alignment: .trailing)
                        Text(q).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Spacer(minLength: 8)
                        Button { ui.copy(q, tag: "q\(i)") } label: {
                            Image(systemName: ui.copied == "q\(i)" ? "checkmark" : "doc.on.doc").foregroundStyle(ui.copied == "q\(i)" ? K.green : K.gray2)
                        }.buttonStyle(.island).help("Copier")
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        if !ui.lines.isEmpty {
            card {
                Button { ui.showTranscript.toggle() } label: {
                    HStack {
                        section("Transcription · \(ui.lines.count) morceaux", "waveform", K.gray2)
                        Spacer()
                        Image(systemName: ui.showTranscript ? "chevron.up" : "chevron.down").foregroundStyle(K.gray2)
                    }.contentShape(Rectangle())
                }.buttonStyle(.island)
                if ui.showTranscript || ui.note == nil {
                    ForEach(ui.lines) { l in TranscriptLine(line: l) }
                }
            }
        }
    }

    func all(_ n: HderNote) -> String {
        var s = "\(n.titre)\n\nRésumé\n\(n.resume)\n\nActions\n"
        s += n.actions.map { "- \($0.quoi)" + ($0.qui.map { " — \($0)" } ?? "") + ($0.quand.map { " (\($0))" } ?? "") }.joined(separator: "\n")
        s += "\n\nQuestions\n" + n.questions.map { "- \($0)" }.joined(separator: "\n")
        return s
    }

    // MARK: parts
    func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { c() }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.075), in: RoundedRectangle(cornerRadius: 14))
    }
    func section(_ s: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 14)
            Text(s).font(.system(size: 13, weight: .semibold))
        }
    }
    func chip(_ s: String, systemImage: String) -> some View {
        Label(s, systemImage: systemImage).font(.system(size: 11)).foregroundStyle(K.gray2)
            .padding(.horizontal, 7).frame(height: 20).background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 5))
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
}

/// One piece of the transcript: time, language, text (Arabic script to the right).
struct TranscriptLine: View {
    let line: HderLine
    var size: CGFloat = 13
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Hder.clock(line.at)).font(.system(size: 11).monospacedDigit()).foregroundStyle(K.gray2)
            Text(line.who == "autre" ? "autre · \(line.lang)" : line.lang).font(.system(size: 10, weight: .semibold))
                .foregroundStyle(line.who == "autre" ? K.amber : K.gray2)
                .padding(.horizontal, 5).frame(height: 16).background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 4))
            VStack(alignment: line.lang == "ar" ? .trailing : .leading, spacing: 3) {
                Text(line.text).font(.system(size: line.lang == "ar" ? size + 2 : size)).textSelection(.enabled)
                    .multilineTextAlignment(line.lang == "ar" ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
                // what plain whisper heard, to see whether the Darija model did better
                if let alt = line.alt {
                    Text("whisper: " + alt).font(.system(size: size - 2)).foregroundStyle(K.gray2).textSelection(.enabled)
                        .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: line.lang == "ar" ? .trailing : .leading)
        }
    }
}

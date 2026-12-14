import AppKit
import EventKit
import SwiftUI

/// « Fakkarni… » by voice: ⌃⌥R starts listening (Hder's dictation), ⌃⌥R again stops; Claude turns the
/// sentence (Darija, French, English, Arabic) into what + when; it goes into Apple's Reminders (so the
/// iPhone has it too) and Island brings it down from the notch at that time with « Fait / +10 min ».
@MainActor
final class VoiceReminder: ObservableObject {
    static let shared = VoiceReminder()
    struct Item: Codable, Identifiable, Equatable { var id = UUID(); var what: String; var at: Date }
    @Published var listening = false
    @Published var items: [Item] = []
    private let store = EKEventStore()
    private var timer: Timer?
    private let file = Store.dir.appendingPathComponent("voice-reminders.json")

    func start() {
        if let d = try? Data(contentsOf: file), let v = try? JSONDecoder().decode([Item].self, from: d) { items = v }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in onMain { self?.check() } }
    }

    func toggle(_ rec: HderRecorder) {
        if rec.recording { rec.stop(); return }
        listening = true
        rec.start(.dictee)
        SmartClip.shared.show(.init(kind: "voice", source: "vr", title: L.t("vrListen"), lines: [L.t("vrExample")], art: "d-mic", seconds: 5))
    }

    /// The dictation came back: make it a reminder.
    func heard(_ text: String) {
        listening = false
        SmartClip.shared.show(.init(kind: "voice", source: "vr", title: "« \(text) »", lines: [L.t("cpThinking")], art: "d-mic", seconds: 20))
        let now = Date()
        let f = ISO8601DateFormatter(); f.timeZone = .current; f.formatOptions = [.withInternetDateTime]
        let ask = """
        Maintenant : \(f.string(from: now)) (\(TimeZone.current.identifier)). Phrase dite (darija, français, anglais ou arabe) : « \(text) ». \
        Transforme-la en rappel. Réponds UNIQUEMENT le JSON {"quoi": "la chose à faire, courte, dans la langue de la phrase", "quand": "date ISO 8601 avec fuseau"}. \
        « l-3chiya » = 18h, « f sba7 » = 9h, « ghedda » = demain, « mn ba3d chi sa3a » = dans 1 h ; sans heure dite : dans 1 heure.
        """
        Task.detached {
            let r = VoiceReminder.askClaude(ask)
            await MainActor.run {
                guard let r, let what = r["quoi"] as? String, let q = r["quand"] as? String, let at = ISO8601DateFormatter().date(from: q) ?? f.date(from: q) else {
                    SmartClip.shared.show(.init(kind: "voice", source: "vr", title: L.t("vrFail"), lines: [text], art: "d-mic", seconds: 8)); return
                }
                self.add(what, at)
            }
        }
    }

    func add(_ what: String, _ at: Date) {
        items.append(Item(what: what, at: at)); save()
        let df = DateFormatter(); df.dateFormat = Calendar.current.isDateInToday(at) ? "HH:mm" : "EEE d MMM HH:mm"; df.locale = Locale(identifier: Prefs.shared.lang == .en ? "en" : "fr")
        SmartClip.shared.show(.init(kind: "voice", source: "vr", title: "✓ \(what)", lines: [df.string(from: at)], art: "d-calendar", tint: Color(red: 1, green: 0.62, blue: 0.2), seconds: 6))
        store.requestFullAccessToReminders { ok, _ in
            guard ok else { return }
            onMain {
                let r = EKReminder(eventStore: self.store)
                r.title = what
                r.calendar = self.store.defaultCalendarForNewReminders()
                r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                r.addAlarm(EKAlarm(absoluteDate: at))
                try? self.store.save(r, commit: true)
            }
        }
        Store.log("voice reminder at \(at)")
    }

    private func check() {
        let now = Date()
        for it in items where it.at <= now {
            items.removeAll { $0.id == it.id }
            SmartClip.shared.show(.init(kind: "reminder", source: it.id.uuidString, title: it.what, lines: [L.t("vrNow")],
                                        actions: [.init(title: L.t("vrDone"), icon: "checkmark") { SmartClip.shared.dismiss() },
                                                  .init(title: "+10 min", icon: "clock.arrow.circlepath") { self.add(it.what, Date().addingTimeInterval(600)) }],
                                        art: "d-calendar", tint: Color(red: 1, green: 0.62, blue: 0.2), seconds: 60))
            NSSound(named: "Glass")?.play()
        }
        save()
    }
    private func save() { if let d = try? JSONEncoder().encode(items) { try? d.write(to: file) } }

    /// One short question to Claude Code (his login), JSON back.
    nonisolated static func askClaude(_ prompt: String) -> [String: Any]? {
        guard let bin = Hder.claude else { return nil }
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = ["-p", "--model", "haiku", "--tools", "", "--setting-sources", "project", "--strict-mcp-config", "--no-session-persistence", "--disable-slash-commands", "--output-format", "json"]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.standardInput = inp; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        inp.fileHandleForWriting.write(Data(prompt.utf8)); try? inp.fileHandleForWriting.close()
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let t = o["result"] as? String,
              let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}") else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(t[a...b].utf8)) as? [String: Any]
    }
}

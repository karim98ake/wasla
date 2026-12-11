import EventKit
import Foundation

/// His meetings, from the Mac's Calendar (iCloud, Google… whatever accounts it holds). Read only.
/// Asked for only when he clicks « Connecter le calendrier ».
struct Meeting: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let link: URL?
}

@MainActor
final class Agenda: ObservableObject {
    @Published var status = EKEventStore.authorizationStatus(for: .event)
    @Published var meetings: [Meeting] = []
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    var allowed: Bool { status == .fullAccess }

    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func ask() {
        store.requestFullAccessToEvents { _, _ in
            Task { @MainActor in
                self.status = EKEventStore.authorizationStatus(for: .event)
                Store.log("calendar \(self.status == .fullAccess ? "allowed" : "refused")")
                self.refresh()
            }
        }
    }

    /// Today's and tomorrow's timed events that are not over.
    func refresh() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard allowed else { meetings = []; return }
        let now = Date(), end = Calendar.current.startOfDay(for: now).addingTimeInterval(2 * 86400)
        let events = store.events(matching: store.predicateForEvents(withStart: now.addingTimeInterval(-3 * 3600), end: end, calendars: nil))
        let m = events.filter { !$0.isAllDay && $0.endDate > now }.sorted { $0.startDate < $1.startDate }.map { e in
            Meeting(id: e.calendarItemIdentifier + "-\(Int(e.startDate.timeIntervalSince1970))", title: e.title ?? "Réunion",
                    start: e.startDate, end: e.endDate, link: e.url ?? Self.link(in: [e.location, e.notes].compactMap { $0 }.joined(separator: " ")))
        }
        if m != meetings { meetings = m }
    }

    /// A video-call link written in the place or the notes.
    static func link(in text: String) -> URL? {
        let pattern = #"https://[^\s<>"]*(meet\.google\.com|zoom\.us|teams\.microsoft\.com|teams\.live\.com|whereby\.com|webex\.com)[^\s<>"]*"#
        guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }
}

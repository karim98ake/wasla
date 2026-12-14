import Foundation

/// Morning and evening adhkar from Seen-Arabic/Morning-And-Evening-Adhkar-DB (MIT, Resources/Adhkar).
/// The text is shown exactly as the file has it; nothing here is typed by hand.
struct Dhikr: Decodable, Identifiable {
    let order: Int
    let content: String
    let count: Int
    let countDescription: String
    /// 0 = morning and evening, 1 = morning only, 2 = evening only.
    let type: Int
    var id: Int { order }
    enum CodingKeys: String, CodingKey { case order, content, count, type; case countDescription = "count_description" }
}

enum Adhkar {
    static let all: [Dhikr] = {
        guard let url = Bundle.main.url(forResource: "ar", withExtension: "json", subdirectory: "Adhkar"),
              let data = try? Data(contentsOf: url) else { return [] }
        return ((try? JSONDecoder().decode([Dhikr].self, from: data)) ?? []).sorted { $0.order < $1.order }
    }()
    static func list(sabah: Bool) -> [Dhikr] { all.filter { $0.type == 0 || $0.type == (sabah ? 1 : 2) } }
    /// The short ones (a line), for the tasbih while Claude works.
    static let short: [Dhikr] = all.filter { $0.content.count <= 60 }
}

/// Where he is in a reading: which list, which dhikr, how many times said.
struct AdhkarReader: Equatable {
    var sabah: Bool
    var index = 0
    var counted = 0
    var day = Store.day()
    var list: [Dhikr] { Adhkar.list(sabah: sabah) }
    var current: Dhikr? { index < list.count ? list[index] : nil }
    static func == (a: Self, b: Self) -> Bool { a.sabah == b.sabah && a.index == b.index && a.counted == b.counted && a.day == b.day }
}

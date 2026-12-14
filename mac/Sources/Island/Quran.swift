import AppKit
import CoreText

/// The Quran in Warsh 'an Nafi', from the King Fahd Complex (KFGQPC) package UthmanicWarsh_v2-1
/// (Resources/Quran, see Resources/SOURCES.md). Its text only renders right in its own font.
enum Quran {
    struct Aya: Identifiable {
        let id: Int
        let sura: Int
        let suraName: String
        let number: Int
        let text: String
        let firstPage: Int
        let lastPage: Int
    }

    static let pages = 604
    /// The font's PostScript name, registered for this process at launch.
    static let fontName = "kfgqpcwarshuthmanicscript-Re"

    static func registerFont() {
        guard let url = Bundle.main.url(forResource: "uthmanic_warsh_v21", withExtension: "ttf", subdirectory: "Quran") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    /// All 6,214 ayat, read once on first use.
    static let all: [Aya] = {
        guard let url = Bundle.main.url(forResource: "warsh", withExtension: "json", subdirectory: "Quran"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.compactMap { r in
            guard let id = r["id"] as? Int, let sura = r["sura_no"] as? Int, let n = r["aya_no"] as? Int,
                  let text = r["aya_text"] as? String else { return nil }
            // "85-86": an aya that runs over two pages
            let pages = "\(r["page"] ?? "")".split(separator: "-").compactMap { Int($0) }
            return Aya(id: id, sura: sura, suraName: (r["sura_name_ar"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                       number: n, text: text, firstPage: pages.first ?? 0, lastPage: pages.last ?? 0)
        }
    }()

    /// The ayat on a page of the 604-page Madina Warsh mushaf.
    static func page(_ p: Int) -> [Aya] { all.filter { $0.firstPage <= p && p <= $0.lastPage } }

    /// A page cut where suras start, so each start gets its name and the basmala.
    struct Segment: Identifiable {
        let id: Int
        let sura: String?       // "سورة البقرة" when a sura starts here
        let basmala: String?    // not before al-Fatiha (it is not counted in Warsh) nor at-Tawba
        let text: String
    }
    /// The basmala in this font's own spelling, taken from an-Naml 27:30.
    static let basmala: String = {
        guard let t = all.first(where: { $0.sura == 27 && $0.number == 30 })?.text, let r = t.range(of: "بِسْمِ") else { return "" }
        return String(t[r.lowerBound...]).components(separatedBy: "\u{00A0}").first ?? ""
    }()
    static func segments(_ ayat: [Aya]) -> [Segment] {
        var out: [Segment] = [], words: [String] = [], head: (String?, String?) = (nil, nil), first = ayat.first?.id ?? 0
        func flush() { if !words.isEmpty || head.0 != nil { out.append(Segment(id: first, sura: head.0, basmala: head.1, text: words.joined(separator: " "))) } }
        for a in ayat {
            if a.number == 1 {
                flush(); words = []; first = a.id
                head = ("سورة " + a.suraName, a.sura == 1 || a.sura == 9 ? nil : basmala)
            }
            words.append(a.text)
        }
        flush()
        return out
    }
}

import AppKit
import SwiftUI

/// Everything he copies, kept (texts, links, colours, code, images, files), newest first, pins on top.
/// Read every half second from the pasteboard's change count; saved in Application Support/Island/clipboard.
struct Clip: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case text, link, color, code, image, file }
    var id: String
    var kind: Kind
    var text: String          // the text, the link, the hex, the file path; "" for images
    var image: String?        // file name of the saved picture
    var app: String?
    var at: Date
    var pinned = false
}

@MainActor
final class Clipboard: ObservableObject {
    static let shared = Clipboard()
    @Published var items: [Clip] = []
    @Published var filter: Clip.Kind? = nil
    @Published var pinnedOnly = false
    @Published var query = ""
    /// Files parked on the island (the « plateau »): kept as paths, never copied.
    @Published var shelf: [URL] = []
    /// The last item copied back from the island, for a short « Copié ✓ ».
    @Published var flash: String?

    private var change = NSPasteboard.general.changeCount
    var ignoreNext = false
    private let dir = Store.dir.appendingPathComponent("clipboard")
    private var file: URL { dir.appendingPathComponent("items.json") }
    private let max = 200

    private init() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: file), let v = try? JSONDecoder().decode([Clip].self, from: d) { items = v }
        shelf = (UserDefaults.standard.stringArray(forKey: "n.shelf") ?? []).map(URL.init(fileURLWithPath:)).filter { FileManager.default.fileExists(atPath: $0.path) }
        let t = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in onMain { self?.poll() } }
        RunLoop.main.add(t, forMode: .common)
    }

    var shown: [Clip] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let v = items.filter { (filter == nil || $0.kind == filter) && (!pinnedOnly || $0.pinned) && (q.isEmpty || $0.text.lowercased().contains(q)) }
        return v.filter(\.pinned) + v.filter { !$0.pinned }
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != change else { return }
        change = pb.changeCount
        if ignoreNext { ignoreNext = false; return }
        // passwords from password managers mark themselves: never keep them
        let types = pb.types ?? []
        if types.contains(where: { ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"].contains($0.rawValue) }) { return }
        let app = NSWorkspace.shared.frontmostApplication?.localizedName
        var clip: Clip?
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let u = urls.first {
            clip = Clip(id: UUID().uuidString, kind: .file, text: u.path, app: app, at: Date())
        } else if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clip = Clip(id: UUID().uuidString, kind: Self.kind(of: s), text: s, app: app, at: Date())
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != Bundle.main.bundleIdentifier { SmartClip.shared.copied(s) }
        } else if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let name = UUID().uuidString + ".png"
            try? png.write(to: dir.appendingPathComponent(name))
            clip = Clip(id: UUID().uuidString, kind: .image, text: "\(Int(img.size.width))×\(Int(img.size.height))", image: name, app: app, at: Date())
        }
        guard let c = clip else { return }
        // the same text again moves to the top instead of doubling
        if let i = items.firstIndex(where: { $0.kind == c.kind && $0.kind != .image && $0.text == c.text }) {
            var old = items.remove(at: i); old.at = c.at; old.app = c.app; items.insert(old, at: 0)
        } else { items.insert(c, at: 0) }
        trim(); save()
    }

    static func kind(of s: String) -> Clip.Kind {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.range(of: #"^#?([0-9a-fA-F]{6}|[0-9a-fA-F]{3})$"#, options: .regularExpression) != nil { return .color }
        if !t.contains(" "), !t.contains("\n"), let u = URL(string: t), let sch = u.scheme, ["http", "https"].contains(sch) { return .link }
        if !t.contains("\n"), !t.contains(" "), t.contains("."), t.range(of: #"^[\w-]+(\.[\w-]+)+(/\S*)?$"#, options: .regularExpression) != nil, !t.hasSuffix(".") { return .link }
        let codey = ["{", "}", "=>", "();", "func ", "const ", "import ", "npx ", "git ", "$ ", "</", "def ", "&&", "--"]
        if codey.contains(where: t.contains) || t.hasPrefix("cd ") { return .code }
        return .text
    }

    func copy(_ c: Clip) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch c.kind {
        case .image: if let n = c.image, let img = NSImage(contentsOf: dir.appendingPathComponent(n)) { pb.writeObjects([img]) }
        case .file: pb.writeObjects([URL(fileURLWithPath: c.text) as NSURL])
        default: pb.setString(c.text, forType: .string)
        }
        // copying back moves it to the top without making a second copy
        change = pb.changeCount
        if let i = items.firstIndex(of: c) { var v = items.remove(at: i); v.at = Date(); items.insert(v, at: 0); save() }
        flash = c.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.flash == c.id { self?.flash = nil } }
    }
    func pin(_ c: Clip) { if let i = items.firstIndex(of: c) { items[i].pinned.toggle(); save() } }
    func remove(_ c: Clip) {
        if let n = c.image { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
        items.removeAll { $0.id == c.id }; save()
    }
    func clearUnpinned() {
        for c in items where !c.pinned { if let n = c.image { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) } }
        items.removeAll { !$0.pinned }; save()
    }
    func imageURL(_ c: Clip) -> URL? { c.image.map { dir.appendingPathComponent($0) } }

    private func trim() {
        while items.count > max, let i = items.lastIndex(where: { !$0.pinned }) { remove(items[i]) }
    }
    private func save() { if let d = try? JSONEncoder().encode(items) { try? d.write(to: file) } }

    // the plateau
    func park(_ urls: [URL]) {
        for u in urls where !shelf.contains(u) { shelf.insert(u, at: 0) }
        UserDefaults.standard.set(shelf.map(\.path), forKey: "n.shelf")
    }
    func unpark(_ u: URL) { shelf.removeAll { $0 == u }; UserDefaults.standard.set(shelf.map(\.path), forKey: "n.shelf") }

    static func color(_ hex: String) -> Color {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        let v = UInt64(h, radix: 16) ?? 0
        return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
}

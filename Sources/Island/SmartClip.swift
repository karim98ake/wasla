import AppKit
import CoreImage
import NaturalLanguage
import SwiftUI
import Translation

/// « Presse-papiers intelligent »: what was just copied gets ONE small card from the notch with the right
/// actions: a link → QR / open / clean; an amount → other currencies; a phone → WhatsApp / call; a sum →
/// its result; a colour → its swatch; a sentence in another language → its translation. Ignored, it leaves.
@MainActor
final class SmartClip: ObservableObject {
    static let shared = SmartClip()
    struct Action: Identifiable { let id = UUID(); let title: String; let icon: String; let run: () -> Void }
    struct Card: Identifiable, Equatable {
        let id = UUID()
        let kind: String        // link, money, phone, math, color, translate, email
        let source: String
        var title: String
        var lines: [String] = []
        var actions: [Action] = []
        var qr: NSImage? = nil
        var swatch: Color? = nil
        var art: String? = nil
        var tint: Color? = nil
        var seconds: Double = 6
        var file: URL? = nil
        static func == (a: Card, b: Card) -> Bool { a.id == b.id && a.title == b.title && a.lines == b.lines }
    }
    @Published var card: Card?
    @Published var hold = false
    @Published var enabled = UserDefaults.standard.object(forKey: "n.smartClip") as? Bool ?? true { didSet { UserDefaults.standard.set(enabled, forKey: "n.smartClip") } }
    private var rates: [String: Double] = [:]
    private var ratesDay = ""

    var art: String {
        switch card?.kind { case "link": "d-globe"; case "money": "d-chart"; case "phone": "d-phone"; case "math": "d-tasks"
        case "translate": "d-lang-ar"; case "email": "d-mail"; default: "d-clip" }
    }

    func copied(_ raw: String) {
        guard enabled else { return }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count < 2000 else { return }
        var c: Card?
        if let u = URL(string: s), let sch = u.scheme, ["http", "https"].contains(sch), !s.contains(" ") { c = link(u) }
        else if let m = money(s) { c = m }
        else if let ph = phone(s) { c = ph }
        else if s.contains("@"), !s.contains(" "), s.range(of: #"^[^@\s]+@[^@\s]+\.[a-z]{2,}$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            c = Card(kind: "email", source: s, title: s, actions: [Action(title: L.t("scWrite"), icon: "envelope.fill") { NSWorkspace.shared.open(URL(string: "mailto:\(s)")!) }])
        }
        else if let h = color(s) { c = h }
        else if let r = math(s) { c = r }
        else if s.split(separator: " ").count >= 3 { translate(s); return }
        if let c { show(c) }
    }

    func show(_ c: Card) {
        if Live.shared.quiet, c.kind != "presenting" { Live.shared.held += 1; return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { card = c }
        let id = c.id
        DispatchQueue.main.asyncAfter(deadline: .now() + c.seconds) { self.hide(id) }
    }
    private func hide(_ id: UUID) {
        guard card?.id == id else { return }
        if hold { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.hide(id) }; return }
        withAnimation(.easeOut(duration: 0.25)) { card = nil }
    }
    func dismiss() { withAnimation(.easeOut(duration: 0.2)) { card = nil } }
    func copy(_ s: String) {
        Clipboard.shared.ignoreNext = true
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        Files.shared.say(L.t("copied"))
        dismiss()
    }

    // MARK: detectors
    private func link(_ u: URL) -> Card {
        var clean: String?
        if var comps = URLComponents(url: u, resolvingAgainstBaseURL: false), let q = comps.queryItems {
            let kept = q.filter { !($0.name.hasPrefix("utm_") || ["fbclid", "gclid", "igshid", "si", "ref", "mc_cid", "mc_eid"].contains($0.name)) }
            if kept.count != q.count { comps.queryItems = kept.isEmpty ? nil : kept; clean = comps.url?.absoluteString }
        }
        var a = [Action(title: L.t("scOpen"), icon: "safari.fill") { NSWorkspace.shared.open(u) }]
        if let clean { a.append(Action(title: L.t("scClean"), icon: "wand.and.stars") { self.copy(clean) }) }
        return Card(kind: "link", source: u.absoluteString, title: u.host ?? u.absoluteString,
                    lines: [clean != nil ? L.t("scTracking") : u.absoluteString], actions: a, qr: Self.qr(u.absoluteString))
    }

    static func qr(_ s: String) -> NSImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(s.utf8), forKey: "inputMessage"); f.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: out)
        let img = NSImage(size: rep.size); img.addRepresentation(rep)
        return img
    }

    private static let symbols: [(String, String)] = [("€", "EUR"), ("$", "USD"), ("£", "GBP"), ("dh", "MAD"), ("mad", "MAD"), ("dhs", "MAD"), ("eur", "EUR"), ("euro", "EUR"), ("euros", "EUR"),
                                                      ("usd", "USD"), ("dollar", "USD"), ("dollars", "USD"), ("aed", "AED"), ("sar", "SAR"), ("gbp", "GBP"), ("usdt", "USD"), ("cad", "CAD"), ("try", "TRY")]
    private func money(_ s: String) -> Card? {
        let low = s.lowercased().replacingOccurrences(of: "\u{00a0}", with: " ")
        guard low.count < 40 else { return nil }
        let r = try? NSRegularExpression(pattern: #"^\s*([€$£]?)\s*([0-9][0-9 .,]*)\s*([a-z€$£]*)\s*$"#)
        guard let m = r?.firstMatch(in: low, range: NSRange(low.startIndex..., in: low)), m.numberOfRanges == 4 else { return nil }
        let pre = String(low[Range(m.range(at: 1), in: low)!]), num = String(low[Range(m.range(at: 2), in: low)!]), post = String(low[Range(m.range(at: 3), in: low)!])
        let unit = pre.isEmpty ? post : pre
        guard let code = Self.symbols.first(where: { $0.0 == unit })?.1 else { return nil }
        var n = num.replacingOccurrences(of: " ", with: "")
        if n.contains(",") && n.contains(".") { n = n.replacingOccurrences(of: ",", with: "") } else { n = n.replacingOccurrences(of: ",", with: ".") }
        guard let v = Double(n) else { return nil }
        var c = Card(kind: "money", source: s, title: Self.fmt(v, code))
        loadRates { [weak self] in
            guard let self, let from = self.rates[code] else { return }
            let targets = ["MAD", "EUR", "USD", "AED"].filter { $0 != code }
            let conv = targets.compactMap { t in self.rates[t].map { (t, v / from * $0) } }
            c.lines = conv.map { Self.fmt($0.1, $0.0) }
            c.actions = conv.prefix(3).map { t in Action(title: Self.fmt(t.1, t.0), icon: "doc.on.doc") { self.copy(String(format: "%.2f", t.1)) } }
            if self.card?.source == s || self.card == nil { self.show(c) }
        }
        return nil
    }
    static func fmt(_ v: Double, _ code: String) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = v < 100 ? 2 : 0; f.groupingSeparator = " "
        return "\(f.string(from: NSNumber(value: v)) ?? "\(v)") \(code)"
    }
    /// Rates against USD, once a day (open.er-api.com, free, no key).
    private func loadRates(_ done: @escaping () -> Void) {
        let day = String(Date().timeIntervalSince1970 / 86400)
        if !rates.isEmpty && ratesDay == day { done(); return }
        URLSession.shared.dataTask(with: URL(string: "https://open.er-api.com/v6/latest/USD")!) { d, _, _ in
            guard let d, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let r = o["rates"] as? [String: Double] else { return }
            onMain { self.rates = r; self.ratesDay = day; done() }
        }.resume()
    }

    private func phone(_ s: String) -> Card? {
        let digits = s.filter { $0.isNumber || $0 == "+" }
        guard s.count <= 22, digits.count >= 9, s.allSatisfy({ $0.isNumber || " +-.()".contains($0) }) else { return nil }
        var intl = digits
        if intl.hasPrefix("00") { intl = "+" + intl.dropFirst(2) }
        if intl.hasPrefix("0"), intl.count == 10 { intl = "+212" + intl.dropFirst() }   // Moroccan 06/07/05 numbers
        let wa = intl.filter(\.isNumber)
        return Card(kind: "phone", source: s, title: intl, actions: [
            Action(title: "WhatsApp", icon: "message.fill") { NSWorkspace.shared.open(URL(string: "https://wa.me/\(wa)")!) },
            Action(title: L.t("scCall"), icon: "phone.fill") { NSWorkspace.shared.open(URL(string: "tel:\(intl)")!) },
        ])
    }

    private func color(_ s: String) -> Card? {
        guard s.range(of: #"^#?([0-9a-fA-F]{6}|[0-9a-fA-F]{3})$"#, options: .regularExpression) != nil, s.hasPrefix("#") || s.count == 6 else { return nil }
        var h = s.replacingOccurrences(of: "#", with: "")
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard let v = Int(h, radix: 16) else { return nil }
        let r = (v >> 16) & 255, g = (v >> 8) & 255, b = v & 255
        let rgb = "rgb(\(r), \(g), \(b))"
        return Card(kind: "color", source: s, title: "#" + h.uppercased(), lines: [rgb], actions: [Action(title: rgb, icon: "doc.on.doc") { self.copy(rgb) }],
                    swatch: Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255))
    }

    private func math(_ s: String) -> Card? {
        let e = s.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "")
        guard e.count <= 60, e.range(of: #"^[0-9.+\-*/()%]+$"#, options: .regularExpression) != nil,
              e.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/%")) != nil, e.first?.isNumber == true || e.first == "(" else { return nil }
        guard let v = Self.eval(e) else { return nil }
        let nf = NumberFormatter(); nf.numberStyle = .decimal; nf.maximumFractionDigits = 4; nf.groupingSeparator = " "
        let out = nf.string(from: NSNumber(value: v)) ?? String(v)
        let raw = v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
        return Card(kind: "math", source: s, title: "= \(out)", lines: [s], actions: [Action(title: out, icon: "doc.on.doc") { self.copy(raw) }])
    }
    /// A small parser (+ − × ÷ % and brackets): NSExpression would crash on bad input.
    static func eval(_ s: String) -> Double? {
        var i = s.startIndex
        var pct = false     // the last number read was « N% »
        func peek() -> Character? { i < s.endIndex ? s[i] : nil }
        func num() -> Double? {
            if peek() == "(" { i = s.index(after: i); let v = expr(); guard peek() == ")" else { return nil }; i = s.index(after: i); return v }
            if peek() == "-" { i = s.index(after: i); return num().map { -$0 } }
            let st = i
            while let c = peek(), c.isNumber || c == "." { i = s.index(after: i) }
            guard var v = Double(s[st..<i]) else { return nil }
            pct = false
            if peek() == "%" { i = s.index(after: i); v /= 100; pct = true }
            return v
        }
        func term() -> Double? {
            guard var v = num() else { return nil }
            while let c = peek(), c == "*" || c == "/" { i = s.index(after: i); guard let r = num() else { return nil }; v = c == "*" ? v * r : (r == 0 ? .nan : v / r); pct = false }
            return v
        }
        func expr() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" {
                i = s.index(after: i); guard var r = term() else { return nil }
                if pct { r = v * r }      // « 350 + 10% » = 385, like a calculator
                v = c == "+" ? v + r : v - r
            }
            return v
        }
        guard let v = expr(), i == s.endIndex, v.isFinite else { return nil }
        return v
    }

    /// A sentence in another language than his: Apple's translation on the Mac (macOS 26), else a link.
    func translate(_ s: String, force: Bool = false) {
        let rec = NLLanguageRecognizer(); rec.processString(s)
        guard let lang = rec.dominantLanguage, force || (rec.languageHypotheses(withMaximum: 1)[lang] ?? 0) > 0.6 else { return }
        var mine: String = switch Prefs.shared.lang { case .fr: "fr"; case .en: "en"; case .ar, .dar: "ar" }
        let src = lang.rawValue.prefix(2)
        if force && src == mine.prefix(2) { mine = src == "fr" ? "en" : "fr" }
        guard force || (src != mine.prefix(2) && !(Prefs.shared.lang == .dar && src == "fr")) else { return }
        if #available(macOS 26.0, *) {
            Task {
                do {
                    let session = TranslationSession(installedSource: Locale.Language(identifier: String(src)), target: Locale.Language(identifier: mine))
                    let r = try await session.translate(s)
                    show(Card(kind: "translate", source: s, title: r.targetText, lines: [String(s.prefix(120))],
                              actions: [Action(title: L.t("scCopyT"), icon: "doc.on.doc") { self.copy(r.targetText) }]))
                } catch { offerLink(s, String(src), mine) }
            }
        } else { offerLink(s, String(src), mine) }
    }
    private func offerLink(_ s: String, _ from: String, _ to: String) {
        var c = URLComponents(string: "https://translate.google.com/")!
        c.queryItems = [.init(name: "sl", value: from), .init(name: "tl", value: to), .init(name: "text", value: s)]
        guard let u = c.url else { return }
        show(Card(kind: "translate", source: s, title: L.t("scTranslate"), lines: [String(s.prefix(120))],
                  actions: [Action(title: L.t("scTranslate"), icon: "character.bubble.fill") { NSWorkspace.shared.open(u) }]))
    }
}

/// The card under the notch.
struct SmartClipCard: View {
    @ObservedObject var sc = SmartClip.shared
    let card: SmartClip.Card
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if let q = card.qr {
                Image(nsImage: q).interpolation(.none).resizable().frame(width: 92, height: 92)
                    .padding(6).background(RoundedRectangle(cornerRadius: 12).fill(.white))
            } else if let c = card.swatch {
                RoundedRectangle(cornerRadius: 14).fill(c).frame(width: 64, height: 64).overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.3)))
            } else if let f = card.file {
                Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 60, height: 60)
                    .onDrag { NSItemProvider(contentsOf: f) ?? NSItemProvider() }
            } else { Art.icon(card.art ?? sc.art, 54) }
            VStack(alignment: .leading, spacing: 5) {
                Text(card.title).font(Fonts.t(card.kind == "translate" ? 16 : 20, .semibold)).foregroundStyle(.white).lineLimit(3)
                ForEach(card.lines.prefix(2), id: \.self) { Text($0).font(Fonts.t(12.5)).foregroundStyle(.white.opacity(0.75)).lineLimit(2) }
                HStack(spacing: 6) {
                    ForEach(card.actions) { a in
                        Button { a.run() } label: {
                            HStack(spacing: 5) { Image(systemName: a.icon); Text(a.title).lineLimit(1) }
                                .font(Fonts.t(12.5, .semibold)).foregroundStyle(.black).padding(.horizontal, 11).frame(height: 30)
                                .background(Capsule().fill(Color.white))
                        }.buttonStyle(.island)
                    }
                }.padding(.top, 2)
            }
            Spacer(minLength: 0)
            Button { sc.dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.14))).contentShape(Circle().inset(by: -6))
            }
                .buttonStyle(.island)
        }
        .padding(14)
        .frame(width: 520)
        .background(alignment: .leading) { if let t = card.tint { LinearGradient(colors: [t.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing).allowsHitTesting(false) } }
        .hover { sc.hold = $0 }
    }
}

import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import Vision
import CoreImage

/// « Outils »: every tool sorted in categories, so nothing gets lost. Pick a tool, drop files on it (or take the
/// tray's), set its one or two options, run. Results land beside the originals and in the tray.
@MainActor
final class ToolsUI: ObservableObject {
    static let shared = ToolsUI()
    enum Cat: String, CaseIterable { case files, images, pdf, media, capture, work
        var art: String { switch self { case .files: "d-folder"; case .images: "d-image"; case .pdf: "d-pdf"; case .media: "d-video"; case .capture: "d-screen"; case .work: "d-tasks" } }
        var word: String { switch self { case .files: "cFiles"; case .images: "cImages"; case .pdf: "cPdf"; case .media: "cMedia"; case .capture: "cCapture"; case .work: "cWork" } }
    }
    struct Tool: Identifiable, Hashable { let id: String; let cat: Cat; let art: String; let word: String
        var needsFiles: Bool { cat != .capture && cat != .work } }
    static let all: [Tool] = [
        Tool(id: "rename", cat: .files, art: "d-rename", word: "tRename"),
        Tool(id: "zip", cat: .files, art: "d-zip", word: "tZip"),
        Tool(id: "unzip", cat: .files, art: "d-folder", word: "tUnzip"),
        Tool(id: "paths", cat: .files, art: "d-clip", word: "tPaths"),
        Tool(id: "img-convert", cat: .images, art: "d-image", word: "tImgConvert"),
        Tool(id: "img-resize", cat: .images, art: "d-resize", word: "tResize"),
        Tool(id: "img-compress", cat: .images, art: "d-compress", word: "tCompress"),
        Tool(id: "img-cutout", cat: .images, art: "d-cutout", word: "tCutout"),
        Tool(id: "img-pdf", cat: .pdf, art: "d-pdf", word: "tImgPdf"),
        Tool(id: "pdf-merge", cat: .pdf, art: "d-merge", word: "tPdfMerge"),
        Tool(id: "pdf-img", cat: .pdf, art: "d-image", word: "tPdfImg"),
        Tool(id: "doc-pdf", cat: .pdf, art: "d-notes", word: "tDocPdf"),
        Tool(id: "vid-mp4", cat: .media, art: "d-video", word: "tMp4"),
        Tool(id: "vid-small", cat: .media, art: "d-compress", word: "tVidSmall"),
        Tool(id: "vid-gif", cat: .media, art: "d-gif", word: "tGif"),
        Tool(id: "to-mp3", cat: .media, art: "d-audio", word: "tMp3"),
        Tool(id: "cap-area", cat: .capture, art: "d-area", word: "area"),
        Tool(id: "cap-window", cat: .capture, art: "d-window", word: "window"),
        Tool(id: "cap-screen", cat: .capture, art: "d-screen", word: "screen"),
        Tool(id: "cap-record", cat: .capture, art: "d-record", word: "recordScreen"),
        Tool(id: "cap-ocr", cat: .capture, art: "d-notes", word: "tOcr"),
    ]
    @Published var cat: Cat = Cat(rawValue: UserDefaults.standard.string(forKey: "n.toolsCat") ?? "") ?? .files { didSet { UserDefaults.standard.set(cat.rawValue, forKey: "n.toolsCat"); tool = nil } }
    @Published var tool: Tool?
    @Published var inputs: [URL] = []
    @Published var renameBase = ""
    @Published var renameStart = 1
    @Published var imgFormat = "webp"
    @Published var done: [URL] = []
    @Published var running = false

    func pick(_ t: Tool) {
        switch t.id {
        case "cap-area": Files.shared.shot(.area)
        case "cap-window": Files.shared.shot(.window)
        case "cap-screen": Files.shared.shot(.full)
        case "cap-record": Files.shared.toggleRecording()
        case "cap-ocr": Files.shared.ocr()
        default: tool = t; inputs = []; done = []
        }
    }
    func add(_ urls: [URL]) { for u in urls where !inputs.contains(u) { inputs.append(u) } }
    func choose() {
        let o = NSOpenPanel(); o.allowsMultipleSelection = true; o.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        if o.runModal() == .OK { add(o.urls) }
    }

    func run() {
        guard let t = tool, !inputs.isEmpty else { return }
        let f = Files.shared, ins = inputs
        running = true; done = []
        func finish(_ out: [URL]) { done = out; running = false; Clipboard.shared.park(out); Store.log("tool \(t.id) \(ins.count) → \(out.count)") }
        switch t.id {
        case "rename": finish(rename(ins))
        case "zip": zip(ins) { finish($0) }
        case "unzip":
            let zips = ins.filter { $0.pathExtension.lowercased() == "zip" }
            var outs: [URL] = []
            for z in zips { let d = z.deletingPathExtension(); outs.append(d)
                Files.run("/usr/bin/ditto", ["-x", "-k", z.path, d.path]) { _ in } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(outs) }
        case "paths":
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ins.map(\.path).joined(separator: "\n"), forType: .string)
            done = ins; running = false; Files.shared.say("✓ \(ins.count) chemins copiés")
        case "img-convert": each(ins, ext: imgFormat == "jpg" ? "jpg" : imgFormat, title: imgFormat.uppercased())
        case "img-resize": each(ins, ext: "half", title: "−50 %")
        case "img-compress": each(ins, ext: "small", title: "JPEG 70")
        case "img-cutout": finish(ins.compactMap(cutout))
        case "img-pdf": f.makePDF(ins); running = false
        case "pdf-merge": finish(mergePDF(ins).map { [$0] } ?? [])
        case "pdf-img", "doc-pdf": each(ins, ext: t.id == "pdf-img" ? "png" : "pdf", title: t.id == "pdf-img" ? "PNG" : "PDF")
        case "vid-mp4": each(ins, ext: "mp4", title: "MP4")
        case "vid-small": each(ins, ext: "small.mp4", title: "720p")
        case "vid-gif": each(ins, ext: "gif", title: "GIF")
        case "to-mp3": each(ins, ext: "mp3", title: "MP3")
        default: running = false
        }
    }
    /// The converters already in Files (sips, cwebp, ffmpeg, PDFKit); their results go to the tray by themselves.
    private func each(_ ins: [URL], ext: String, title: String) {
        for u in ins { Files.shared.convert(u, Files.Target(ext: ext, title: title)) }
        running = false
    }

    /// « base-01.jpg, base-02.jpg… » in the same folder, in the order shown.
    func rename(_ ins: [URL]) -> [URL] {
        let base = renameBase.trimmingCharacters(in: .whitespaces).isEmpty ? "fichier" : renameBase.trimmingCharacters(in: .whitespaces)
        let width = max(2, String(renameStart + ins.count).count)
        var out: [URL] = []
        for (i, u) in ins.enumerated() {
            let n = String(format: "%0\(width)d", renameStart + i)
            var d = u.deletingLastPathComponent().appendingPathComponent("\(base)-\(n)").appendingPathExtension(u.pathExtension)
            var k = 2
            while FileManager.default.fileExists(atPath: d.path) && d != u { d = u.deletingLastPathComponent().appendingPathComponent("\(base)-\(n) \(k)").appendingPathExtension(u.pathExtension); k += 1 }
            if (try? FileManager.default.moveItem(at: u, to: d)) != nil {
                Clipboard.shared.unpark(u); out.append(d)
            }
        }
        inputs = out
        return out
    }
    func zip(_ ins: [URL], _ done: @escaping ([URL]) -> Void) {
        guard let first = ins.first else { return }
        let name = ins.count == 1 ? first.deletingPathExtension().lastPathComponent : "Archive \(ins.count) fichiers"
        var out = first.deletingLastPathComponent().appendingPathComponent("\(name).zip"), k = 2
        while FileManager.default.fileExists(atPath: out.path) { out = first.deletingLastPathComponent().appendingPathComponent("\(name) \(k).zip"); k += 1 }
        let target = out
        Files.run("/usr/bin/zip", ["-j", "-q", "-r", target.path] + ins.map(\.path)) { ok in onMain { done(ok ? [target] : []) } }
    }
    func mergePDF(_ ins: [URL]) -> URL? {
        let pdfs = ins.filter { $0.pathExtension.lowercased() == "pdf" }
        guard let first = pdfs.first else { return nil }
        let doc = PDFDocument()
        for u in pdfs { if let d = PDFDocument(url: u) { for i in 0..<d.pageCount { if let pg = d.page(at: i) { doc.insert(pg, at: doc.pageCount) } } } }
        var out = first.deletingLastPathComponent().appendingPathComponent("PDF fusionné.pdf"), k = 2
        while FileManager.default.fileExists(atPath: out.path) { out = first.deletingLastPathComponent().appendingPathComponent("PDF fusionné \(k).pdf"); k += 1 }
        return doc.write(to: out) ? out : nil
    }
    /// Removes the background (Vision's subject lifting, on the Mac): a PNG with transparency beside the original.
    func cutout(_ u: URL) -> URL? {
        guard let ci = CIImage(contentsOf: u) else { return nil }
        let req = VNGenerateForegroundInstanceMaskRequest()
        let h = VNImageRequestHandler(ciImage: ci)
        guard (try? h.perform([req])) != nil, let r = req.results?.first,
              let mask = try? r.generateMaskedImage(ofInstances: r.allInstances, from: h, croppedToInstancesExtent: true) else { return nil }
        let out = CIImage(cvPixelBuffer: mask)
        let rep = NSBitmapImageRep(ciImage: out)
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let dest = u.deletingLastPathComponent().appendingPathComponent(u.deletingPathExtension().lastPathComponent + " (détouré).png")
        return (try? png.write(to: dest)) != nil ? dest : nil
    }
}

struct ToolsTab: View {
    @ObservedObject var m: Model
    @ObservedObject var ui: NotchUI
    @ObservedObject var t = ToolsUI.shared
    @ObservedObject var p = Prefs.shared
    @ObservedObject var c = Clipboard.shared
    @ObservedObject var files = Files.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(ToolsUI.Cat.allCases, id: \.self) { k in
                    Button { withAnimation(p.spring) { t.cat = k } } label: {
                        HStack(spacing: 7) { Art.icon(k.art, 24).scaleEffect(t.cat == k ? 1.1 : 1); Text(L.t(k.word)).font(Fonts.t(13.5, .semibold)).lineLimit(1).fixedSize() }
                            .padding(.horizontal, 12).frame(height: 40)
                            .foregroundStyle(t.cat == k ? p.text : p.muted)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(t.cat == k ? p.tint.opacity(0.2) : p.card))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(t.cat == k ? p.tint.opacity(0.7) : .clear, lineWidth: 1.5))
                    }.buttonStyle(.island)
                }
                Spacer(minLength: 0)
            }
            Group {
                if t.cat == .work { WorkCards(m: m, ui: ui) }
                else { HStack(alignment: .top, spacing: 12) { grid; bench } }
            }
            .id(t.cat)
            .transition(.opacity.combined(with: .offset(y: 8)))
        }
    }

    var grid: some View {
        let tools = ToolsUI.all.filter { $0.cat == t.cat }
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(138 * p.scale), spacing: 10), count: 3), spacing: 10) {
            ForEach(Array(tools.enumerated()), id: \.element.id) { i, tool in
                Button { withAnimation(p.spring) { t.pick(tool) } } label: {
                    VStack(spacing: 8) {
                        Art.icon(tool.art, 58)
                        Text(L.t(tool.word)).font(Fonts.t(13, .semibold)).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity).frame(height: 122 * p.scale)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(t.tool == tool ? p.tint.opacity(0.18) : p.card))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(t.tool == tool ? p.tint : .clear, lineWidth: 2))
                    .overlay(alignment: .topTrailing) {
                        if tool.id == "cap-record", files.recording { Circle().fill(K.red).frame(width: 10, height: 10).padding(10) }
                    }
                }
                .buttonStyle(.island)
                .appearIn(Double(i) * 0.04)
            }
        }
        .frame(width: (138 * 3 + 20) * p.scale)
    }

    @ViewBuilder var bench: some View {
        Card(pad: 14) {
            if let tool = t.tool {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Art.icon(tool.art, 34)
                        Text(L.t(tool.word)).font(Fonts.t(17, .semibold))
                        Spacer()
                        if !c.shelf.isEmpty { Chip(label: "\(L.t("fromTray")) (\(c.shelf.count))", icon: "tray.full") { t.add(c.shelf) } }
                        Chip(label: L.t("choose"), icon: "folder") { t.choose() }
                    }
                    options(tool)
                    drop
                    HStack {
                        if let msg = files.message { Text(msg).font(Fonts.t(12.5)).foregroundStyle(p.tint).lineLimit(1) }
                        Spacer()
                        Button { t.run() } label: {
                            HStack(spacing: 8) { if t.running { ProgressView().controlSize(.small) }; Text(L.t("run")); Image(systemName: "arrow.right") }
                                .font(Fonts.t(14, .semibold)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 40)
                                .background(Capsule().fill(t.inputs.isEmpty ? p.muted.opacity(0.4) : p.tint))
                                .shadow(color: p.tint.opacity(t.inputs.isEmpty ? 0 : 0.5), radius: 10, y: 3)
                        }.buttonStyle(.island).disabled(t.inputs.isEmpty)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Art.icon(t.cat.art, 80).wobble()
                    Text(L.t("pickTool")).font(Fonts.t(15, .semibold))
                    Text(L.t("pickToolSub")).font(Fonts.t(12.5)).foregroundStyle(p.muted).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 380 * p.scale)
    }

    @ViewBuilder func options(_ tool: ToolsUI.Tool) -> some View {
        switch tool.id {
        case "rename":
            HStack(spacing: 8) {
                TextField(L.t("newName"), text: $t.renameBase).textFieldStyle(.plain).font(Fonts.t(14))
                    .padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 11).fill(p.card2))
                Text("-\(String(format: "%02d", t.renameStart))…").font(Fonts.n(13)).foregroundStyle(p.muted)
                Stepper("", value: $t.renameStart, in: 0...9999).labelsHidden()
            }
        case "img-convert":
            HStack(spacing: 6) { ForEach(["webp", "png", "jpg", "heic"], id: \.self) { f in Chip(label: f.uppercased(), on: t.imgFormat == f) { t.imgFormat = f } } }
        default: EmptyView()
        }
    }

    var drop: some View {
        Group {
            if t.inputs.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 24)).foregroundStyle(p.tint)
                    Text(L.t("drop")).font(Fonts.t(14, .semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.muted.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            } else {
                Scroller() {
                    VStack(spacing: 4) {
                        ForEach(Array(t.inputs.enumerated()), id: \.element) { i, u in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 22, height: 22)
                                Text(u.lastPathComponent).font(Fonts.t(12.5)).lineLimit(1).truncationMode(.middle)
                                if t.tool?.id == "rename" {
                                    Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(p.muted)
                                    Text("\(t.renameBase.isEmpty ? "fichier" : t.renameBase)-\(String(format: "%02d", t.renameStart + i)).\(u.pathExtension)").font(Fonts.t(12.5, .semibold)).foregroundStyle(p.tint).lineLimit(1)
                                }
                                Spacer()
                                if t.done.contains(u) { Image(systemName: "checkmark.circle.fill").foregroundStyle(K.green) }
                                Button { t.inputs.removeAll { $0 == u } } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(p.muted) }.buttonStyle(.island)
                            }
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 9).fill(p.card2))
                            .appearIn(Double(i) * 0.02)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            for pr in providers { _ = pr.loadObject(ofClass: URL.self) { url, _ in if let url { DispatchQueue.main.async { onMain { t.add([url]) } } } } }
            return true
        }
    }
}

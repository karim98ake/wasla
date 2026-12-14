import Vision
import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// The « Fichiers » tab: screenshots and screen recordings (macOS's own /usr/sbin/screencapture),
/// the tray of parked files, and converting them (sips, cwebp, ffmpeg, PDFKit).
/// Idea of the conversion menu taken from Atoll's ShelfConversionMatrix (GPL-3.0, idea only, no code).
@MainActor
final class Files: ObservableObject {
    static let shared = Files()
    enum Shot: String { case area, window, full }
    @Published var recording = false
    @Published var recStart: Date?
    @Published var withMic = false
    /// File path → what is being done to it ("WebP…").
    @Published var busy: [String: String] = [:]
    @Published var message: String?
    @Published var selected: Set<String> = []
    private var rec: Process?
    /// Captures go here: ~/Pictures/Island.
    let out: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Island")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    /// Closes the island before a capture (so it is not in the picture).
    var beforeCapture: (() -> Void)?

    private func stamp(_ ext: String) -> URL {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'à' HH.mm.ss"
        return out.appendingPathComponent("Capture \(f.string(from: Date())).\(ext)")
    }

    // MARK: screenshots and recordings
    /// Text from the screen: pick an area, its text (French, English, Arabic…) is copied, and a card offers the translation.
    func ocr() {
        beforeCapture?()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("island-ocr-\(UUID().uuidString).png")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Self.run("/usr/sbin/screencapture", ["-i", "-s", "-x", url.path]) { _ in
                guard FileManager.default.fileExists(atPath: url.path), let img = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = true
                if #available(macOS 13.0, *) { req.automaticallyDetectsLanguage = true }
                try? VNImageRequestHandler(cgImage: img).perform([req])
                let text = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                try? FileManager.default.removeItem(at: url)
                onMain {
                    guard !text.isEmpty else { self.say(L.t("ocrNone")); return }
                    Clipboard.shared.ignoreNext = true
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                    SmartClip.shared.show(.init(kind: "ocr", source: text, title: L.t("ocrCopied"), lines: [String(text.prefix(160))],
                                                actions: [.init(title: L.t("scTranslate"), icon: "character.bubble.fill") { SmartClip.shared.translate(text, force: true) }],
                                                art: "d-screen", seconds: 9))
                    Store.log("ocr \(text.count) chars")
                }
            }
        }
    }

    func shot(_ s: Shot) {
        beforeCapture?()
        let url = stamp("png")
        let args: [String] = switch s { case .area: ["-i", "-s", "-x"]; case .window: ["-i", "-w", "-x"]; case .full: ["-x"] }
        DispatchQueue.main.asyncAfter(deadline: .now() + (s == .full ? 0.5 : 0.35)) {
            Self.run("/usr/sbin/screencapture", args + [url.path]) { _ in
                onMain {
                    guard FileManager.default.fileExists(atPath: url.path) else { return }   // Esc cancels
                    Clipboard.shared.park([url])
                    // also on the clipboard, ready to paste
                    if let img = NSImage(contentsOf: url) { let pb = NSPasteboard.general; pb.clearContents(); pb.writeObjects([img, url as NSURL]) }
                    self.say("📸 \(url.lastPathComponent)")
                    Store.log("screenshot \(s.rawValue)")
                }
            }
        }
    }
    func toggleRecording() { recording ? stopRecording() : startRecording() }
    func startRecording() {
        beforeCapture?()
        let url = stamp("mov")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-v", "-k", "-x"] + (withMic ? ["-g"] : []) + [url.path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async { onMain {
                self.recording = false; self.recStart = nil; self.rec = nil
                // the file is written a moment after the process stops
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if FileManager.default.fileExists(atPath: url.path) { Clipboard.shared.park([url]); self.say("🎬 \(url.lastPathComponent)") }
                    else { self.say("Ma tsjjel walo — 3ti l-Island « Enregistrement d'écran » f Réglages macOS") }
                }
            } }
        }
        do { try p.run(); rec = p; recording = true; recStart = Date(); Store.log("screen recording start") }
        catch { say("Ma bdach: \(error.localizedDescription)") }
    }
    func stopRecording() {
        guard let p = rec, p.isRunning else { recording = false; return }
        p.interrupt()   // SIGINT: screencapture ends the movie cleanly
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if p.isRunning { p.terminate() } }
        Store.log("screen recording stop")
    }

    // MARK: the tray
    /// ⌘V or « Coller »: files from the clipboard, or a picture saved as PNG.
    func pasteIn() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            Clipboard.shared.park(urls); return
        }
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let u = stamp("png"); try? png.write(to: u); Clipboard.shared.park([u]); return
        }
        if let s = pb.string(forType: .string), !s.isEmpty {
            let u = stamp("txt"); try? s.write(to: u, atomically: true, encoding: .utf8); Clipboard.shared.park([u]); return
        }
        say("Clipboard khawi")
    }

    // MARK: converting
    struct Target: Hashable { let ext: String; let title: String }
    static func kind(_ u: URL) -> UTType? { UTType(filenameExtension: u.pathExtension.lowercased()) }
    static func targets(for u: URL) -> [Target] {
        let e = u.pathExtension.lowercased()
        guard let t = kind(u) else { return [] }
        var v: [Target] = []
        if t.conforms(to: .image) {
            v = [("png", "PNG"), ("jpg", "JPEG"), ("webp", "WebP"), ("heic", "HEIC"), ("pdf", "PDF")].filter { $0.0 != e && !(e == "jpeg" && $0.0 == "jpg") }.map { Target(ext: $0.0, title: $0.1) }
            v.append(Target(ext: "half", title: "−50 %"))
            v.append(Target(ext: "small", title: "Sghir (JPEG 70)"))
        } else if t.conforms(to: .pdf) {
            v = [Target(ext: "png", title: "PNG (kol page)"), Target(ext: "jpg", title: "JPEG (kol page)")]
        } else if t.conforms(to: .movie) || t.conforms(to: .video) {
            v = [("mp4", "MP4"), ("gif", "GIF"), ("mp3", "MP3 (son)"), ("m4a", "M4A (son)")].filter { $0.0 != e }.map { Target(ext: $0.0, title: $0.1) }
            v.append(Target(ext: "small.mp4", title: "MP4 sghir (720p)"))
        } else if t.conforms(to: .audio) {
            v = [("mp3", "MP3"), ("m4a", "M4A"), ("wav", "WAV")].filter { $0.0 != e }.map { Target(ext: $0.0, title: $0.1) }
        } else if t.conforms(to: .text) || ["rtf", "docx", "doc", "html", "md", "txt"].contains(e) {
            v = [Target(ext: "pdf", title: "PDF")]
        }
        return v
    }
    static func isImage(_ u: URL) -> Bool { kind(u)?.conforms(to: .image) == true }

    /// A free name beside the original: "photo.webp", else "photo 2.webp".
    private func dest(_ src: URL, _ ext: String, suffix: String = "") -> URL {
        let dir = src.deletingLastPathComponent(), base = src.deletingPathExtension().lastPathComponent + suffix
        var u = dir.appendingPathComponent("\(base).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = dir.appendingPathComponent("\(base) \(n).\(ext)"); n += 1 }
        // a folder we may not write into (a read-only place): use ~/Pictures/Island
        if !FileManager.default.isWritableFile(atPath: dir.path) { u = out.appendingPathComponent(u.lastPathComponent) }
        return u
    }

    func convert(_ src: URL, _ t: Target) {
        busy[src.path] = t.title + "…"
        let e = src.pathExtension.lowercased()
        let ff = "/opt/homebrew/bin/ffmpeg", cw = "/opt/homebrew/bin/cwebp"
        var steps: [(String, [String])] = []
        var result: URL
        switch t.ext {
        case "half":
            result = dest(src, e, suffix: " (50%)")
            let w = (NSImageRep(contentsOf: src)?.pixelsWide ?? 2000) / 2
            steps = [("/usr/bin/sips", ["--resampleWidth", "\(w)", src.path, "--out", result.path])]
        case "small":
            result = dest(src, "jpg", suffix: " (sghir)")
            steps = [("/usr/bin/sips", ["-s", "format", "jpeg", "-s", "formatOptions", "70", src.path, "--out", result.path])]
        case "webp":
            result = dest(src, "webp")
            if ["png", "jpg", "jpeg", "tif", "tiff"].contains(e) { steps = [(cw, ["-quiet", "-q", "85", src.path, "-o", result.path])] }
            else {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
                steps = [("/usr/bin/sips", ["-s", "format", "png", src.path, "--out", tmp.path]), (cw, ["-quiet", "-q", "85", tmp.path, "-o", result.path])]
            }
        case "pdf" where Self.isImage(src):
            result = dest(src, "pdf")
            makePDF([src], to: result); return
        case "pdf":
            result = dest(src, "pdf")
            docToPDF(src, to: result); return
        case "png" where Self.kind(src)?.conforms(to: .pdf) == true, "jpg" where Self.kind(src)?.conforms(to: .pdf) == true:
            pdfToImages(src, t.ext); return
        case "png", "jpg", "heic":
            result = dest(src, t.ext)
            let fmt = t.ext == "jpg" ? "jpeg" : t.ext
            if e == "webp" && t.ext != "png" {   // sips reads WebP: through PNG for the rest
                steps = [("/usr/bin/sips", ["-s", "format", fmt, src.path, "--out", result.path])]
            } else { steps = [("/usr/bin/sips", ["-s", "format", fmt, src.path, "--out", result.path])] }
        case "gif":
            result = dest(src, "gif")
            steps = [(ff, ["-y", "-loglevel", "error", "-i", src.path, "-vf", "fps=12,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse", result.path])]
        case "mp4":
            result = dest(src, "mp4")
            steps = [(ff, ["-y", "-loglevel", "error", "-i", src.path, "-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart", result.path])]
        case "small.mp4":
            result = dest(src, "mp4", suffix: " (720p)")
            steps = [(ff, ["-y", "-loglevel", "error", "-i", src.path, "-vf", "scale=-2:'min(720,ih)'", "-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", result.path])]
        case "mp3":
            result = dest(src, "mp3")
            steps = [(ff, ["-y", "-loglevel", "error", "-i", src.path, "-vn", "-c:a", "libmp3lame", "-q:a", "2", result.path])]
        case "m4a":
            result = dest(src, "m4a")
            steps = [(ff, ["-y", "-loglevel", "error", "-i", src.path, "-vn", "-c:a", "aac", "-b:a", "192k", result.path])]
        case "wav":
            result = dest(src, "wav")
            steps = [(ff, ["-y", "-loglevel", "error", "-i", src.path, "-vn", result.path])]
        default:
            busy[src.path] = nil; return
        }
        let r = result
        Self.chain(steps) { ok in
            onMain {
                self.busy[src.path] = nil
                if ok, FileManager.default.fileExists(atPath: r.path) { Clipboard.shared.park([r]); self.say("✓ \(r.lastPathComponent)") }
                else { self.say("Ma tbeddelch \(src.lastPathComponent) → \(t.title)") }
                Store.log("convert \(src.lastPathComponent) → \(t.ext) ok=\(ok)")
            }
        }
    }

    /// Several pictures (or one) into one PDF, a page each.
    func makePDF(_ images: [URL], to: URL? = nil) {
        guard let first = images.first else { return }
        let target = to ?? dest(first, "pdf", suffix: images.count > 1 ? " (\(images.count) pages)" : "")
        let doc = PDFDocument()
        for (i, u) in images.enumerated() { if let img = NSImage(contentsOf: u), let page = PDFPage(image: img) { doc.insert(page, at: i) } }
        busy[first.path] = nil
        if doc.pageCount > 0, doc.write(to: target) { Clipboard.shared.park([target]); say("✓ \(target.lastPathComponent)") } else { say("PDF ma tsawbch") }
    }
    private func pdfToImages(_ src: URL, _ ext: String) {
        defer { busy[src.path] = nil }
        guard let doc = PDFDocument(url: src) else { say("PDF ma t9rach"); return }
        var made: [URL] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox), scale: CGFloat = 2
            let img = page.thumbnail(of: NSSize(width: box.width * scale, height: box.height * scale), for: .mediaBox)
            guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let data = rep.representation(using: ext == "png" ? .png : .jpeg, properties: [.compressionFactor: 0.88]) else { continue }
            let u = dest(src, ext, suffix: "-\(i + 1)")
            if (try? data.write(to: u)) != nil { made.append(u) }
        }
        Clipboard.shared.park(made)
        say("✓ \(made.count) page(s)")
    }
    private func docToPDF(_ src: URL, to: URL) {
        defer { busy[src.path] = nil }
        let attr = (try? NSAttributedString(url: src, options: [:], documentAttributes: nil)) ?? NSAttributedString(string: (try? String(contentsOf: src, encoding: .utf8)) ?? "")
        let w: CGFloat = 595, h: CGFloat = 842, m: CGFloat = 50   // A4
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        tv.textContainerInset = NSSize(width: m, height: m)
        tv.textStorage?.setAttributedString(attr)
        tv.sizeToFit()
        let info = NSPrintInfo(dictionary: [.jobSavingURL: to])
        info.jobDisposition = .save
        info.paperSize = NSSize(width: w, height: h)
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        let op = NSPrintOperation(view: tv, printInfo: info)
        op.showsPrintPanel = false; op.showsProgressPanel = false
        if op.run(), FileManager.default.fileExists(atPath: to.path) { Clipboard.shared.park([to]); say("✓ \(to.lastPathComponent)") } else { say("PDF ma tsawbch") }
    }

    func say(_ s: String) {
        message = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if self?.message == s { self?.message = nil } }
    }

    nonisolated static func run(_ exe: String, _ args: [String], done: @escaping @Sendable (Bool) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { done($0.terminationStatus == 0) }
        do { try p.run() } catch { done(false) }
    }
    nonisolated static func chain(_ steps: [(String, [String])], done: @escaping @Sendable (Bool) -> Void) {
        guard let first = steps.first else { done(true); return }
        let rest = Array(steps.dropFirst())
        run(first.0, first.1) { ok in ok ? chain(rest, done: done) : done(false) }
    }
}

// MARK: - the tab

struct FilesTab: View {
    @ObservedObject var f = Files.shared
    @ObservedObject var c = Clipboard.shared
    @ObservedObject var p = Prefs.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            capture.frame(width: 270 * p.scale)
            tray
        }
        .frame(height: 300 * p.scale)
        .onPasteCommand(of: [.fileURL, .image, .png, .tiff, .plainText]) { _ in f.pasteIn() }
    }

    var capture: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                Text(L.t("capture")).font(Fonts.t(19, .semibold))
                HStack(spacing: 8) {
                    big("d-area", L.t("area")) { f.shot(.area) }
                    big("d-window", L.t("window")) { f.shot(.window) }
                    big("d-screen", L.t("screen")) { f.shot(.full) }
                }
                Button { f.toggleRecording() } label: {
                    HStack(spacing: 10) {
                        Circle().fill(K.red).frame(width: 12, height: 12).overlay(Circle().stroke(K.red.opacity(0.3), lineWidth: f.recording ? 7 : 0))
                        if f.recording, let s = f.recStart {
                            TimelineView(.periodic(from: .now, by: 1)) { c in Text("\(L.t("stopRec")) · \(Hder.clock(c.date.timeIntervalSince(s)))").font(Fonts.t(14, .semibold)) }
                        } else { Text(L.t("recordScreen")).font(Fonts.t(14, .semibold)) }
                        Spacer()
                    }
                    .padding(.horizontal, 14).frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(f.recording ? K.red.opacity(0.22) : p.card2))
                }.buttonStyle(.island)
                Chip(label: L.t("withMic"), on: f.withMic, icon: "mic.fill") { f.withMic.toggle() }
                Spacer(minLength: 0)
                Button { NSWorkspace.shared.open(f.out) } label: { Label("~/Pictures/Island", systemImage: "folder").font(Fonts.t(12)).foregroundStyle(p.muted) }.buttonStyle(.island)
            }
        }
    }
    func big(_ icon: String, _ label: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 7) { Art.icon(icon, 34); Text(label).font(Fonts.t(12, .semibold)).lineLimit(1) }
                .frame(maxWidth: .infinity).frame(height: 70)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(p.card2))
        }.buttonStyle(.island)
    }

    var tray: some View {
        Card(pad: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(L.t("tray")).font(Fonts.t(19, .semibold))
                    Text("\(c.shelf.count)").font(Fonts.n(13)).foregroundStyle(p.muted)
                    Spacer()
                    if let m = f.message { Text(m).font(Fonts.t(12.5)).foregroundStyle(p.tint).lineLimit(1).transition(.opacity) }
                    let imgs = c.shelf.filter { Files.isImage($0) && (f.selected.isEmpty || f.selected.contains($0.path)) }
                    if imgs.count > 1 { Chip(label: "PDF (\(imgs.count))", icon: "doc.richtext") { f.makePDF(imgs) } }
                    Chip(label: L.t("paste"), icon: "doc.on.clipboard") { f.pasteIn() }
                    if !c.shelf.isEmpty { Chip(label: L.t("clear"), icon: "xmark") { c.shelf.forEach { c.unpark($0) }; f.selected = [] } }
                }
                if c.shelf.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 26)).foregroundStyle(p.tint)
                        Text(L.t("drop")).font(Fonts.t(15, .semibold))
                        Text(L.t("dropSub2")).font(Fonts.t(12.5)).foregroundStyle(p.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(p.muted.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                } else {
                    Scroller(horizontal: true) {
                        LazyHStack(alignment: .top, spacing: 10) { ForEach(c.shelf, id: \.self) { u in item(u) } }
                    }
                }
            }
        }
    }

    func item(_ u: URL) -> some View {
        let sel = f.selected.contains(u.path)
        let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
        return VStack(spacing: 6) {
            ZStack {
                if Files.isImage(u), let img = NSImage(contentsOf: u) {
                    Color.clear.frame(width: 120, height: 92).background { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false) }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 72, height: 72).frame(width: 120, height: 92)
                }
                if let b = f.busy[u.path] {
                    RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.6)).frame(width: 120, height: 92)
                    VStack(spacing: 4) { ProgressView().controlSize(.small); Text(b).font(Fonts.t(11)) }.foregroundStyle(.white)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(sel ? p.tint : .clear, lineWidth: 2.5))
            Text(u.lastPathComponent).font(Fonts.t(11.5, .semibold)).lineLimit(1).truncationMode(.middle).frame(width: 124)
            HStack(spacing: 4) {
                Text(u.pathExtension.uppercased()).font(Fonts.t(10, .semibold)).padding(.horizontal, 5).padding(.vertical, 2).background(Capsule().fill(p.card2))
                Text(size).font(Fonts.t(10.5)).foregroundStyle(p.muted)
            }
            let ts = Files.targets(for: u)
            if !ts.isEmpty {
                PopButton(key: "conv-\(u.path)", items: { ts.map { t in Pop.Item(symbol: "arrow.triangle.2.circlepath", title: t.title, tint: p.tint) { f.convert(u, t) } } }) {
                    Text("→ " + L.t("convert")).font(Fonts.t(11.5, .semibold))
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(p.tint.opacity(0.22)))
                }
            }
        }
        .frame(width: 128)
        .contentShape(Rectangle())
        .onTapGesture { if sel { f.selected.remove(u.path) } else { f.selected.insert(u.path) } }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(u) }
        .onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }
        .contextMenu {
            Button(L.t("open")) { NSWorkspace.shared.open(u) }
            Button("Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            Button(L.t("copy")) { let pb = NSPasteboard.general; pb.clearContents(); pb.writeObjects([u as NSURL]) }
            Divider()
            Button(L.t("remove")) { c.unpark(u); f.selected.remove(u.path) }
        }
    }
}

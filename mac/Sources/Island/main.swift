import AppKit
import SwiftUI
import Combine

// `Island --render-notch <closed|home|clip|tools|cam|agents|quran|settings> <out.png>` draws the notch island
// over the day sky, off screen (checks it without touching the island he is using).
if CommandLine.arguments.dropFirst().first == "--render-notch", CommandLine.arguments.count > 3 {
    let a = CommandLine.arguments
    MainActor.assumeIsolated {
        Quran.registerFont(); Fonts.register(); Render.still = true
        let m = Model(), ui = NotchUI()
        ui.notch = CGSize(width: 185, height: 32); ui.menuBar = 24
        if let lang = ProcessInfo.processInfo.environment["ISLAND_LANG"].flatMap(Prefs.Lang.init(rawValue:)) { Prefs.shared.lang = lang }
        if a[2].hasPrefix("onboard") {
            Prefs.shared.onboarded = false
            Onboarding.shared.step = Onboarding.Step(rawValue: Int(a[2].dropFirst(7)) ?? 0) ?? .welcome
            Onboarding.shared.goals = ["sport", "focus"]
        } else if a[2].hasPrefix("adhkar") {
            m.reader = AdhkarReader(sabah: true, index: Int(a[2].dropFirst(6)) ?? 0, counted: 1)
            m.alert = Alert(kind: .adhkar, block: .rappels, text: "Adhkar s-sbah")
        } else if a[2].hasPrefix("smart:") {
            ui.open = false; SmartClip.shared.copied(String(a[2].dropFirst(6)))
        } else if a[2] == "copilot" {
            let c = Copilot.shared
            c.active = true; c.showing = true; c.ready = true; c.project = .init(path: "/x/ma-boutique"); c.topic = "Paiement COD et livraison"
            c.answer = "Oui: la commande passe en « confirmée » quand le livreur scanne, c'est dans orders/confirm.ts. Le délai est 48 h."
            c.ask = ["Chkoun ghadi ytesti l-flow dyal l-annulation?", "Wach l-livreur 3ndo l'app wla ghir SMS?", "Ch7al mn commande f nhar kat9leb?"]
            c.follow = ["Wach bghiti nzidou relance WhatsApp automatique?"]; c.lastSeconds = 2.4
            m.hder.lines = [HderLine(id: 1, at: 0, lang: "fr", text: "Bon, on commence par le paiement à la livraison.", who: "moi"),
                            HderLine(id: 2, at: 4, lang: "ar", text: "Wach l-commande katwelli confirmée mnin l-livreur kayscanni?", who: "autre")]
        } else if a[2] == "closed" { ui.open = false } else { ui.open = true; ui.tab = NotchUI.Tab(rawValue: a[2]) ?? .home }
        let size = CGSize(width: 1320, height: a[2] == "closed" ? 160 : a[2].hasPrefix("smart:") ? 260 : 700)
        let v = ZStack(alignment: .top) {
            // ISLAND_CLEAR=1: transparent picture of the island alone (landing page, kit)
            if ProcessInfo.processInfo.environment["ISLAND_CLEAR"] == nil {
                Art.backdrop("sky-day.jpg").frame(width: size.width, height: size.height, alignment: .bottom).clipped()
                Color.white.opacity(0.22).frame(height: 24).frame(maxHeight: .infinity, alignment: .top)
            }
            NotchRoot(m: m, ui: ui, size: size)
        }.frame(width: size.width, height: size.height)
        let r = ImageRenderer(content: v)
        r.scale = 2
        if let tiff = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: a[3]))
        }
    }
    exit(0)
}
// `Island --render <block> <out.png>` draws one pane to a picture and quits (checks a pane
// without touching the island he is using).
// The parking window goes back off-screen when the system drops it on a display (prints before/after for a
// plain window and for ParkingWindow; both invisible, alpha 0).
if CommandLine.arguments.dropFirst().first == "--test-parking" {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        let onScreen = NSPoint(x: 720, y: 324)
        let plain = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: 1100, height: 760), styleMask: [.borderless], backing: .buffered, defer: false)
        let parked = ParkingWindow.make()
        for w in [plain, parked] as [NSWindow] { w.alphaValue = 0; w.orderFront(nil); w.setFrameOrigin(onScreen) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        func on(_ w: NSWindow) -> Bool { NSScreen.screens.contains { $0.frame.intersects(w.frame) } }
        print("plain window on screen:", on(plain), "· parking window on screen:", on(parked), parked.frame.origin)
    }
    exit(0)
}
// Which file the adhan of Dohr…Isha plays (Réglages → Voix de l'adhan) and its length in seconds.
if CommandLine.arguments.dropFirst().first == "--adhan-source" {
    MainActor.assumeIsolated { print(Prefs.adhanFileNow?.path ?? "built-in", Int(Sound.duration(.adhan) ?? -1)) }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "--render", CommandLine.arguments.count > 3 {
    let args = CommandLine.arguments
    MainActor.assumeIsolated {
        Quran.registerFont()
        let m = Model()
        if args[2] == "kanban" {
            let r = ImageRenderer(content: KanbanView(taches: KanbanView.sample, now: Date(), still: true, ui: KanbanUI()).frame(width: 1180))
            r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: args[3]))
            }
            exit(0)
        }
        let pane: Pane = Block(rawValue: args[2]).map { .block($0) } ?? .alert
        if pane == .alert {
            m.alert = switch args[2] {
            case "alert-defis": Alert(kind: .defis, block: .defis, text: "Défis dyal l-youm")
            case "alert-sport": Alert(kind: .rappel, block: .rappels, text: "Riyada dyal l-youm", detail: "20 d9i9a: mchi, jri wla tmrin. Jism dyalek kaykhdem m3ak.", rappel: "sport")
            case "alert-adhkar": Alert(kind: .rappel, block: .rappels, text: "Adhkar s-sbah", detail: "Wa9thom daba, mn Fajr 7ta Dohr.", rappel: "adhkar-sabah")
            case let k where k.hasPrefix("adhkar-read"):   // adhkar-read-<index>: the reader on that dhikr
                Alert(kind: .adhkar, block: .rappels, text: "Adhkar s-sbah", rappel: "adhkar-sabah")
            default: Alert(kind: .tahfiz, block: .rappels, text: Rappels.tahfiz[3])
            }
        }
        if args[2].hasPrefix("adhkar-read") { m.reader = AdhkarReader(sabah: true, index: Int(args[2].split(separator: "-").last ?? "") ?? 0, counted: 1) }
        let r = ImageRenderer(content: PaneView(m: m, pane: pane, still: true).background(Color.black))
        r.scale = 2
        if let tiff = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: args[3]))
        }
    }
    exit(0)
}
// `Island --transcribe <sound file> [out folder]` cuts and writes it down as « Hder » does, and prints the lines.
if CommandLine.arguments.dropFirst().first == "--transcribe", CommandLine.arguments.count > 2 {
    let a = CommandLine.arguments
    MainActor.assumeIsolated {
        let out = a.count > 3 ? URL(fileURLWithPath: a[3]) : FileManager.default.temporaryDirectory.appendingPathComponent("hder-test")
        if Darija.installed, Darija.wanted {   // the same mix as a live recording, once the model is loaded
            Darija.shared.warm()
            for _ in 0..<120 where !Darija.shared.ready { Thread.sleep(forTimeInterval: 1) }
        }
        let t0 = Date()
        for l in HderRecorder.run(file: URL(fileURLWithPath: a[2]), into: out) {
            print("[\(Hder.clock(l.at))] (\(l.lang)) \(l.text)" + (l.alt.map { "\n        whisper: \($0)" } ?? ""))
        }
        print(String(format: "— %.1f s, pieces in %@", Date().timeIntervalSince(t0), out.path))
    }
    exit(0)
}
// `Island --bench <recording folder>`: each piece by plain whisper and by the Darija model, side by side.
if CommandLine.arguments.dropFirst().first == "--bench", CommandLine.arguments.count > 2 {
    let d = URL(fileURLWithPath: CommandLine.arguments[2])
    let pieces = ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    print("Darija installed:", Darija.installed)
    Darija.shared.warm()
    for p in pieces {
        let w = Hder.whisperOnly(p)
        var dar: (text: String, p: Double)? = nil
        for _ in 0..<60 { dar = Darija.shared.transcribe(p); if dar != nil { break }; Thread.sleep(forTimeInterval: 2) }
        let pick = Hder.transcribeBoth(p)
        print("\n\(p.lastPathComponent)\n  whisper (\(w?.1 ?? "-") p \(w.map { String(format: "%.2f", $0.2) } ?? "-")): \(w?.0 ?? "-")"
              + "\n  darija  (p \(dar.map { String(format: "%.2f", $0.p) } ?? "-")): \(dar.map { String($0.text.prefix(120)) } ?? "-")"
              + "\n  → \(pick?.2 == nil ? "whisper" : "darija")")
    }
    exit(0)
}
// `Island --parse-note <claude json>` checks the summary reader on a saved answer.
if CommandLine.arguments.dropFirst().first == "--parse-note", CommandLine.arguments.count > 2 {
    if let d = FileManager.default.contents(atPath: CommandLine.arguments[2]), let n = Hder.parse(d) {
        print("titre:", n.titre); print("actions:", n.actions.map(\.quoi)); print("questions:", n.questions.count)
    } else { print("ma fhemtch") }
    exit(0)
}
// `Island --taches` lists the tasks, `--move <file> <statut>` moves one, `--rapport` prints the day's
// report (ISLAND_TACHES_DIR=… points them at a test folder).
switch CommandLine.arguments.dropFirst().first {
case "--taches":
    for t in Taches.all() { print(t.statut.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0), t.projet, "·", t.titre, t.fait.map { "(fait \($0))" } ?? "") }
    exit(0)
case "--move":
    let a = CommandLine.arguments
    guard a.count > 3, let s = Tache.Statut(rawValue: a[3]), let t = Taches.all().first(where: { $0.id == a[2] }) else { print("usage: --move <file.md> a-faire|en-cours|bloque|fait"); exit(1) }
    Taches.move(t, to: s); exit(0)
case "--rapport":
    print(Rapport.make(taches: Taches.all())); exit(0)
default: break
}
// `Island --rappels [yyyy-mm-dd]` prints the day's reminder windows and quits.
if CommandLine.arguments.dropFirst().first == "--rappels" {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
    let day = CommandLine.arguments.count > 2 ? f.date(from: CommandLine.arguments[2]) ?? Date() : Date()
    for r in Rappels.today(day.addingTimeInterval(12 * 3600)) {
        print(r.id.padding(toLength: 14, withPad: " ", startingAt: 0), Model.clock(r.start), "→", Model.clock(r.end), r.nags ? "(3awed 7ta tdir)" : "")
    }
    exit(0)
}
// `Island --salat [yyyy-mm-dd]` prints the day's prayer times and quits (used to check them against the ministry).
if CommandLine.arguments.dropFirst().first == "--salat" {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
    let day = CommandLine.arguments.count > 2 ? f.date(from: CommandLine.arguments[2]) ?? Date() : Date()
    let raw = DateFormatter(); raw.dateFormat = "HH:mm:ss"
    for ((p, t), (_, r)) in zip(Salat.times(for: day), Salat.times(for: day, rounded: false)) { print(p.label.padding(toLength: 9, withPad: " ", startingAt: 0), Model.clock(t), raw.string(from: r)) }
    exit(0)
}

/// A panel that never takes focus from the editor: clicks work, the app in front stays in front.
/// It lets every click through except on the black shape (see `track`).
final class IslandPanel: NSPanel {
    init(_ view: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = view
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false               // the shadow is drawn by SwiftUI, around the shape only
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The first click on a panel that never becomes key must still press the button.
final class IslandHost: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The notch island's window: like IslandPanel, but it may take the keyboard (search, notes, + tâche)
/// without bringing the app forward.
final class NotchPanel: NSPanel {
    init(_ view: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = view
        isOpaque = false; backgroundColor = .clear; hasShadow = false; animationBehavior = .none
        level = .statusBar + 1
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false; hidesOnDeactivate = false; becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true; ignoresMouseEvents = true
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
final class NotchHost: NSHostingView<NotchRoot> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    var panel: IslandPanel!
    var host: IslandHost!
    var board: NSWindow?
    let notchUI = NotchUI()
    var notchPanel: NotchPanel!
    var notchHost: NotchHost!
    var wasInside = false
    let boardUI = KanbanUI()
    var bag = Set<AnyCancellable>()
    var monitors: [Any] = []
    let env = ProcessInfo.processInfo.environment
    // ISLAND_DEBUG=1: one line per pointer check on stderr (to prove hover works without moving his mouse)
    lazy var debug = env["ISLAND_DEBUG"] != nil
    var raw = 0, calls = 0, rails = 0, bulges = 0
    func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

    func applicationDidFinishLaunching(_ n: Notification) {
        Quran.registerFont()
        Fonts.register()
        host = IslandHost(rootView: IslandView(m: model, height: 800))
        host.sizingOptions = []
        panel = IslandPanel(host)
        place()
        notchHost = NotchHost(rootView: NotchRoot(m: model, ui: notchUI, size: CGSize(width: 1512, height: 820)))
        notchHost.sizingOptions = []
        notchPanel = NotchPanel(notchHost)
        placeNotch()
        applyPlacement()
        _ = Clipboard.shared; _ = SystemInfo.shared
        Prefs.shared.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { onMain { self?.applyPlacement() } } }.store(in: &bag)
        notchUI.$open.receive(on: DispatchQueue.main)
            .sink { [weak self] open in onMain { if !open, self?.notchPanel.isKeyWindow == true { self?.notchPanel.resignKey() } } }.store(in: &bag)
        Focus.shared.onDone = { [weak self] what in
            self?.model.notify(Alert(kind: .label, block: .taches, text: "\(what) · \(L.t("done"))"), for: 10, sound: .done)
        }

        // the pointer, wherever it goes: other apps' moves (global) and ours (local). Mouse moves need no permission.
        let moved: (NSEvent) -> Void = { [weak self] _ in onMain { self?.track() } }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { moved($0); return $0 }) { monitors.append(l) }
        // the island also grows and shrinks under a still pointer (an alert): check again after every change
        model.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in onMain { self?.track() } }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in onMain { self?.place(); self?.placeNotch() } }.store(in: &bag)
        model.openBoard = { [weak self] in self?.showBoard() }
        model.openNotes = { [weak self] d in self?.showNotes(d) }
        model.hder.onNote = { [weak self] d in self?.showNotes(d) }
        model.hder.onDictee = { [weak self] text in
            guard let self else { return }
            if VoiceReminder.shared.listening { VoiceReminder.shared.heard(text); return }
            if Paste.type(text) { self.model.show(Alert(kind: .label, block: .hder, text: "TLSSE9 ✓"), for: 2) }
            else { self.model.show(Alert(kind: .notice, block: .hder, text: "Copié · dir ⌘V", detail: "Bach ylsse9 bou7do f l-blasa dyal l-curseur, 3ti l-Island l-Accessibilité.", ask: "ax"), for: 20) }
            Store.log("dictee \(text.count) chars typed=\(Paste.trusted)")
        }
        model.hder.onWarning = { [weak self] w in self?.model.show(Alert(kind: .notice, block: .hder, text: "Hder", detail: w, ask: "screen"), for: 12) }
        HotKey.install()
        HotKey.action = { [weak self] in self?.model.hder.toggleDictee() }
        HotKey.ocr = { Files.shared.ocr() }
        HotKey.remind = { [weak self] in guard let self else { return }; VoiceReminder.shared.toggle(self.model.hder) }
        VoiceReminder.shared.start()
        NotchUI.shared = notchUI
        Messages.shared.start()
        Copilot.shared.rec = model.hder
        Live.shared.start(model)
        VolumeHUD.shared.start()
        AIWatch.shared.start()
        Files.shared.beforeCapture = { [weak self] in self?.notchUI.open = false; self?.notchPanel?.resignKey() }
        HotKey.clip = { [weak self] in guard let self else { return }
            if Prefs.shared.placement != .top { Prefs.shared.placement = .top }
            if self.notchUI.open, self.notchUI.tab == .clip { self.notchUI.open = false } else { self.notchUI.go(.clip) } }
        // the recorder's and the calendar's changes redraw the island too
        model.hder.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.model.objectWillChange.send() }.store(in: &bag)
        model.agenda.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.model.objectWillChange.send() }.store(in: &bag)
        NSApp.mainMenu = Self.menu()
        if env["ISLAND_BOARD"] != nil { showBoard() }
        if env["ISLAND_NOTES"] != nil { showNotes(nil) }

        // ISLAND_SHOW=sessions (or salat, quran…) keeps that pane open; ISLAND_ALERT=1 shows a finished session;
        // ISLAND_DEMO=1 opens, moves and closes on a timer (to check the motion by screenshots)
        if let b = env["ISLAND_SHOW"].flatMap(Block.init(rawValue:)) { model.pinned = true; model.hovered = b }
        if env["ISLAND_ALERT"] != nil { model.show(Alert(kind: .label, block: .sessions, text: "STORE-5B SALA"), for: 60) }
        if env["ISLAND_DEMO"] != nil { demo() }
        if let t = env["ISLAND_TAB"].flatMap(NotchUI.Tab.init(rawValue:)) { notchUI.pinned = true; notchUI.go(t) }
        if env["ISLAND_ADHAN"] != nil {   // the real adhan pane and recording, cut short by « Sekket »
            model.notify(Alert(kind: .adhan, block: .salat, text: "Adhan · Test", detail: Model.clock(Date())), for: 30, sound: .adhan)
        }
        if env["ISLAND_DEFIS"] != nil { model.notify(Alert(kind: .defis, block: .defis, text: "Défis dyal l-youm"), for: 60) }
        if env["ISLAND_RAPPEL"] != nil { model.notify(Alert(kind: .rappel, block: .rappels, text: "Adhkar l-3chiya", detail: "Wa9thom daba, mn l-3asr 7ta l-Maghrib."), for: 60) }
        if env["ISLAND_TAHFIZ"] != nil { model.notify(Alert(kind: .tahfiz, block: .rappels, text: Rappels.tahfiz[0]), for: 60) }
        if env["ISLAND_AYAH"] != nil, let aya = Quran.page(model.nextPage).first {
            model.notify(Alert(kind: .ayah, block: .quran, text: "Page \(model.nextPage) · \(aya.suraName)", detail: aya.text), for: 60)
        }
    }

    func applicationWillTerminate(_ n: Notification) { model.player.stop() }

    /// The notch island: a transparent strip across the top of the screen with the notch (else the main one).
    var notchScreen: NSScreen { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0] }
    func placeNotch() {
        let s = notchScreen, h: CGFloat = 820
        let f = NSRect(x: s.frame.minX, y: s.frame.maxY - h, width: s.frame.width, height: h)
        let nw = s.safeAreaInsets.top > 0 ? s.frame.width - (s.auxiliaryTopLeftArea?.width ?? 0) - (s.auxiliaryTopRightArea?.width ?? 0) : 0
        notchUI.notch = CGSize(width: nw, height: s.safeAreaInsets.top)
        notchUI.menuBar = s.frame.maxY - s.visibleFrame.maxY
        notchHost.rootView = NotchRoot(m: model, ui: notchUI, size: f.size)
        notchPanel.setFrame(f, display: true)
    }
    /// Top (notch) or the old right-edge rail, as chosen in Réglages.
    func applyPlacement() {
        if Prefs.shared.placement == .top {
            panel.orderOut(nil); notchPanel.orderFrontRegardless()
        } else {
            notchPanel.orderOut(nil); notchUI.open = false; panel.orderFrontRegardless()
        }
    }
    private var dragIn = false
    func trackNotch() {
        guard let np = notchPanel, np.isVisible else { return }
        let p = NSEvent.mouseLocation, f = np.frame
        let c = CGPoint(x: p.x - f.minX, y: f.maxY - p.y)
        let inside = f.contains(p) && (notchUI.hit.insetBy(dx: -4, dy: -4).contains(c) || notchUI.popHit.contains(c))
        np.ignoresMouseEvents = !inside
        Mouse.shared.move(inside ? c : nil)
        if inside {
            notchUI.pointIn()
            if model.alert != nil { model.pointInside() }
            // a file dragged onto the island opens the clipboard and its tray
            // (only when the button was already down as the pointer came in — a plain click on the island is not a drag)
            if !wasInside { dragIn = NSEvent.pressedMouseButtons & 1 != 0 }
            if dragIn, NSEvent.pressedMouseButtons & 1 != 0, !notchUI.open, model.alert == nil { notchUI.go(.files) }
        } else if wasInside || notchUI.open {
            notchUI.pointOut(keyWindow: np.isKeyWindow)
            if wasInside { model.pointAway() }
        }
        wasInside = inside
    }

    /// The island goes on the screen furthest to the right (the ASUS); with one screen, on that one.
    var screen: NSScreen { NSScreen.screens.max { $0.frame.maxX < $1.frame.maxX } ?? NSScreen.main! }

    /// A fixed strip down the right edge, under the menu bar. It never moves or resizes after this.
    func place() {
        let v = screen.visibleFrame
        let f = NSRect(x: screen.frame.maxX - K.canvasWidth, y: v.minY, width: K.canvasWidth, height: v.height)
        host.rootView = IslandView(m: model, height: f.height)
        panel.setFrame(f, display: true)
    }

    /// Where the pointer is, against the black shape: on the rail it opens the block beside it, inside the
    /// bulge it keeps it open, anywhere else it closes it. Only the shape takes clicks.
    /// The tasks board: a normal window (it takes the keyboard, for « + Tâche »), on the screen with the pointer.
    func showBoard() {
        if board == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = "Tâches"
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(white: 0.045, alpha: 1)
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 1100, height: 520)
            w.contentView = NSHostingView(rootView: BoardRoot(m: model, ui: boardUI).padding(.top, 12).background(Color(white: 0.045)))
            board = w
        }
        guard let w = board else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if !w.isVisible, let f = screen?.visibleFrame {
            let size = NSSize(width: min(1180, f.width - 80), height: min(760, f.height - 80))
            w.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height), display: false)
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        Store.log("board open")
    }

    var notes: NSWindow?
    let notesUI = NotesUI()
    /// The notes of a recording (the newest when nil): summary, actions, questions, transcript.
    func showNotes(_ d: URL?) {
        notesUI.folders = Hder.folders()
        notesUI.open(d ?? notesUI.folders.first)
        if notes == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 760),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.title = "Hder"
            w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = NSColor(white: 0.045, alpha: 1)
            w.isReleasedWhenClosed = false; w.minSize = NSSize(width: 640, height: 480)
            w.contentView = NSHostingView(rootView: NotesView(m: model, ui: notesUI).padding(.top, 12).background(Color(white: 0.045)))
            notes = w
        }
        guard let w = notes else { return }
        if !w.isVisible, let f = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            let size = NSSize(width: min(820, f.width - 80), height: min(760, f.height - 80))
            w.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height), display: false)
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// No menu bar shows for this app, but the menu still carries the keys: ⌘C ⌘V ⌘X ⌘A ⌘Z in the board, ⌘W to close it.
    static func menu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Sedd Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.submenu = appMenu; main.addItem(app)
        let edit = NSMenuItem(); let e = NSMenu(title: "Edit")
        e.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        e.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        e.addItem(.separator())
        e.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        e.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        e.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        e.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = e; main.addItem(edit)
        let win = NSMenuItem(); let wm = NSMenu(title: "Window")
        wm.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.submenu = wm; main.addItem(win)
        return main
    }

    func track() {
        if Prefs.shared.placement == .top { trackNotch(); return }
        guard let panel, panel.isVisible else { return }
        let p = NSEvent.mouseLocation, f = panel.frame
        if debug { raw += 1; if raw % 40 == 0 { log("moves seen=\(raw) pointer=\(Int(p.x)),\(Int(p.y)) strip=\(f)") } }
        // most moves are far away: nothing to work out unless something is open or the pointer is near
        guard f.insetBy(dx: -2, dy: -2).contains(p) || model.hovered != nil || !panel.ignoresMouseEvents else { return }
        let c = CGPoint(x: p.x - f.minX, y: f.maxY - p.y)
        let g = model.geo(top: K.topGap, maxHeight: f.height)
        let rail = CGRect(x: K.canvasWidth - K.railWidth, y: g.railTop, width: K.railWidth + 4, height: g.railH)
        let bulge = CGRect(x: K.canvasWidth - K.railWidth - g.bulgeW, y: g.bulgeY, width: g.bulgeW, height: g.bulgeH)
        let inRail = rail.contains(c)
        let inBulge = model.pane != nil && g.bulgeW > 1 && bulge.insetBy(dx: -6, dy: -6).contains(c)
        panel.ignoresMouseEvents = !(inRail || inBulge)
        if debug { calls += 1; if inRail { rails += 1 }; if inBulge { bulges += 1 }
            log("track calls=\(calls) inRail=\(rails) inBulge=\(bulges) hovered=\(model.hovered?.rawValue ?? "-") ignores=\(panel.ignoresMouseEvents)") }
        if inRail, let b = nearest(c.y - g.railTop) { model.pointAt(b) }
        else if inBulge { model.pointInside() }
        else { model.pointAway() }
    }

    func nearest(_ y: CGFloat) -> Block? {
        model.shown.compactMap { b in model.centers[b].map { (b, abs($0 - y)) } }.min { $0.1 < $1.1 }?.0
    }

    func demo() {
        model.pinned = true
        let steps: [(Double, () -> Void)] = [
            (1.0, { self.model.hovered = .salat }),
            (3.0, { self.model.hovered = .sessions }),
            (5.0, { self.model.hovered = .quran }),
            (7.0, { self.model.hovered = nil }),
            (9.0, { self.model.show(Alert(kind: .label, block: .sessions, text: "STORE-5B SALA"), for: 2.5) }),
        ]
        for (t, step) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + t) { step() } }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

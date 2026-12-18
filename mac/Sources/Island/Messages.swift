import AppKit
import SwiftUI
import WebKit

/// « Messages »: several WhatsApp numbers, Meta Business Suite, Facebook, Instagram, Gmail, Outlook, each one a web
/// page with its own isolated storage (so numbers never mix). Their notifications come to the notch with a reply box.
/// How it works (idea from MultiZap, MIT, github.com/victorandraad/MultiZap): Resources/Bridge/notify.js stands in
/// for the page's Web Notifications and posts each one to us. That file is plain JS so Windows (WebView2) reuses it.
struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: Kind
    var name: String
    enum Kind: String, Codable, CaseIterable {
        case whatsapp, business, facebook, instagram, gmail, outlook
        var url: URL { let s: String = switch self {
            case .whatsapp: "https://web.whatsapp.com"
            case .business: "https://business.facebook.com/latest/inbox/all"
            case .facebook: "https://www.facebook.com/messages"
            case .instagram: "https://www.instagram.com/direct/inbox/"
            case .gmail: "https://accounts.google.com/ServiceLogin?service=mail&continue=https%3A%2F%2Fmail.google.com%2Fmail%2Fu%2F0%2F%23inbox"
            case .outlook: "https://outlook.office.com/mail/" }
            return URL(string: s)! }
        var title: String { switch self {
            case .whatsapp: "WhatsApp"; case .business: "Meta Business"; case .facebook: "Facebook"
            case .instagram: "Instagram"; case .gmail: "Gmail"; case .outlook: "Outlook" } }
        var color: Color { switch self {
            case .whatsapp: Color(red: 0.15, green: 0.83, blue: 0.4); case .business, .facebook: Color(red: 0.09, green: 0.47, blue: 0.95)
            case .instagram: Color(red: 0.88, green: 0.19, blue: 0.42); case .gmail: Color(red: 0.92, green: 0.26, blue: 0.21)
            case .outlook: Color(red: 0.0, green: 0.47, blue: 0.83) } }
        var art: String { switch self { case .gmail, .outlook: "d-mail"; default: "d-msg" } }
    }
}

struct Incoming: Identifiable, Equatable {
    let id = UUID()
    let account: UUID
    let nid: String
    let title: String
    let body: String
    let at = Date()
}

/// A web view that takes the keyboard inside the notch panel.
final class IslandWebView: WKWebView {
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: Messages?
    init(_ t: Messages) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        let body = m.body as? [String: Any] ?? [:]
        let web = m.webView
        MainActor.assumeIsolated { target?.received(body, from: web) }
    }
}

@MainActor
final class Messages: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = Messages()
    @Published var accounts: [Account] = [] { didSet { save() } }
    @Published var unread: [UUID: Int] = [:]
    @Published var feed: [Incoming] = []
    @Published var toast: Incoming?
    /// Messages waiting their turn at the notch (« 1 / 3 »).
    @Published var pending: [Incoming] = []
    @Published var selected: UUID? { didSet { if let s = selected { answered[s] = Date() } } }
    /// When he last dealt with each account (replied from Island, opened it, or its unread went to 0).
    @Published var answered: [UUID: Date] = [:]
    /// Messages waiting more than 15 minutes for an answer.
    @Published var waiting: [Incoming] = []
    private var nudged: Set<UUID> = []
    private var waitTimer: Timer?
    @Published var reply = ""
    @Published var status: String?
    /// The toast stays while the pointer is on it or he types.
    var holdToast = false
    private var views: [UUID: IslandWebView] = [:]
    /// Memory each page uses (Mo), read every 5 minutes.
    @Published var memory: [UUID: Int] = [:]
    /// Économie: a page that is not on screen gets refreshed when it grows past 500 Mo or after 3 h
    /// (WhatsApp Web keeps growing; a refresh gives the memory back and it stays connected).
    @Published var economy = UserDefaults.standard.object(forKey: "n.economy") as? Bool ?? true {
        didSet { UserDefaults.standard.set(economy, forKey: "n.economy"); if economy { checkMemory() } }
    }
    private var loadedAt: [UUID: Date] = [:]
    private var memTimer: Timer?
    private var windows: [UUID: NSWindow] = [:]
    private var toastWork: DispatchWorkItem?
    private var activity: NSObjectProtocol?
    /// Off-screen window: the pages live here when not shown, so they stay connected.
    private lazy var parking = ParkingWindow.make()
    static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"
    private lazy var bridge: String = {
        Bundle.main.url(forResource: "notify", withExtension: "js", subdirectory: "Bridge").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }()

    override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: "n.accounts"), let a = try? JSONDecoder().decode([Account].self, from: d) { accounts = a }
        selected = accounts.first?.id
    }
    /// Starts every page (called once at launch, not in off-screen renders).
    func start() {
        waitTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in onMain { self?.checkWaiting() } }
        guard !accounts.isEmpty else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Messages stay connected")
        for a in accounts { _ = view(a.id) }
        memTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in onMain { self?.checkMemory() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkMemory() }
    }
    func checkMemory() {
        parking.parkIfVisible()
        for (id, v) in views {
            guard let pid = (v.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value, pid > 0 else { continue }
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            guard r == 0 else { continue }
            let mb = Int(info.ri_phys_footprint / 1_048_576)
            memory[id] = mb
            let hidden = v.window === parking && windows[id] == nil
            let busy = recordingTab == id || recordingVoice != nil || holdToast
            let age = Date().timeIntervalSince(loadedAt[id] ?? .distantPast)
            // WhatsApp sits at ~900 Mo normally, and a reload while a new phone is still syncing logs it out:
            // leave a fresh page alone for an hour, and only reload when it is really heavy.
            let heavy = mb > (account(id)?.kind == .whatsapp ? 2000 : 1500)
            if economy, hidden, !busy, age > 3600, heavy || age > 6 * 3600 {
                v.reload(); loadedAt[id] = Date()
                Store.log("messages economy reload \(account(id)?.kind.rawValue ?? "?") \(mb) Mo")
            }
        }
    }
    private func save() { if let d = try? JSONEncoder().encode(accounts) { UserDefaults.standard.set(d, forKey: "n.accounts") } }

    var total: Int { unread.values.reduce(0, +) }
    func account(_ id: UUID) -> Account? { accounts.first { $0.id == id } }

    func add(_ k: Account.Kind) {
        let n = accounts.filter { $0.kind == k }.count
        let a = Account(kind: k, name: n == 0 ? k.title : "\(k.title) \(n + 1)")
        accounts.append(a); selected = a.id
        if activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Messages stay connected") }
        _ = view(a.id)
        Store.log("messages add \(k.rawValue)")
    }
    /// Removes the account and its stored login.
    func remove(_ id: UUID) {
        views[id]?.removeFromSuperview(); views[id] = nil
        windows[id]?.close(); windows[id] = nil
        accounts.removeAll { $0.id == id }; unread[id] = nil
        if selected == id { selected = accounts.first?.id }
        WKWebsiteDataStore.remove(forIdentifier: id) { _ in }
        Store.log("messages remove")
    }
    func rename(_ id: UUID, _ name: String) { if let i = accounts.firstIndex(where: { $0.id == id }) { accounts[i].name = name } }

    func view(_ id: UUID) -> IslandWebView {
        if let v = views[id] { return v }
        let c = WKWebViewConfiguration()
        c.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
        c.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.userContentController.add(WeakHandler(self), name: "island")
        c.preferences.isElementFullscreenEnabled = true
        c.mediaTypesRequiringUserActionForPlayback = []
        let v = IslandWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760), configuration: c)
        v.customUserAgent = Self.safariUA
        v.navigationDelegate = self; v.uiDelegate = self
        v.allowsBackForwardNavigationGestures = true
        // WhatsApp Web & co. are laid out for a big window: a bit smaller, the whole page fits in the island
        v.pageZoom = 0.8
        if let a = account(id) { v.load(URLRequest(url: a.kind.url)) }
        views[id] = v; loadedAt[id] = Date()
        park(v)
        return v
    }
    func park(_ v: NSView) {
        guard let host = parking.contentView, v.superview !== host else { return }
        v.removeFromSuperview(); v.frame = host.bounds; v.autoresizingMask = [.width, .height]; host.addSubview(v)
    }
    /// Back to the account's own start page (Gmail: its sign-in, which goes straight to the inbox once logged in).
    func reload(_ id: UUID) { if let a = account(id) { views[id]?.load(URLRequest(url: a.kind.url)) } }

    /// A big normal window for long work in one account.
    func openWindow(_ id: UUID) {
        guard let a = account(id) else { return }
        if let w = windows[id] { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = a.name; w.isReleasedWhenClosed = false; w.center()
        let holder = NSView(frame: w.contentLayoutRect)
        w.contentView = holder
        let v = view(id); v.removeFromSuperview(); v.frame = holder.bounds; v.autoresizingMask = [.width, .height]; holder.addSubview(v)
        windows[id] = w
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; self.windows[id] = nil; if let v = self.views[id] { self.park(v) } }
        }
        w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: from the pages
    func received(_ b: [String: Any], from web: WKWebView?) {
        guard let web, let id = views.first(where: { $0.value === web })?.key else { return }
        switch b["type"] as? String {
        case "notify":
            let inc = Incoming(account: id, nid: b["id"] as? String ?? "", title: b["title"] as? String ?? "", body: b["body"] as? String ?? "")
            feed.insert(inc, at: 0); if feed.count > 80 { feed.removeLast() }
            show(inc)
            Store.log("messages notify \(account(id)?.kind.rawValue ?? "?")")
        case "unread":
            let n = b["n"] as? Int ?? 0
            if n == 0 { answered[id] = Date() }
            unread[id] = n
            checkWaiting()
        default: break
        }
    }
    /// Every minute: what still waits after 15 min, and one nudge from the notch the first time it crosses.
    func checkWaiting() {
        let now = Date()
        let w = feed.filter { inc in
            now.timeIntervalSince(inc.at) > 15 * 60 && now.timeIntervalSince(inc.at) < 12 * 3600
                && inc.at > (answered[inc.account] ?? .distantPast) && (unread[inc.account] ?? 1) > 0
        }
        if w.map(\.id) != waiting.map(\.id) { withAnimation(.spring) { waiting = w } }
        let new = w.filter { !nudged.contains($0.id) }
        guard !new.isEmpty else { return }
        new.forEach { nudged.insert($0.id) }
        let byApp = Dictionary(grouping: w) { account($0.account)?.kind.title ?? "?" }.map { "\($0.key) \($0.value.count)" }.joined(separator: " · ")
        let first = w.first.flatMap { account($0.account) }
        SmartClip.shared.show(.init(kind: "waiting", source: "waiting", title: String(format: L.t("waitTitle"), w.count), lines: [byApp, w.prefix(2).map { "\($0.title): \($0.body)" }.joined(separator: " — ")],
                                    actions: [.init(title: L.t("lvSee"), icon: "bubble.left.and.bubble.right.fill") { self.selected = w.first?.account; NotchUI.shared?.go(.messages) },
                                              .init(title: L.t("waitLater"), icon: "clock") { w.forEach { self.nudged.insert($0.id) } }],
                                    art: first?.kind.art ?? "d-msg", tint: first?.kind.color, seconds: 12))
    }

    func show(_ inc: Incoming) {
        if Live.shared.quiet { Live.shared.held += 1; return }
        pending.append(inc); if pending.count > 9 { pending.removeFirst() }
        if toast == nil { reply = ""; toast = pending.first }
        NSSound(named: "Tink")?.play()
        scheduleHide(9)
    }
    func scheduleHide(_ s: Double) {
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.holdToast || !self.reply.isEmpty { self.scheduleHide(4) } else { self.toast = nil; self.pending = [] }
        }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }

    // MARK: voice notes
    @Published var recordingVoice: UUID?
    @Published var voiceStart: Date?
    /// Account whose open conversation is being recorded from the Messages tab.
    @Published var recordingTab: UUID?
    func voice(_ inc: Incoming, _ action: String) {
        if action == "start" { holdToast = true }
        voiceJS(inc.account, inc.nid, action) { s in
            switch s {
            case "recording": withAnimation(.spring) { self.recordingVoice = inc.id; self.voiceStart = Date() }
            case "sent": self.recordingVoice = nil; self.holdToast = false; self.status = "✓ \(L.t("voiceSent"))"; self.answered[inc.account] = Date(); self.next()
            case "cancelled": self.recordingVoice = nil; self.holdToast = false
            default: self.recordingVoice = nil; self.holdToast = false; self.status = L.t("voiceFail"); self.selected = inc.account
            }
        }
    }
    /// Same voice note, in the conversation already open in the Messages tab.
    func voiceTab(_ account: UUID, _ action: String) {
        voiceJS(account, "", action) { s in
            switch s {
            case "recording": withAnimation(.spring) { self.recordingTab = account; self.voiceStart = Date() }
            case "sent": self.recordingTab = nil; self.status = "✓ \(L.t("voiceSent"))"; self.answered[account] = Date()
            case "cancelled": self.recordingTab = nil
            default: self.recordingTab = nil; self.status = L.t(action == "start" ? "voiceOpenChat" : "voiceFail")
            }
        }
    }
    private func voiceJS(_ account: UUID, _ nid: String, _ action: String, _ done: @escaping (String?) -> Void) {
        guard let v = views[account] else { return }
        v.callAsyncJavaScript("return await window.__island.voice(id, action)", arguments: ["id": nid, "action": action], in: nil, in: .page) { [weak self] r in
            MainActor.assumeIsolated {
                guard let self else { return }
                let s = (try? r.get()) as? String
                done(s)
                Store.log("messages voice \(action) → \(s ?? "error")")
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.status = nil }
            }
        }
    }

    // MARK: to the pages
    /// Types the answer into the conversation the notification came from and sends it.
    func send(_ inc: Incoming, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let v = views[inc.account] else { return }
        v.callAsyncJavaScript("return await window.__island.reply(id, text)", arguments: ["id": inc.nid, "text": t], in: nil, in: .page) { [weak self] r in
            MainActor.assumeIsolated {
                guard let self else { return }
                let s = (try? r.get()) as? String
                if s == "sent" { self.status = "✓ \(L.t("sent"))"; self.answered[inc.account] = Date(); self.checkWaiting(); self.next() }
                else { self.status = L.t("notSent"); self.selected = inc.account }
                Store.log("messages reply \(s ?? "error")")
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.status = nil }
            }
        }
    }
    /// « Plus tard »: the next waiting message, or close.
    func next() {
        reply = ""
        if let t = toast { pending.removeAll { $0.id == t.id } }
        toast = pending.first
        if toast != nil { scheduleHide(9) }
    }
    /// Opens that conversation in its page.
    func open(_ inc: Incoming) {
        selected = inc.account; toast = nil; pending = []
        views[inc.account]?.evaluateJavaScript("window.__island && window.__island.open(\(jsString(inc.nid)))")
    }
    private func jsString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(data: d, encoding: .utf8)!.dropFirst().dropLast())
    }

    // MARK: web view delegates: links that open a new window go to the browser
    /// Sites of the accounts themselves (and their sign-in pages): they stay inside the island.
    static let own = ["whatsapp.com", "facebook.com", "instagram.com", "google.com", "office.com", "live.com", "microsoft.com", "microsoftonline.com", "messenger.com", "outlook.com"]
    static func isOwn(_ u: URL?) -> Bool { guard let h = u?.host else { return false }; return own.contains { h == $0 || h.hasSuffix("." + $0) } }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        guard let u = a.request.url else { return nil }
        // « Sign in » on Gmail/Outlook opens a new tab: load it here, else he logs in in Brave and the island never sees it
        if Self.isOwn(u) { w.load(URLRequest(url: u)) } else { NSWorkspace.shared.open(u) }
        return nil
    }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if a.navigationType == .linkActivated, let u = a.request.url, u.host != nil, !Self.isOwn(u) {
            NSWorkspace.shared.open(u); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        // WebKit's own « allow the microphone? » sheet opens on the hidden page and is never seen,
        // so a voice note never starts: the microphone is granted to the accounts' own pages, the camera still asks.
        decisionHandler(type == .microphone ? .grant : .prompt)
    }
}

// MARK: - showing a page inside the notch

struct WebSlot: NSViewRepresentable {
    let id: UUID
    func makeNSView(context: Context) -> NSView { let v = NSView(); attach(v); return v }
    func updateNSView(_ v: NSView, context: Context) { attach(v) }
    private func attach(_ v: NSView) {
        let w = Messages.shared.view(id)
        for s in v.subviews where s !== w { Messages.shared.park(s) }
        if w.superview !== v { w.removeFromSuperview(); w.frame = v.bounds; w.autoresizingMask = [.width, .height]; v.addSubview(w) }
    }
    static func dismantleNSView(_ v: NSView, coordinator: ()) { for s in v.subviews { Messages.shared.park(s) } }
}

struct MessagesTab: View {
    @ObservedObject var ms = Messages.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Card(pad: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(L.t("accounts")).font(Fonts.t(16, .semibold)); Spacer(); addMenu }
                    ForEach(ms.accounts) { a in row(a) }
                    if ms.accounts.isEmpty { Text(L.t("noAccounts")).font(Fonts.t(12.5)).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
                    Spacer(minLength: 6)
                    if !ms.accounts.isEmpty {
                        Button { ms.economy.toggle() } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "leaf.fill").foregroundStyle(ms.economy ? Color.green : p.muted)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(L.t("economy")).font(Fonts.t(12.5, .semibold))
                                    Text(L.t(ms.economy ? "economyOn" : "economyOff")).font(Fonts.t(10.5)).foregroundStyle(p.muted).lineLimit(1)
                                }
                                Spacer()
                                Capsule().fill(ms.economy ? Color.green : Color(white: 0.3)).frame(width: 30, height: 18)
                                    .overlay(Circle().fill(.white).padding(2), alignment: ms.economy ? .trailing : .leading)
                            }
                            .padding(.horizontal, 8).frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(p.card2))
                        }.buttonStyle(.island)
                    }
                    if !ms.feed.isEmpty {
                        Text(L.t("latest")).font(Fonts.t(11.5, .semibold)).foregroundStyle(p.muted)
                        ForEach(ms.feed.prefix(4)) { inc in
                            Button { ms.open(inc) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(inc.title).font(Fonts.t(12, .semibold)).lineLimit(1)
                                    Text(inc.body).font(Fonts.t(11.5)).foregroundStyle(p.muted).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.island)
                        }
                    }
                }
            }
            .frame(width: 250 * p.scale)
            if let id = ms.selected, let a = ms.account(id) {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Circle().fill(a.kind.color).frame(width: 9, height: 9)
                        Text(a.name).font(Fonts.t(14, .semibold))
                        if let s = ms.status { Text(s).font(Fonts.t(12)).foregroundStyle(p.tint).lineLimit(1) }
                        Spacer()
                        if a.kind == .whatsapp { VoiceBar(account: id, tint: a.kind.color) }
                        Chip(label: L.t("reload"), icon: "arrow.clockwise") { ms.reload(id) }
                        Chip(label: L.t("bigWindow"), icon: "macwindow") { ms.openWindow(id) }
                    }
                    Group {
                        if Render.still { RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.9)).overlay(Text("web.whatsapp.com").foregroundStyle(.gray)) }
                        else { WebSlot(id: id) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .frame(maxWidth: .infinity)
            } else {
                Card {
                    VStack(spacing: 14) {
                        HStack(spacing: 18) { Art.icon("d-msg", 84).wobble(); Art.icon("d-mail", 84) }
                        Text(L.t("messagesHello")).font(Fonts.t(17, .semibold)).multilineTextAlignment(.center)
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(190), spacing: 10), count: 3), spacing: 10) {
                            ForEach(Array(Account.Kind.allCases.enumerated()), id: \.offset) { i, k in
                                Button { ms.add(k) } label: {
                                    HStack(spacing: 10) {
                                        ZStack(alignment: .bottomTrailing) {
                                            Art.icon(k.art, 34)
                                            Circle().fill(k.color).frame(width: 11, height: 11).overlay(Circle().stroke(p.card, lineWidth: 2))
                                        }
                                        Text(k.title).font(Fonts.t(14, .semibold)).lineLimit(1).fixedSize()
                                        Spacer(minLength: 0)
                                        Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(k.color)
                                    }
                                    .padding(.horizontal, 12).frame(height: 52)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(k.color.opacity(0.13)))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(k.color.opacity(0.4), lineWidth: 1))
                                }
                                .buttonStyle(.island)
                                .appearIn(Double(i) * 0.05)
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(height: 470 * p.scale)
    }
    var addMenu: some View {
        PopButton(key: "add-account", items: { Account.Kind.allCases.map { k in Pop.Item(art: k.art, title: k.title, tint: k.color) { ms.add(k) } } }) {
            Label(L.t("add"), systemImage: "plus").font(Fonts.t(12.5, .semibold))
                .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(p.card2))
        }
    }
    func row(_ a: Account) -> some View {
        let on = ms.selected == a.id
        return Button { ms.selected = a.id } label: {
            HStack(spacing: 9) {
                ZStack(alignment: .bottomTrailing) {
                    Art.icon(a.kind.art, 26)
                    Circle().fill(a.kind.color).frame(width: 9, height: 9).overlay(Circle().stroke(p.card, lineWidth: 2))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(a.name).font(Fonts.t(13.5, on ? .semibold : .medium)).lineLimit(1)
                    if let mb = ms.memory[a.id] { Text("\(mb) Mo").font(Fonts.n(10.5)).foregroundStyle(mb > 500 ? K.red : p.muted) }
                }
                Spacer()
                if let n = ms.unread[a.id], n > 0 {
                    Text("\(n)").font(Fonts.n(12)).foregroundStyle(.white).padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(a.kind.color))
                }
            }
            .padding(.horizontal, 8).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(on ? p.card2 : .clear))
        }
        .buttonStyle(.island)
        .contextMenu {
            Button(L.t("bigWindow")) { ms.openWindow(a.id) }
            Button(L.t("reload")) { ms.reload(a.id) }
            Divider()
            Button(L.t("removeAccount")) { ms.remove(a.id) }
        }
    }
}

/// A message that just came in, at the notch: the app's colour and icon (pulsing), who, which account, the text,
/// and a reply box.
struct MessageToast: View {
    let inc: Incoming
    @ObservedObject var ms = Messages.shared
    @ObservedObject var p = Prefs.shared
    var go: () -> Void
    var body: some View {
        let a = ms.account(inc.account)
        let c = a?.kind.color ?? .green
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 13) {
                ZStack {
                    Pulse(color: c, size: 50)
                    Circle().fill(c.opacity(0.22)).frame(width: 50, height: 50)
                    Art.icon(a?.kind.art ?? "d-msg", 38).wobble()
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(a?.kind.title ?? "").font(Fonts.t(11.5, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(c))
                        if let n = a?.name, n != a?.kind.title { Text(n).font(Fonts.t(12, .semibold)).foregroundStyle(c) }
                        Text(Model.clock(inc.at)).font(Fonts.n(11)).foregroundStyle(p.muted)
                        Spacer(minLength: 0)
                        if ms.pending.count > 1, let i = ms.pending.firstIndex(of: inc) {
                            Text("\(i + 1) / \(ms.pending.count)").font(Fonts.n(11)).foregroundStyle(p.muted)
                        }
                    }
                    Text(inc.title).font(Fonts.t(16, .semibold)).lineLimit(1)
                    Text(inc.body).font(Fonts.t(13.5)).foregroundStyle(p.text.opacity(0.85)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            // a click on the message itself opens it, right on that mail / conversation
            .contentShape(Rectangle())
            .onTapGesture { go(); ms.open(inc) }
            if ms.recordingVoice == inc.id {
                HStack(spacing: 10) {
                    Circle().fill(K.red).frame(width: 10, height: 10)
                        .phaseAnimator([0.4, 1.0]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.6) }
                    TimelineView(.periodic(from: .now, by: 1)) { t in Text(Hder.clock(t.date.timeIntervalSince(ms.voiceStart ?? t.date))).font(Fonts.n(15)).foregroundStyle(.white) }
                    Text(L.t("voiceRec")).font(Fonts.t(13, .semibold)).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Button { ms.voice(inc, "cancel") } label: {
                        Image(systemName: "trash.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 36, height: 36).background(Circle().fill(Color(white: 0.2)))
                    }.buttonStyle(.island)
                    Button { ms.voice(inc, "send") } label: {
                        HStack(spacing: 6) { Image(systemName: "paperplane.fill"); Text(L.t("voiceSend")) }
                            .font(Fonts.t(13.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 36)
                            .background(Capsule().fill(c)).shadow(color: c.opacity(0.6), radius: 8)
                    }.buttonStyle(.island)
                }
                .padding(.horizontal, 12).frame(height: 48)
                .background(Capsule().fill(K.red.opacity(0.18)))
            } else {
            HStack(spacing: 8) {
                if a?.kind == .whatsapp {
                Button { ms.voice(inc, "start") } label: {
                    Image(systemName: "mic.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Circle().fill(Color(white: 0.2)))
                }.buttonStyle(.island)
                }
                TextField(L.t("replyHere"), text: $ms.reply)
                    .textFieldStyle(.plain).font(Fonts.t(13.5))
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Capsule().fill(p.card2)).overlay(Capsule().stroke(c.opacity(0.5), lineWidth: 1))
                    .onSubmit { ms.send(inc, ms.reply) }
                Button { ms.send(inc, ms.reply) } label: {
                    Image(systemName: "paperplane.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Circle().fill(c)).shadow(color: c.opacity(0.6), radius: 8)
                }.buttonStyle(.island)
                Button { ms.next() } label: {
                    Text(L.t("later")).font(Fonts.t(13, .semibold)).foregroundStyle(p.muted).padding(.horizontal, 11).frame(height: 36)
                }.buttonStyle(.island)
                Button { go(); ms.open(inc) } label: {
                    Text(L.t("open")).font(Fonts.t(13, .semibold)).padding(.horizontal, 13).frame(height: 36).background(Capsule().fill(p.card2))
                }.buttonStyle(.island)
            }
            }
        }
        .padding(16)
        .frame(width: 480)
        .background(LinearGradient(colors: [c.opacity(0.3), c.opacity(0.04), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(alignment: .top) { LinearGradient(colors: [.clear, c, .clear], startPoint: .leading, endPoint: .trailing).frame(height: 2).padding(.horizontal, 40) }
        .hover { ms.holdToast = $0 }
    }
}

/// Voice-note control in the Messages tab header: mic → recording (timer, delete, send).
struct VoiceBar: View {
    @ObservedObject var ms = Messages.shared
    @ObservedObject var p = Prefs.shared
    let account: UUID
    let tint: Color
    var body: some View {
        if ms.recordingTab == account {
            HStack(spacing: 8) {
                Circle().fill(K.red).frame(width: 9, height: 9)
                    .phaseAnimator([0.4, 1.0]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.6) }
                TimelineView(.periodic(from: .now, by: 1)) { t in Text(Hder.clock(t.date.timeIntervalSince(ms.voiceStart ?? t.date))).font(Fonts.n(13)).foregroundStyle(.white) }
                Button { ms.voiceTab(account, "cancel") } label: {
                    Image(systemName: "trash.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Circle().fill(Color(white: 0.22)))
                }.buttonStyle(.island)
                Button { ms.voiceTab(account, "send") } label: {
                    HStack(spacing: 5) { Image(systemName: "paperplane.fill"); Text(L.t("voiceSend")) }
                        .font(Fonts.t(12.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 12).frame(height: 28)
                        .background(Capsule().fill(tint))
                }.buttonStyle(.island)
            }
            .padding(.leading, 10).padding(.trailing, 2).frame(height: 32)
            .background(Capsule().fill(K.red.opacity(0.18)))
        } else {
            Button { ms.voiceTab(account, "start") } label: {
                Label(L.t("voiceNote"), systemImage: "mic.fill").font(Fonts.t(12.5, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(tint.opacity(0.85)))
            }.buttonStyle(.island)
        }
    }
}

/// The off-screen home of the account pages (they stay connected there). macOS can bring a window that sits
/// off every display back onto the main one: 18 Dec, after a wake with the external display, WhatsApp's page
/// came up 1100×760 over a full-screen video, on every Space and not clickable. Whenever it lands on a
/// display it goes straight back off-screen.
final class ParkingWindow: NSWindow {
    static func make() -> ParkingWindow {
        let size = NSSize(width: 1100, height: 760)
        let w = ParkingWindow(contentRect: NSRect(origin: offscreenOrigin(size), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.ignoresMouseEvents = true; w.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .transient]
        w.orderFront(nil); w.park()
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSWindow.didMoveNotification, object: w, queue: .main) { [weak w] _ in
            MainActor.assumeIsolated { w?.parkIfVisible() }
        }
        // the system may move it a moment after the displays change: look now and again a little later
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak w] _ in
            MainActor.assumeIsolated {
                w?.parkIfVisible()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak w] in w?.parkIfVisible() }
            }
        }
        return w
    }
    /// Below and left of every display, whatever their arrangement.
    static func offscreenOrigin(_ size: NSSize) -> NSPoint {
        let all = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        let u = all.isNull ? NSRect.zero : all
        return NSPoint(x: u.minX - size.width - 2000, y: u.minY - size.height - 2000)
    }
    var onAnyScreen: Bool { NSScreen.screens.contains { $0.frame.intersects(frame) } }
    func park() { setFrameOrigin(Self.offscreenOrigin(frame.size)) }
    func parkIfVisible() {
        guard onAnyScreen else { return }
        park()
        Store.log("messages parking back off-screen")
    }
}

import SwiftUI

// MARK: - our own drop-down (no macOS menu look): icon + words, in the island's colours

@MainActor
final class Pop: ObservableObject {
    static let shared = Pop()
    struct Item: Identifiable {
        let id = UUID()
        var art: String? = nil          // a 3D icon from Resources/Art
        var symbol: String? = nil
        var title: String
        var tint: Color? = nil
        var action: () -> Void
    }
    @Published var key: String?
    @Published var items: [Item] = []
    @Published var anchor: CGRect = .zero
    func toggle(_ k: String, at r: CGRect, _ it: [Item]) {
        if key == k { close(); return }
        items = it; anchor = r; key = k
    }
    func close() { key = nil; NotchUI.shared?.popHit = .zero }
}

/// A button that opens the island's own drop-down under it.
struct PopButton<Label: View>: View {
    let key: String
    let items: () -> [Pop.Item]
    @ViewBuilder var label: Label
    var body: some View {
        label.overlay(GeometryReader { g in
            Color.white.opacity(0.001).contentShape(Rectangle())
                .onTapGesture { Pop.shared.toggle(key, at: g.frame(in: .named("win")), items()) }
        })
    }
}

/// Drawn above everything in the window, at the button that opened it.
struct PopLayer: View {
    @ObservedObject var pop = Pop.shared
    @ObservedObject var p = Prefs.shared
    @ObservedObject var ui: NotchUI
    let width: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            if pop.key != nil {
                // a tap anywhere else on the island closes it
                Color.white.opacity(0.001).frame(width: ui.hit.width, height: ui.hit.height).offset(x: ui.hit.minX, y: ui.hit.minY)
                    .onTapGesture { pop.close() }
                let w: CGFloat = 230
                let x = min(max(8, pop.anchor.minX), width - w - 8)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(pop.items.enumerated()), id: \.element.id) { i, it in
                        PopRow(item: it, index: i)
                    }
                }
                .padding(6)
                .frame(width: w)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.card).shadow(color: .black.opacity(0.45), radius: 24, y: 12))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(p.text.opacity(0.08), lineWidth: 1))
                .background(GeometryReader { g in Color.clear.onAppear { ui.popHit = g.frame(in: .named("win")) } })
                .offset(x: x, y: pop.anchor.maxY + 8)
                .transition(.asymmetric(insertion: .scale(scale: 0.85, anchor: .top).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: pop.key)
    }
}

struct PopRow: View {
    let item: Pop.Item
    let index: Int
    @ObservedObject var p = Prefs.shared
    @ObservedObject var hover = HoverBox()
    var body: some View {
        Button { item.action(); Pop.shared.close() } label: {
            HStack(spacing: 11) {
                ZStack {
                    if let t = item.tint { Circle().fill(t.opacity(0.18)).frame(width: 32, height: 32) }
                    if let a = item.art { Art.icon(a, 26) } else if let s = item.symbol { Image(systemName: s).font(.system(size: 14, weight: .semibold)).foregroundStyle(item.tint ?? p.text) }
                }.frame(width: 32, height: 32)
                Text(item.title).font(Fonts.t(14, .semibold)).foregroundStyle(p.text)
                Spacer(minLength: 0)
                if hover.on { Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(item.tint ?? p.tint).transition(.move(edge: .leading).combined(with: .opacity)) }
            }
            .padding(.horizontal, 8).frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover.on ? (item.tint ?? p.tint).opacity(0.16) : .clear))
            .scaleEffect(hover.on ? 1.02 : 1)
        }
        .buttonStyle(.island)
        .hover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover.on = h } }
        .phaseAnimator([false, true], trigger: Pop.shared.key) { v, on in
            v.offset(y: on ? 0 : 6).opacity(on ? 1 : 0.4)
        } animation: { _ in .spring(response: 0.35, dampingFraction: 0.75).delay(Double(index) * 0.03) }
    }
}

@MainActor final class HoverBox: ObservableObject { @Published var on = false }

// MARK: - living colour: pulse rings and a little wobble

/// Rings that breathe out from an icon, in the app's colour.
struct Pulse: View {
    let color: Color
    var size: CGFloat = 46
    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                Circle().stroke(color, lineWidth: 2)
                    .phaseAnimator([0.0, 1.0]) { v, t in
                        v.scaleEffect(1 + t * 0.7).opacity(0.7 * (1 - t))
                    } animation: { _ in .easeOut(duration: 1.6).delay(Double(i) * 0.8) }
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

extension View {
    /// A short happy wobble, repeated now and then.
    func wobble() -> some View {
        // a slow, calm float: no shaking
        phaseAnimator([0.0, 1.0]) { v, t in v.offset(y: -4 * t) } animation: { _ in .easeInOut(duration: 2.6) }
    }
}

/// A finished AI: which one, on what, with its colour and a little burst.
struct AIToast: View {
    let tool: String
    let color: Color
    let title: String
    let detail: String
    @ObservedObject var p = Prefs.shared
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Pulse(color: color, size: 52)
                Circle().fill(color.opacity(0.22)).frame(width: 52, height: 52)
                Art.icon("d-agents", 40).wobble()
                Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white, color)
                    .background(Circle().fill(p.bg).padding(2)).offset(x: 19, y: 18)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tool).font(Fonts.t(12, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(color))
                    Text(L.t("finished")).font(Fonts.t(12.5, .semibold)).foregroundStyle(color)
                }
                Text(title).font(Fonts.t(16, .semibold)).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(Fonts.t(12.5)).foregroundStyle(p.muted).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 440)
        .background(LinearGradient(colors: [color.opacity(0.28), .clear], startPoint: .topLeading, endPoint: .center))
    }
}


/// Comes in once when it appears (slides up and fades in), after a delay: for lists that pop in one by one.
@MainActor final class Shown: ObservableObject { @Published var on = false }
struct AppearIn: ViewModifier {
    var delay: Double = 0
    @StateObject private var s = Shown()
    func body(content: Content) -> some View {
        content.opacity(s.on ? 1 : 0).offset(y: s.on ? 0 : 12).scaleEffect(s.on ? 1 : 0.96)
            .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.8).delay(delay)) { s.on = true } }
    }
}
extension View { func appearIn(_ delay: Double = 0) -> some View { modifier(AppearIn(delay: delay)) } }

// MARK: - Hover and cursor that work while Island is not the active app
// SwiftUI's onHover stays silent in a panel that never activates, so the pointer is followed from trackNotch:
// every hoverable view reports its frame in "win", and the smallest frame under the pointer is the hovered one.
@MainActor final class Mouse: ObservableObject {
    static let shared = Mouse()
    @Published private(set) var over: UUID?
    private var frames: [UUID: CGRect] = [:]
    private var pt = CGPoint(x: -1e6, y: -1e6)
    private var inside = false
    func set(_ id: UUID, _ r: CGRect?) { frames[id] = r; recompute() }
    func move(_ p: CGPoint?) {
        let was = inside
        inside = p != nil
        pt = p ?? CGPoint(x: -1e6, y: -1e6)
        recompute()
        if inside {
            // the app underneath resets the pointer on each move: set ours every move, and once more just after
            Cursors.apply(over != nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { if self.inside { Cursors.apply(self.over != nil) } }
        } else if was { NSCursor.arrow.set() }
    }
    private func recompute() {
        let hit = frames.filter { $0.value.contains(pt) }.min { $0.value.width * $0.value.height < $1.value.width * $1.value.height }?.key
        if hit != over { over = hit; if inside { Cursors.apply(hit != nil) } }
    }
}

final class HoverID: ObservableObject { let id = UUID() }

struct Hover: ViewModifier {
    let changed: (Bool) -> Void
    @StateObject private var me = HoverID()
    @ObservedObject private var mouse = Mouse.shared
    func body(content: Content) -> some View {
        content
            .background(GeometryReader { g in
                let f = g.frame(in: .named("win"))
                Color.clear
                    .onAppear { mouse.set(me.id, f) }
                    .onChange(of: f) { _, n in mouse.set(me.id, n) }
            })
            .onDisappear { mouse.set(me.id, nil) }
            .onChange(of: mouse.over == me.id) { _, h in changed(h) }
    }
}
extension View { func hover(_ changed: @escaping (Bool) -> Void) -> some View { modifier(Hover(changed: changed)) } }

/// Every button of Island: lifts and brightens under the pointer, sinks when pressed.
struct IslandButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { IslandButtonBody(c: configuration) }
}
struct IslandButtonBody: View {
    let c: ButtonStyleConfiguration
    @ObservedObject var h = HoverBox()
    var body: some View {
        c.label
            .contentShape(Rectangle())
            .brightness(h.on ? 0.07 : 0)
            .scaleEffect(c.isPressed ? 0.96 : (h.on ? 1.02 : 1))
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: h.on)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: c.isPressed)
            .hover { on in h.on = on }
    }
}
extension ButtonStyle where Self == IslandButton { static var island: IslandButton { IslandButton() } }

/// Island's own pointer: an arrow and a hand in the accent colour, white edge, small shadow.
@MainActor enum Cursors {
    private static var made: (NSCursor, NSCursor, String)?
    private static var background = false
    static func apply(_ hand: Bool) {
        allowInBackground()
        let key = String(Prefs.shared.accent)
        if made?.2 != key { made = (arrowCursor(), handCursor(), key) }
        (hand ? made!.1 : made!.0).set()
    }
    private static var tint: NSColor { NSColor(Prefs.shared.tint) }
    private static func arrowCursor() -> NSCursor {
        let img = NSImage(size: NSSize(width: 26, height: 30), flipped: true) { _ in
            let p = NSBezierPath()
            p.move(to: NSPoint(x: 3, y: 2)); p.line(to: NSPoint(x: 3, y: 23)); p.line(to: NSPoint(x: 8.5, y: 18))
            p.line(to: NSPoint(x: 12.5, y: 27)); p.line(to: NSPoint(x: 16, y: 25.5)); p.line(to: NSPoint(x: 12, y: 16.5))
            p.line(to: NSPoint(x: 19.5, y: 16.5)); p.close()
            p.lineJoinStyle = .round
            let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.45); sh.shadowBlurRadius = 3; sh.shadowOffset = NSSize(width: 0, height: -1.5)
            NSGraphicsContext.saveGraphicsState(); sh.set(); tint.setFill(); p.fill(); NSGraphicsContext.restoreGraphicsState()
            NSColor.white.setStroke(); p.lineWidth = 1.8; p.stroke()
            return true
        }
        return NSCursor(image: img, hotSpot: NSPoint(x: 3, y: 2))
    }
    private static func handCursor() -> NSCursor {
        let cfg = NSImage.SymbolConfiguration(pointSize: 22, weight: .bold).applying(.init(paletteColors: [tint]))
        let edge = NSImage.SymbolConfiguration(pointSize: 22, weight: .black).applying(.init(paletteColors: [.white]))
        let fill = NSImage(systemSymbolName: "hand.point.up.left.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
        let rim = NSImage(systemSymbolName: "hand.point.up.left.fill", accessibilityDescription: nil)?.withSymbolConfiguration(edge)
        let img = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { r in
            let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.45); sh.shadowBlurRadius = 3; sh.shadowOffset = NSSize(width: 0, height: -1.5)
            NSGraphicsContext.saveGraphicsState(); sh.set()
            for dx in [-1.2, 1.2, 0.0] { for dy in [-1.2, 1.2, 0.0] where dx != 0 || dy != 0 { rim?.draw(in: NSRect(x: 4 + dx, y: 2 + dy, width: 26, height: 28)) } }
            NSGraphicsContext.restoreGraphicsState()
            fill?.draw(in: NSRect(x: 4, y: 2, width: 26, height: 28))
            return true
        }
        return NSCursor(image: img, hotSpot: NSPoint(x: 8, y: 3))
    }
    /// A background app may set the pointer only when it asks the window server for it (what notch apps do).
    private static func allowInBackground() {
        guard !background else { return }
        background = true
        typealias Conn = @convention(c) () -> Int32
        typealias SetProp = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_NOW), let c = dlsym(h, "_CGSDefaultConnection"), let s = dlsym(h, "CGSSetConnectionProperty") else { return }
        let cid = unsafeBitCast(c, to: Conn.self)()
        _ = unsafeBitCast(s, to: SetProp.self)(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

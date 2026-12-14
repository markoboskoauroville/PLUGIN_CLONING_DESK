// Look.swift: this app's colours, read live from the SKIN in force (MANTRA_MANIFEST kits/audio-skins, Skins.swift;
// modules/audio-design-language.md). Marko, 14.12.2026: "Make in each application a skin button, which is going to be a
// dropdown menu, and I can just choose between these few looks." and "From now on, the SKIN is a standard button next to the
// top button." Every colour here is computed (never `static let`), so a switch restyles the whole app; SkinRoot redraws the
// SwiftUI panes, the app's .skinChanged observer the AppKit parts and the Lessons window.
import SwiftUI
import AppKit

enum Look {
    static var sk: Skin { SkinStore.shared.skin }
    static var bg: Color { sk.bgBottom }
    static var well: Color { sk.well }
    static var panel: Color { sk.panelBottom }
    static var section: Color { sk.panelTop }
    static var raised: Color { sk.panelTop }
    static var line: Color { sk.line }
    static var text: Color { sk.ink }
    static var muted: Color { sk.dim }
    static var accent: Color { sk.accent }
    static var accentLight: Color { sk.accent2 }
    static var bar: Color { sk.meterBar }
    static var accentDim: Color { sk.accent.opacity(0.35) }
    /// the second series (B, CLONE, GUITAR), told apart from the accent at a glance in every skin
    static var second: Color {
        switch sk.id {
        case .plates: return Warm.hex(0xe9b44c)
        case .foundry: return sk.accent2
        case .heaven: return Warm.hex(0xf2c46a)
        case .copper: return Warm.hex(0xb8bcc4)
        }
    }
    static var flash: Color { .white }
    static var amber: Color { Warm.hex(0xf5b84a) }
    static var ok: Color { Warm.hex(0x5fcf8a) }
    static var bad: Color { sk.clip }
    static var onAccent: Color { Warm.hex(0x14080c) }
    static var nsBg: NSColor { NSColor(sk.bgBottom) }
    /// the soft honeycomb's hairline tone (kits/honeycomb): a light tone of the skin's background
    static var honeyNS: NSColor { NSColor(sk.honeycombTint) }
    static var panelGradient: LinearGradient { sk.bg }
    static var glow: RadialGradient {
        RadialGradient(colors: [sk.glowColor.opacity(min(0.22, sk.glowOpacity * 0.9)), .clear], center: .bottom, startRadius: 0, endRadius: 420)
    }
    /// titles: normal width, medium or semibold, tight (Marko, 14.12.2026: "proportional, a little bit more chubby letters")
    static func condensed(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size * 0.8, weight: weight) }
    /// the Lessons window in the same skin
    static func lessonsTheme() -> LessonsTheme {
        LessonsTheme(bg: bg, panel: panel, line: line, text: text, dim: muted, accent: accent, done: ok, warn: amber,
                     raised: raised, onAccent: onAccent, link: accentLight, honey: sk.honeycombTint)
    }
}

/// a bar's background: the skin's gradient, its glow and the soft honeycomb (Marko, 14.12.2026: "Everywhere, beehives.");
/// a view of its own so a skin switch redraws it (a modifier's colours would stay those of the first skin)
struct SkinPanelBack: View {
    @ObservedObject var store = SkinStore.shared
    var body: some View {
        ZStack { Look.panelGradient; Look.glow; Honeycomb(tint: store.skin.honeycombTint, strength: 0.05) }
    }
}

/// a page's background: the skin's page colour and the soft honeycomb
struct SkinPage: View {
    @ObservedObject var store = SkinStore.shared
    var body: some View {
        ZStack { Look.bg; Honeycomb(tint: store.skin.honeycombTint, strength: 0.05) }
    }
}

/// every SwiftUI pane sits in one: a skin switch redraws it (and its sliders take the accent)
struct SkinRoot<V: View>: View {
    @ObservedObject var store = SkinStore.shared
    let content: V
    var body: some View { content.tint(Look.accent).id(store.id) }
}

/// TOP: the window stays above every other window (MANTRA_MANIFEST modules/swift-apps.md), remembered in "onTop"; the same
/// size and style as the SKIN button beside it (38 x 24, bold monospaced 11): green while on, grey off
struct TopButton: View {
    @AppStorage("onTop") private var onTop = false
    let apply: (Bool) -> Void
    var body: some View {
        Button(action: { onTop.toggle(); apply(onTop) }) {
            Text("TOP").font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(onTop ? Look.ok : Look.muted)
                .frame(width: 38, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel("Top").accessibilityIdentifier("top").accessibilityValue(onTop ? "on" : "off")
        .help(onTop ? "TOP is on: the window stays above the others. Click to switch it off." : "TOP: keep the window above every other window")
    }
}

/// TOP and SKIN, side by side (Marko, 14.12.2026: "the SKIN is a standard button next to the top button")
struct TopSkin: View {
    let apply: (Bool) -> Void
    var body: some View {
        HStack(spacing: 2) {
            TopButton(apply: apply)
            SkinButton()
        }
        .padding(.horizontal, 2)
        .background(RoundedRectangle(cornerRadius: 5).fill(Look.raised.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Look.line, lineWidth: 1))
    }
}

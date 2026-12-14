import SwiftUI
import AppKit
import Combine

// v11 (13.12.2026): panel toggles and expand, the Resolve way.
// Marko: "in desk, upper left, make small boxes I can hide or show parts of the interface ... the same as DaVinci Resolve has.
// It has one small button when, for example, a browser for media can simply be extended to the bottom of the screen, and then
// the timeline gets shorter." Top-left boxes show/hide each panel (remembered per screen); each panel's ⤢ stretches it over its
// column (again = back); a double click on a panel's header fills the window with it (again = back). Dividers stay draggable.
// Standard: MANTRA_MANIFEST modules/panel-toggles-standard.md.

final class Panels: ObservableObject {
    static let all = ["ORIGINAL", "CLONE", "SONG", "TIMELINE", "LOG", "MONITOR", "SONG DATA"]
    static let short = ["ORIGINAL": "ORIG", "CLONE": "CLONE", "SONG": "SONG", "TIMELINE": "TIME", "LOG": "LOG", "MONITOR": "MON", "SONG DATA": "DATA"]
    static let left: Set<String> = ["ORIGINAL", "CLONE", "SONG", "TIMELINE"]
    static let right: Set<String> = ["LOG", "MONITOR"]

    @Published var hidden: Set<String> = []
    @Published var expanded: String?          // stretched over its column
    @Published var maxed: String?             // fills the window
    // v12 (13.12.2026): GRID = the panels side by side (v11); TABS = each label is a tab, one panel fills the window.
    // Marko: "all this UI can become tabbed ... Each of these things, labels, becomes actually tabs feature."
    @Published var mode = "grid"
    @Published var tab = "ORIGINAL"
    var screen = "main"

    private var key: String { "bench.panels." + screen }
    var tabs: Bool { mode == "tabs" }

    func load(screen s: String) {
        screen = s
        hidden = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        expanded = nil; maxed = nil
        mode = UserDefaults.standard.string(forKey: key + ".mode") == "tabs" ? "tabs" : "grid"
        let t = UserDefaults.standard.string(forKey: key + ".tab") ?? "ORIGINAL"
        tab = Panels.all.contains(t) ? t : "ORIGINAL"
    }

    func setMode(_ m: String) {
        mode = m.lowercased() == "tabs" ? "tabs" : "grid"
        expanded = nil; maxed = nil
        UserDefaults.standard.set(mode, forKey: key + ".mode")
    }

    func select(_ t: String) {
        guard Panels.all.contains(t) else { return }
        tab = t
        UserDefaults.standard.set(t, forKey: key + ".tab")
    }

    func select(index i: Int) { if i >= 0 && i < Panels.all.count { select(Panels.all[i]) } }

    private func save() { UserDefaults.standard.set(Array(hidden).sorted(), forKey: key) }

    func isShown(_ p: String) -> Bool { visible.contains(p) }

    func set(_ p: String, shown: Bool) {
        if shown { hidden.remove(p) } else { hidden.insert(p) }
        if !shown && (expanded == p) { expanded = nil }
        if !shown && (maxed == p) { maxed = nil }
        save()
    }

    func toggle(_ p: String) { if tabs { select(p); return }; set(p, shown: hidden.contains(p)) }
    func expand(_ p: String) { if tabs { select(p); return }; maxed = nil; expanded = expanded == p ? nil : p; hidden.remove(p); save() }
    func maximize(_ p: String) { if tabs { select(p); return }; expanded = nil; maxed = maxed == p ? nil : p; hidden.remove(p); save() }
    func reset() { hidden = []; expanded = nil; maxed = nil; save() }

    /// what is on screen now
    var visible: Set<String> {
        if tabs { return [tab] }
        if let m = maxed { return [m] }
        var v = Set(Panels.all).subtracting(hidden)
        if let e = expanded {
            v.insert(e)
            if Panels.left.contains(e) { v.subtract(Panels.left.subtracting([e])) }
            if Panels.right.contains(e) { v.subtract(Panels.right.subtracting([e])) }
        }
        return v
    }

    var json: [String: Any] {
        ["hidden": Array(hidden).sorted(), "visible": Array(visible).sorted(),
         "expanded": expanded.map { $0 as Any } ?? (NSNull() as Any), "maxed": maxed.map { $0 as Any } ?? (NSNull() as Any), "screen": screen,
         "mode": mode, "tab": tab, "tabs": Panels.all]
    }
}

/// the row of small boxes, top left of the bench
struct PanelToggles: View {
    @ObservedObject var p: Panels
    var body: some View {
        HStack(spacing: 3) {
            // v12: GRID | TABS
            HStack(spacing: 0) {
                ForEach(["GRID", "TABS"], id: \.self) { m in
                    let on = p.mode == m.lowercased()
                    Text(m).font(ui(10, .bold)).tracking(0.5)
                        .frame(width: 40, height: 20)
                        .foregroundColor(on ? C.onAccent : C.dim)
                        .background(on ? C.amber : C.raised)
                        .contentShape(Rectangle())
                        .onTapGesture { p.setMode(m) }
                        .help(m == "GRID" ? "GRID: the panels side by side; the boxes show or hide them" : "TABS: one panel fills the window; the boxes are tabs (⌘1…⌘7)")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(C.line, lineWidth: 1))
            .padding(.trailing, 4)
            ForEach(Array(Panels.all.enumerated()), id: \.element) { i, name in
                let on = p.isShown(name)
                let sel = p.tabs && p.tab == name
                Text(Panels.short[name] ?? name)
                    .font(ui(10, .bold)).tracking(0.5)
                    .frame(minWidth: 34).padding(.horizontal, 4).frame(height: 20)
                    .foregroundColor(on ? C.onAccent : C.dim)
                    .background(RoundedRectangle(cornerRadius: 3).fill(on ? (sel || p.expanded == name || p.maxed == name ? C.amber : C.accent) : C.raised))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(C.line, lineWidth: 1))
                    .contentShape(Rectangle())
                    .onTapGesture { p.toggle(name) }
                    .help(p.tabs ? "\(name) tab (⌘\(i + 1))" : "\(name): click to show or hide. ⤢ in its header stretches it; double click its header fills the window.")
            }
        }
    }
}

/// v12: in TABS mode the bar, the transport and the compact monitor stay on top of every tab
struct TabsHead: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    @ObservedObject var p: Panels
    var body: some View {
        VStack(spacing: 0) {
            ControlBar(b: b, clock: clock, slot: "bar.tabs")
            HStack(spacing: 0) {
                TransportBar(b: b, clock: clock, slot: "transport.tabs")
                if p.tab != "MONITOR" {
                    Rectangle().fill(C.line).frame(width: 1)
                    MonitorRow(b: b).frame(width: 470).frame(maxHeight: 64)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(ZStack { Plates.panelGradient; Plates.glow })
    }
}

/// the small expand button in a panel's header
struct ExpandButton: View {
    @ObservedObject var p: Panels
    let name: String
    var body: some View {
        let on = p.expanded == name || p.maxed == name
        Text(on ? "⤡" : "⤢").font(.system(size: 13, weight: .bold))
            .frame(width: 22, height: 20)
            .foregroundColor(on ? C.onAccent : C.text)
            .background(RoundedRectangle(cornerRadius: 3).fill(on ? C.amber : C.raised))
            .contentShape(Rectangle())
            .onTapGesture { p.expand(name) }
            .help(on ? "back to the normal layout" : "stretch \(name) over its column (again = back)")
    }
}

extension View {
    /// a double click here fills the window with this panel (again = back)
    func maximizes(_ p: Panels, _ name: String) -> some View {
        self.contentShape(Rectangle()).onTapGesture(count: 2) { p.maximize(name) }
    }
}

// ---------------------------------------------------------------- the compact monitor: one row (device, fader, mute, meter)
struct MonitorRow: View {
    @ObservedObject var mo = Monitor.shared
    @ObservedObject var b: BenchController
    /// v18: in a narrow log column the row drops the device name, then the dB and the meter: MUTE and ⤢ are never cut off
    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(device: true, numbers: true)
            row(device: false, numbers: true)
            row(device: false, numbers: false)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Plates.panel)
        .help("MONITOR, for your ears only: after MASTER, never in what is measured; the Mac's volume is never touched. ⤢ = the full AAM strip.")
    }

    func row(device: Bool, numbers: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: mo.mute ? "speaker.slash.fill" : "headphones").font(.system(size: 14))
                .foregroundStyle(mo.mute ? AAMK.dim : AAMK.tint).frame(width: 18)
            if device {
            Menu {
                Button { b.act(["cmd": "monitor", "do": "device", "value": "default"], .marko) } label: { Text("Default (the Mac's output)") }
                Divider()
                ForEach(mo.devices) { d in
                    Button { b.act(["cmd": "monitor", "do": "device", "value": d.uid], .marko) } label: {
                        if d.uid == mo.uid { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
                    }
                }
            } label: {
                Text(mo.playingOn.isEmpty ? "Default" : mo.playingOn).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    .foregroundStyle(mo.fallback ? C.amber : C.text)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 110)
            }
            Slider(value: Binding(get: { Double(mo.db) }, set: { mo.set(db: Float($0)) }), in: -60...6)
                .frame(minWidth: 60).controlSize(.small)
                .onTapGesture(count: 2) { mo.set(db: -12) }
            if numbers {
            Text(mo.mute ? "muted" : String(format: "%+.1f dB", mo.db)).font(.system(size: 11, weight: .medium).monospacedDigit())
                .frame(width: 58, alignment: .trailing)
            MonitorBars(lv: mo.levels).frame(width: 46, height: 12)
            }
            Button { b.act(["cmd": "monitor", "do": "mute", "value": mo.mute ? "off" : "on"], .marko) } label: {
                Text("MUTE").font(.system(size: 10, weight: .bold))
                    .frame(width: 44, height: 22)
                    .background(mo.mute ? AAMK.tint.opacity(0.9) : C.raised, in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(mo.mute ? C.onAccent : C.text)
            }.buttonStyle(.plain)
            ExpandButton(p: b.panels, name: "MONITOR")
        }
    }
}

struct MonitorBars: View {
    @ObservedObject var lv: AAMLevels
    var body: some View { VStack(spacing: 2) { meter(lv.l); meter(lv.r) } }
    func meter(_ v: Float) -> some View {
        GeometryReader { g in
            let x = CGFloat(max(0, min(1, v)))          // AAM levels: 0...1 over -60...0 dB
            ZStack(alignment: .leading) {
                Rectangle().fill(C.raised)
                Rectangle().fill(x > 0.95 ? Plates.bad : (x > 0.8 ? Plates.amber : Plates.accent)).frame(width: g.size.width * x)
            }
        }
    }
}

/// SONG DATA in the transport row, when its box is on
struct SongDataSlot: View {
    @ObservedObject var p: Panels
    @ObservedObject var b: BenchController
    var body: some View {
        if p.isShown("SONG DATA") { SongDataStrip(b: b) }
    }
}

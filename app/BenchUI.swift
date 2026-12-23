// THE BENCH, drawn (v4: a resizable grid). AppKit split views hold SwiftUI panes: [ everything | the log column ],
// inside everything [ controls / [ ORIGINAL | CLONE ] / [ transport / [ VOX / GUITAR ] ] ]. Every divider can be dragged,
// the layout is remembered, RESET LAYOUT restores it. The column on the right, full height: FABLE NOW, the step n/N and
// ETA, then every line of the bench's event bus (newest at the bottom). A control Fable touches flashes orange.
import AppKit
import SwiftUI
import Combine

enum BC {
    static var a: Color { Look.accent }                                  // ORIGINAL, side A, VOX (v22: the pink-red accent)
    static var b: Color { Look.second }                                // CLONE, side B, GUITAR (gold: told apart from pink)
    static var flash: Color { Look.flash }                             // what Fable touches: a white ring
    static var play: Color { Look.ok }
    static func side(_ k: String) -> Color { k == "orig" ? a : b }
}

func dbText(_ d: Double) -> String { d.isFinite && d > -150 ? String(format: "%.1f dB", d) : "-inf" }

/// a bench button: lit when on, an orange ring for ~1 s when Fable pressed it
struct BenchButton: View {
    let label: String
    var on: Bool = false
    var color: Color = C.accent
    var flashing: Bool = false
    var big: Bool = false
    var enabled: Bool = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(ui(big ? 20 : 13, .bold))
                .foregroundColor(on ? C.onAccent : (enabled ? C.text : C.dim))
                .lineLimit(1).fixedSize()                          // a label never breaks ("LISTE / N" in v17)
                .padding(.horizontal, big ? 26 : 12).padding(.vertical, big ? 12 : 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? color : C.raised))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(flashing ? BC.flash : (on ? color : C.line), lineWidth: flashing ? 4 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .animation(.easeOut(duration: 0.15), value: flashing)
    }
}

// ---------------------------------------------------------------- v18: bars that wrap, never cut off
// Marko, 14.12.2026: "Please fix the narrow window of all these application tutorials." Until v17 the control bar and the
// transport scrolled sideways with no scroll bar, so LESSONS, RESET LAYOUT and ZOOM OUT were cut off in a narrow bench.
// Now each bar is a row of groups that wraps onto a second (third ...) row; the bar reports its height and the layout
// gives it that much room (BenchLayout.barHeight). Every control is visible at every width down to the minimum.

/// groups side by side, wrapping onto the next row when the width runs out; each row's items centred vertically
struct FlowRows: Layout {
    var hSpacing: CGFloat = 16
    var vSpacing: CGFloat = 8

    private func rows(_ subviews: Subviews, _ width: CGFloat) -> [[(Int, CGSize)]] {
        var out: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let sz = v.sizeThatFits(.unspecified)
            if x > 0 && x + hSpacing + sz.width > width { out.append([]); x = 0 }
            x += (x > 0 ? hSpacing : 0) + sz.width
            out[out.count - 1].append((i, sz))
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rs = rows(subviews, width)
        let h = rs.reduce(CGFloat(0)) { $0 + ($1.map { $0.1.height }.max() ?? 0) } + vSpacing * CGFloat(max(0, rs.count - 1))
        let w = rs.map { r in r.reduce(CGFloat(0)) { $0 + $1.1.width } + hSpacing * CGFloat(max(0, r.count - 1)) }.max() ?? 0
        return CGSize(width: width.isFinite ? width : w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for r in rows(subviews, bounds.width) {
            let rh = r.map { $0.1.height }.max() ?? 0
            var x = bounds.minX
            for (i, sz) in r {
                subviews[i].place(at: CGPoint(x: x, y: y + (rh - sz.height) / 2), proposal: ProposedViewSize(sz))
                x += sz.width + hSpacing
            }
            y += rh + vSpacing
        }
    }
}

struct BarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    /// the bar's own height (its rows plus padding) goes to the layout, which gives the bar exactly that room
    func reportsBarHeight(_ slot: String, _ b: BenchController) -> some View {
        self.fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in Color.clear.preference(key: BarHeightKey.self, value: g.size.height) })
            .onPreferenceChange(BarHeightKey.self) { h in
                DispatchQueue.main.async { b.layout?.barHeight(slot, h) }
            }
    }
}

// ---------------------------------------------------------------- A/B, match, link, master, stems
struct ControlBar: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    var slot = "bar"                                   // "bar" (GRID, over the left side) or "bar.tabs" (TABS, full width)
    var body: some View {
        FlowRows(hSpacing: 18, vSpacing: 8) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 62, height: 1)               // the window's own buttons sit here
                PanelToggles(p: b.panels)                            // v11: show / hide each panel (Resolve's top-left boxes)
                TopSkin { on in b.setOnTop(on) }                     // v23: TOP and SKIN side by side (the standard, 14.12.2026)
            }
            HStack(spacing: 10) {
                BenchButton(label: "A | B  BENCH", on: b.tab == "bench", color: C.accent, flashing: b.flash.contains("tab")) {
                    b.act(["cmd": "tab", "name": "bench"], .marko)
                }
                BenchButton(label: "DESK: plugin · battery · run · plots", on: b.tab == "desk", color: C.accent, flashing: b.flash.contains("tab")) {
                    b.act(["cmd": "tab", "name": "desk"], .marko)
                }
            }
            HStack(spacing: 10) {
                SongChip(b: b).fixedSize()
                BenchButton(label: b.anBusy ? "DJAY …" : "DJAY ANALYSE", on: b.anBusy, color: C.amber, flashing: b.flash.contains("analysis"),
                            enabled: !b.anBusy) {
                    b.act(["cmd": "analysis", "do": "refresh"], .marko)
                }
                BenchButton(label: "GRID", on: b.showGrid, color: C.accent, flashing: b.flash.contains("grid"), enabled: !b.beats.isEmpty) {
                    b.act(["cmd": "grid"], .marko)
                }
            }
            HStack(spacing: 10) {
                Text("LISTEN").font(mono(11, .bold)).tracking(0.5).foregroundColor(C.dim)
                BenchButton(label: "A · ORIGINAL", on: b.listening == "orig", color: BC.a, flashing: b.flash.contains("listen.orig")) {
                    b.act(["cmd": "listen", "side": "orig"], .marko)
                }
                BenchButton(label: "B · CLONE", on: b.listening == "clone", color: BC.b, flashing: b.flash.contains("listen.clone")) {
                    b.act(["cmd": "listen", "side": "clone"], .marko)
                }
            }
            HStack(spacing: 10) {
                BenchButton(label: "LEVEL MATCH", on: b.match, color: C.amber, flashing: b.flash.contains("match")) { b.act(["cmd": "match"], .marko) }
                Text(b.match ? "clone trim \(String(format: "%+.1f", b.clone.trimDb)) dB" : "A \(dbText(clock.rmsO))  ·  B \(dbText(clock.rmsC))")
                    .font(mono(12)).foregroundColor(C.dim).frame(width: 170, alignment: .leading)
                BenchButton(label: "LINK A → B", on: b.link, color: C.amber, flashing: b.flash.contains("link")) { b.act(["cmd": "link"], .marko) }
            }
            HStack(spacing: 8) {
                ForEach(["vox", "guitar"], id: \.self) { st in
                    Text(st.uppercased()).font(mono(11, .bold)).tracking(0.5).foregroundColor(st == "vox" ? BC.a : BC.b)
                    BenchButton(label: "S", on: b.solo == st, color: C.amber, flashing: b.flash.contains("solo.\(st)")) {
                        b.act(["cmd": "solo", "stem": st, "toggle": true], .marko)
                    }
                    BenchButton(label: "M", on: st == "vox" ? b.muteV : b.muteG, color: C.red, flashing: b.flash.contains("mute.\(st)")) {
                        b.act(["cmd": "mute", "stem": st], .marko)
                    }
                }
            }
            HStack(spacing: 10) {
                BenchButton(label: "RESCAN", flashing: b.flash.contains("rescan")) { b.act(["cmd": "rescan"], .marko) }
                Text("MASTER").font(mono(11, .bold)).tracking(0.5).foregroundColor(b.flash.contains("master") ? BC.flash : C.dim)
                Slider(value: Binding(get: { b.masterDb }, set: { v in b.act(["cmd": "master_db", "db": v], .marko, quiet: true) }),
                       in: -60...0, onEditingChanged: { editing in
                           if !editing { b.addLog(.marko, String(format: "MASTER %.1f dB", b.masterDb)) }
                       })
                    .frame(width: 160)
                Text(String(format: "%.1f dB", b.masterDb)).font(mono(13, .semibold)).frame(width: 70, alignment: .trailing)
            }
            HStack(spacing: 10) {
                BenchButton(label: "LESSONS", flashing: b.flash.contains("lessons")) { b.act(["cmd": "lessons"], .marko) }
                BenchButton(label: "RESET LAYOUT") { b.resetLayout(); b.addLog(.marko, "RESET LAYOUT") }
                Text("v\(VERSION)").font(mono(11, .semibold)).foregroundColor(C.dim)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .reportsBarHeight(slot, b)
    }
}

// ---------------------------------------------------------------- v9: the song as djay Pro hears it: key · BPM, with sources
struct SongChip: View {
    @ObservedObject var b: BenchController
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if b.anKey.isEmpty {
                Text(b.anBusy ? "djay Pro: \(b.anStep)" : (b.anError.isEmpty ? "song: not analysed yet" : "djay: \(b.anError)"))
                    .font(ui(12, .semibold)).foregroundColor(b.anError.isEmpty ? C.dim : C.red).lineLimit(1).frame(maxWidth: 360, alignment: .leading)
            } else {
                Text("\(b.anKey) · \(String(format: "%.1f", b.anBpm)) BPM").font(mono(15, .bold)).foregroundColor(C.amber).lineLimit(1)
                Text(srcLine).font(ui(10)).foregroundColor(C.dim).lineLimit(1)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(b.flash.contains("analysis") ? BC.flash : C.line, lineWidth: 1))
        .help(b.anMix.isEmpty ? "the song through djay Pro" : "djay Pro analysed: \(b.anMix)")
    }
    var srcLine: String {
        var t = "key \(b.anKeySrc) · bpm \(b.anBpmSrc) · grid \(b.anGridSrc) · sections \(b.sectionsSrc.isEmpty ? "djay: not read yet" : "djay")"
        if !b.anKeyOurs.isEmpty && b.anKeyOurs != b.anKey { t += " · ours hears \(b.anKeyOurs)" }
        if b.anBusy { t = "refreshing: \(b.anStep)" }
        return t
    }
}

/// a colour per section letter (A, B, C ...)
func sectionColor(_ label: String) -> Color {
    // djay's section types, coloured by eye like djay's screen (13.12.2026)
    switch label.lowercased() {
    // v22: the role model's family (audio-design-language.md), no blue: chorus pink-red, verse gold, pre/post light pink
    case "intro", "in": return Warm.hex(0x8a8c92)
    case "verse": return Warm.hex(0xe9b44c)
    case "pre-chorus", "post-chorus": return Warm.hex(0xff7a9a)
    case "chorus": return Look.accent
    case "bridge": return Look.second
    case "buildup": return Look.amber
    case "drop": return Warm.hex(0xff5a4a)
    case "break", "breakdown": return Warm.hex(0x6a6c72)
    case "groove", "instrumental": return Warm.hex(0xd9a0a8)
    case "outro", "out": return Warm.hex(0x6e7076)
    case "trim": return Warm.hex(0x4a4c52)
    default: break
    }
    let pal: [Color] = [Look.accent, Warm.hex(0xe9b44c), Look.second, Warm.hex(0xff7a9a), Look.amber, Warm.hex(0xd9a0a8),
                        Warm.hex(0xff5a4a), Warm.hex(0x6a6c72)]
    let v = Int(label.unicodeScalars.first?.value ?? 65) - 65
    return pal[((v % pal.count) + pal.count) % pal.count]
}

// ---------------------------------------------------------------- one half: ORIGINAL or CLONE
struct SidePanel: View {
    @ObservedObject var b: BenchController
    let s: BenchSide
    @ObservedObject var clock: BenchClock

    var body: some View {
        let listening = b.listening == s.key
        let col = BC.side(s.key)
        let flash = b.flash.contains("panel.\(s.key)")
        VStack(alignment: .leading, spacing: 0) {
            FlowRows(hSpacing: 14, vSpacing: 6) {                 // v18: the buttons wrap under the title in a narrow pane
              HStack(alignment: .center, spacing: 10) {
                Text("\(s.letter) · \(s.title)").font(Look.condensed(28, .semibold)).foregroundColor(col).lineLimit(1).fixedSize()
                    .maximizes(b.panels, s.key == "orig" ? "ORIGINAL" : "CLONE")
                ExpandButton(p: b.panels, name: s.key == "orig" ? "ORIGINAL" : "CLONE")
                if listening {
                    Text("LISTENING").font(ui(13, .heavy)).foregroundColor(C.onAccent).fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 4).fill(col))
                }
              }
              HStack(alignment: .center, spacing: 10) {
                BenchButton(label: "LISTEN", on: listening, color: col, flashing: b.flash.contains("listen.\(s.key)")) {
                    b.act(["cmd": "listen", "side": s.key], .marko)
                }
                BenchButton(label: s.bypass ? "BYPASSED" : "BYPASS", on: s.bypass, color: C.red, flashing: b.flash.contains("bypass.\(s.key)"), enabled: s.loaded) {
                    b.act(["cmd": "bypass", "side": s.key], .marko)
                }
                BenchButton(label: "FIT", on: s.fit, color: C.accent, flashing: b.flash.contains("fit.\(s.key)")) {
                    b.act(["cmd": "fit", "side": s.key], .marko)
                }
                BenchButton(label: "DELTA", on: s.delta, color: C.amber, flashing: b.flash.contains("delta.\(s.key)"), enabled: s.loaded && s.deltaParam != nil) {
                    b.act(["cmd": "delta", "side": s.key], .marko)
                }
              }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.top, 8)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(s.loaded ? "\(s.name)  \(s.version)" : (s.loading ? "loading …" : "not loaded")).font(ui(13, .semibold)).lineLimit(1)
                Text(s.loaded ? "latency \(Int((s.latencyS * b.sr).rounded())) smp · \(s.params.count) params" : s.component)
                    .font(mono(11)).foregroundColor(C.dim).lineLimit(1)
                Spacer(minLength: 4)
                Text("RMS \(dbText(s.key == "orig" ? clock.rmsO : clock.rmsC))  gain \(String(format: "%+.1f", s.key == "clone" ? s.trimDb : 0)) dB")
                    .font(mono(12, .semibold)).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 8)
            Hairline()
            ZStack {
                if let v = s.editorView, s.loaded {
                    AUEditorHost(view: v, fit: s.fit)
                    if !s.editorNote.isEmpty {
                        VStack { Spacer(); Text(s.editorNote).font(ui(11)).foregroundColor(C.dim).padding(6) }
                    }
                } else {
                    VStack(spacing: 12) {
                        if s.key == "clone" && !s.loaded && !s.loading {
                            Text("CLONE: not built yet").font(ui(26, .semibold)).foregroundColor(C.dim)
                            Text("When our Audio Unit \(s.component) is installed, press RESCAN (or Fable sends rescan).")
                                .font(ui(13)).foregroundColor(C.dim)
                            BenchButton(label: "RESCAN", flashing: b.flash.contains("rescan")) { b.act(["cmd": "rescan"], .marko) }
                        } else if s.loading || (s.loaded && s.editorView == nil) {
                            ProgressView().controlSize(.large)
                            Text(s.loading ? "loading the Audio Unit …" : s.editorNote).font(ui(14)).foregroundColor(C.dim)
                        } else {
                            Text(s.error.isEmpty ? "nothing loaded" : s.error).font(ui(16)).foregroundColor(C.dim)
                            BenchButton(label: "RESCAN") { b.act(["cmd": "rescan"], .marko) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(C.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(flash ? BC.flash : (listening ? col : C.line), lineWidth: flash || listening ? 5 : 1))
        .opacity(listening ? 1 : 0.82)
    }
}

/// the plugin's own editor (an AppKit view), centred; scrolls when it is bigger than the half
struct AUEditorHost: NSViewRepresentable {
    let view: NSView
    var fit: Bool = false
    func makeNSView(context: Context) -> EditorBox { let e = EditorBox(); e.fit = fit; e.set(view); return e }
    func updateNSView(_ e: EditorBox, context: Context) { e.set(view); if e.fit != fit { e.fit = fit } }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

final class EditorBox: NSView {
    let scroll = NSScrollView()
    let doc = FlippedView()
    let holder = FlippedView()            // frame = the size shown, bounds = the editor's own size: FIT scales by bounds
    private(set) weak var child: NSView?
    private var natural = NSSize.zero
    var fit = false { didSet { needsLayout = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = false              // he sees at once that it scrolls both ways
        scroll.drawsBackground = false
        scroll.documentView = doc
        doc.addSubview(holder)
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ v: NSView) {
        guard child !== v else { return }
        child?.removeFromSuperview()
        natural = v.frame.size
        v.autoresizingMask = []
        v.setFrameOrigin(.zero)
        holder.addSubview(v)
        child = v
        v.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: v, queue: .main) { [weak self] _ in
            guard let self, let c = self.child else { return }
            if c.frame.size != self.natural { self.natural = c.frame.size; self.needsLayout = true }   // the plugin resized itself
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        guard child != nil, natural.width > 0, natural.height > 0 else { return }
        scroll.hasHorizontalScroller = !fit
        scroll.hasVerticalScroller = !fit
        let clip = scroll.contentView.bounds.size
        var shown = natural
        if fit {
            let k = min(1, min(clip.width / natural.width, clip.height / natural.height))
            shown = NSSize(width: (natural.width * k).rounded(.down), height: (natural.height * k).rounded(.down))
        }
        if holder.frame.size != shown { holder.setFrameSize(shown) }
        if holder.bounds.size != natural { holder.setBoundsSize(natural) }
        let w = max(shown.width, clip.width), h = max(shown.height, clip.height)
        doc.frame = NSRect(x: 0, y: 0, width: w, height: h)
        let o = NSPoint(x: ((w - shown.width) / 2).rounded(), y: ((h - shown.height) / 2).rounded())
        if holder.frame.origin != o { holder.setFrameOrigin(o) }
    }
}

// ---------------------------------------------------------------- transport
struct TransportBar: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    var slot = "transport"                             // v18: wraps like the control bar ("transport" / "transport.tabs")
    var body: some View {
        FlowRows(hSpacing: 14, vSpacing: 6) {
            HStack(spacing: 12) {
                BenchButton(label: b.playing ? "▶  PLAYING" : "▶  PLAY", on: b.playing, color: BC.play, flashing: b.flash.contains("play"), big: true,
                            enabled: !b.voxPath.isEmpty || !b.guitarPath.isEmpty) {
                    b.act(["cmd": "play"], .marko)
                }
                BenchButton(label: "■  STOP", flashing: b.flash.contains("stop"), big: true) { b.act(["cmd": "stop"], .marko) }
            }
            Text("\(hms(clock.pos))  /  \(hms(b.duration))").font(mono(22, .semibold)).frame(width: 250, alignment: .leading)
            if !b.downbeats.isEmpty {
                let sec: SongSection? = b.sectionAt(clock.pos)
                let line: String = barLine(b.barBeat(clock.pos), sec)
                let col: Color = sec != nil ? sectionColor(sec!.label) : C.dim
                Text(line).font(mono(15, .semibold)).foregroundColor(col).frame(width: 200, alignment: .leading)
            }
            HStack(spacing: 12) {
                BenchButton(label: "LOOP", on: b.loop, color: C.accent, flashing: b.flash.contains("loop")) { b.act(["cmd": "loop"], .marko) }
                Text(b.regionStart != nil ? "region \(hms(b.regionStart!)) – \(hms(b.regionEnd ?? 0))" : "no region (drag on a lane)")
                    .font(mono(13)).foregroundColor(b.flash.contains("region") ? BC.flash : C.dim).fixedSize()
            }
            HStack(spacing: 12) {
                BenchButton(label: "ZOOM TO REGION", enabled: b.regionStart != nil) {
                    if let a = b.regionStart, let e = b.regionEnd, e > a { b.viewStart = a; b.viewEnd = e }
                }
                BenchButton(label: "ZOOM OUT") { b.viewStart = 0; b.viewEnd = max(1, b.duration) }
            }
            SongDataSlot(p: b.panels, b: b)                      // v11: SONG DATA, after the zoom controls
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .reportsBarHeight(slot, b)
        .help("click a lane to seek, drag to select a region")
    }
}


func barLine(_ bb: (Int, Int)?, _ sec: SongSection?) -> String {
    var t = "bar –"
    if let bb { t = "bar \(bb.0).\(bb.1)" }
    if let sec { t += "  ·  \(sec.label)" }
    return t
}

// ---------------------------------------------------------------- one waveform lane (the first carries the time ruler)
struct LaneView: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    let idx: Int
    let labelW: CGFloat = 96
    var timeH: CGFloat { idx == 0 ? 22 : 0 }
    // the section band: djay's only (v11). v15 (Marko, 14.12.2026: "I don't need duplicates. I just need it 1 time"): drawn
    // here only when the SONG panel is not on screen; otherwise the SONG lane carries the one section bar.
    var secH: CGFloat { idx == 0 && !b.panels.isShown("SONG") && (!b.sections.isEmpty || !b.anKey.isEmpty) ? 22 : 0 }
    var rulerH: CGFloat { timeH + secH }

    var body: some View {
        GeometryReader { g in
            let w = max(10, g.size.width - labelW)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in draw(ctx, size, w: w) }
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: rulerH)
                    label.frame(maxHeight: .infinity)
                }.frame(width: labelW, height: g.size.height)
                Color.clear.contentShape(Rectangle())
                    .frame(width: w, height: g.size.height)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if clock.dragA == nil { clock.dragA = t(v.startLocation.x, w) }
                            clock.dragB = t(v.location.x, w)
                        }
                        .onEnded { v in
                            let a = t(v.startLocation.x, w), e = t(v.location.x, w)
                            if abs(v.location.x - v.startLocation.x) < 4 && secH > 0 && v.startLocation.y >= timeH && v.startLocation.y < rulerH {
                                b.act(["cmd": "section", "s": a], .marko)          // a click on a section block: its region
                            } else if abs(v.location.x - v.startLocation.x) < 4 { b.act(["cmd": "seek", "s": a], .marko) }
                            else { b.act(["cmd": "region", "start_s": min(a, e), "end_s": max(a, e)], .marko) }
                            clock.dragA = nil; clock.dragB = nil
                        })
                    .offset(x: labelW)
            }
            .overlay(Rectangle().stroke(b.flash.contains("lanes") ? BC.flash : Color.clear, lineWidth: 3))
        }
        .background(Color.black.opacity(0.25))
    }

    var label: some View {
        let name = idx == 0 ? "VOX" : "GUITAR"
        let prog = idx == 0 ? b.progV : b.progG
        let empty = (idx == 0 ? b.peaksV : b.peaksG).isEmpty
        let missing = (idx == 0 ? b.voxPath : b.guitarPath).isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(name).font(ui(15, .heavy)).maximizes(b.panels, "TIMELINE")
                if idx == 0 { ExpandButton(p: b.panels, name: "TIMELINE") }
            }
            if missing { Text("no file").font(ui(10)).foregroundColor(C.dim) }
            else if empty { Text("reading \(Int(prog * 100)) %").font(ui(10)).foregroundColor(C.amber) }
        }
        .padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
    }

    func t(_ x: CGFloat, _ w: CGFloat) -> Double {
        let span = max(0.001, b.viewEnd - b.viewStart)
        return max(0, min(b.duration, b.viewStart + Double(x / w) * span))
    }

    func x(_ t: Double, _ w: CGFloat) -> CGFloat {
        let span = max(0.001, b.viewEnd - b.viewStart)
        return labelW + CGFloat((t - b.viewStart) / span) * w
    }

    /// v9: the beat grid (beats faint, downbeats strong; at wide zoom every n-th bar, phrases of 4 n stronger)
    func drawGrid(_ ctx: GraphicsContext, w: CGFloat, top: CGFloat, h: CGFloat, span: Double) {
        let pxBeat = Double(w) * (60.0 / b.anBpm) / span
        let pxBar = pxBeat * 4
        if pxBeat >= 7 {
            var p = Path()
            for t in b.beats where t >= b.viewStart && t <= b.viewEnd { p.addRect(CGRect(x: x(t, w), y: top, width: 1, height: h)) }
            ctx.fill(p, with: .color(Color.white.opacity(0.10)))
        }
        var n = 1
        while Double(n) * pxBar < 7 && n < 1024 { n *= 2 }
        var p1 = Path(), p2 = Path()
        for (i, t) in b.downbeats.enumerated() where i % n == 0 && t >= b.viewStart && t <= b.viewEnd {
            let r = CGRect(x: x(t, w), y: top, width: 1, height: h)
            if (i / n) % 4 == 0 { p2.addRect(r) } else { p1.addRect(r) }
            if idx == 0 && Double(n) * pxBar >= 34 {
                ctx.draw(Text("\(i + 1)").font(mono(9)).foregroundColor(C.amber.opacity(0.8)), at: CGPoint(x: x(t, w) + 2, y: top + 1), anchor: .topLeading)
            }
        }
        ctx.fill(p1, with: .color(C.amber.opacity(0.22)))
        ctx.fill(p2, with: .color(C.amber.opacity(0.45)))
    }

    func draw(_ ctx: GraphicsContext, _ size: CGSize, w: CGFloat) {
        let span = max(0.001, b.viewEnd - b.viewStart)
        if idx == 0 {
            let steps: [Double] = [0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
            let maxTicks = max(4.0, Double(w) / 90.0)
            let step = steps.first(where: { span / $0 <= maxTicks }) ?? 600
            var tk = (b.viewStart / step).rounded(.up) * step
            while tk <= b.viewEnd {
                let px = x(tk, w)
                ctx.fill(Path(CGRect(x: px, y: timeH - 7, width: 1, height: 7)), with: .color(C.dim))
                ctx.draw(Text(hms(tk)).font(mono(10)).foregroundColor(C.dim), at: CGPoint(x: px + 3, y: 2), anchor: .topLeading)
                tk += step
            }
            ctx.fill(Path(CGRect(x: labelW, y: timeH - 1, width: w, height: 1)), with: .color(C.line))
            if secH > 0 && b.sections.isEmpty {
                ctx.draw(Text("djay sections not read yet  (djayan analyze --djay-sections)").font(ui(11, .semibold)).foregroundColor(C.amber),
                         at: CGPoint(x: labelW + 8, y: timeH + secH / 2), anchor: .leading)
            }
            if secH > 0 {                                       // section blocks (djay's): click one to loop it
                for (i, sc) in b.sections.enumerated() {
                    let x0 = max(labelW, x(sc.start, w)), x1 = min(labelW + w, x(sc.end, w))
                    guard x1 > x0 else { continue }
                    let col = sectionColor(sc.label)
                    let r = CGRect(x: x0, y: timeH + 2, width: max(1, x1 - x0 - 1), height: secH - 4)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(col.opacity(0.7)))
                    if let ra = b.regionStart, let rb = b.regionEnd, abs(ra - sc.start) < 0.01, abs(rb - sc.end) < 0.01 {
                        ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(.white), lineWidth: 1.5)
                    }
                    if x1 - x0 > 22 {
                        let t = x1 - x0 > 110 ? "\(i + 1) \(sc.label)" : sc.label
                        var c2 = ctx; c2.clip(to: Path(r))
                        c2.draw(Text(t).font(ui(10, .bold)).foregroundColor(C.onAccent), at: CGPoint(x: x0 + 4, y: timeH + secH / 2), anchor: .leading)
                    }
                }
            }
        }
        let h = size.height - rulerH
        var ra = b.regionStart, rb = b.regionEnd
        if let a = clock.dragA, let e = clock.dragB, abs(a - e) > 0.001 { ra = min(a, e); rb = max(a, e) }
        if let ra, let rb {
            let x0 = max(labelW, x(ra, w)), x1 = min(labelW + w, x(rb, w))
            if x1 > x0 {
                ctx.fill(Path(CGRect(x: x0, y: rulerH, width: x1 - x0, height: h)), with: .color(C.accent.opacity(b.loop ? 0.20 : 0.11)))
                ctx.fill(Path(CGRect(x: x0, y: rulerH, width: 1, height: h)), with: .color(C.accent))
                ctx.fill(Path(CGRect(x: x1 - 1, y: rulerH, width: 1, height: h)), with: .color(C.accent))
            }
        }
        if b.showGrid && !b.beats.isEmpty && b.anBpm > 0 { drawGrid(ctx, w: w, top: rulerH, h: h, span: span) }
        let pk = idx == 0 ? b.peaksV : b.peaksG
        let cols = pk.count / 2
        let mid = rulerH + h / 2
        if cols > 0 && b.duration > 0 && h > 4 {
            var path = Path()
            let n = Int(w)
            for px in 0..<n {
                let t0 = b.viewStart + Double(px) / Double(w) * span
                let t1 = b.viewStart + Double(px + 1) / Double(w) * span
                let c0 = max(0, min(cols - 1, Int(t0 / b.duration * Double(cols))))
                let c1 = max(c0, min(cols - 1, Int(t1 / b.duration * Double(cols))))
                var mn: Float = 0, mx: Float = 0
                for c in c0...c1 { mn = min(mn, pk[2 * c]); mx = max(mx, pk[2 * c + 1]) }
                let y0 = mid - CGFloat(mx) * (h / 2 - 3), y1 = mid - CGFloat(mn) * (h / 2 - 3)
                path.addRect(CGRect(x: labelW + CGFloat(px), y: y0, width: 1, height: max(1, y1 - y0)))
            }
            ctx.fill(path, with: .color(idx == 0 ? BC.a.opacity(0.85) : BC.b.opacity(0.85)))
        }
        let ph = x(clock.pos, w)
        if ph >= labelW && ph <= labelW + w {
            ctx.fill(Path(CGRect(x: ph - 1, y: 0, width: 2, height: size.height)), with: .color(b.playing ? BC.play : Look.text))
        }
    }
}

// ---------------------------------------------------------------- the column header: FABLE NOW, step, battery
struct ColumnHeader: View {
    @ObservedObject var b: BenchController
    @ObservedObject var desk: DeskModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("WHAT FABLE DOES  ·  every action, by mouse or by API").font(ui(10, .semibold)).foregroundColor(C.dim)
                    .maximizes(b.panels, "LOG")
                Spacer(minLength: 4)
                ExpandButton(p: b.panels, name: "LOG")
            }
            Text("FABLE NOW:").font(ui(16, .heavy)).foregroundColor(b.flash.contains("fable") ? BC.flash : C.accent)
            Text(b.fableNow).font(ui(18, .semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            TimelineView(.periodic(from: Date(), by: 1.0)) { ctx in
                VStack(alignment: .leading, spacing: 3) {
                    if b.stepTotal > 0 || !b.stepText.isEmpty {
                        Text(stepLine(ctx.date)).font(mono(13, .semibold)).foregroundColor(C.amber).lineLimit(2)
                    }
                    Text(runLine(ctx.date)).font(ui(12)).foregroundColor(desk.running ? C.amber : C.dim).lineLimit(2)
                }
            }
            if !b.engineNote.isEmpty { Text(b.engineNote).font(ui(12)).foregroundColor(C.red).lineLimit(2) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SkinPanelBack())
    }

    func stepLine(_ now: Date) -> String {
        let left = max(0, b.stepEta - now.timeIntervalSince(b.stepAt))
        var s = b.stepTotal > 0 ? "STEP \(b.stepN) / \(b.stepTotal)" : "STEP"
        if !b.stepText.isEmpty { s += "  ·  \(b.stepText)" }
        if b.stepEta > 0 { s += "  ·  ETA \(clock(left))" }
        return s
    }

    func runLine(_ now: Date) -> String {
        if desk.running { return "BATTERY  test \(desk.n) / \(desk.total)  ·  \(desk.current)  ·  ETA \(clock(desk.timeLeft(now)))" }
        if desk.runState != "idle" { return "last battery run: \(desk.runState)  ·  \(desk.runTitle)" }
        return "no battery running"
    }
}

// ---------------------------------------------------------------- the log column (AppKit text: selectable, fast)
final class LogColumn: NSView {
    let headH: CGFloat = 170
    var monH: CGFloat { monBig ? 330 : 40 }  // v11: one compact row; ⤢ = the full AAM strip (v10)
    var showLog = true { didSet { needsLayout = true } }
    var showMon = true { didSet { needsLayout = true } }
    var monBig = false { didSet { if monBig != oldValue { monitor.isHidden = !monBig; monitorRow.isHidden = monBig; needsLayout = true } } }
    let header: NSView
    let monitor: NSView
    let monitorRow: NSView
    let scroll: NSScrollView
    let tv: NSTextView
    let jump = NSButton(title: "↓ jump to newest", target: nil, action: nil)
    let honey = HoneycombNSView(tint: Look.honeyNS, strength: 0.05)   // v23: the soft honeycomb behind the log (kits/honeycomb)
    private var lines = 0
    static let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    static let bold = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .bold)

    init(b: BenchController) {
        let h = NSHostingView(rootView: SkinRoot(content: ColumnHeader(b: b, desk: b.desk ?? DeskModel())))
        h.sizingOptions = []
        header = h
        let mh = NSHostingView(rootView: SkinRoot(content: MonitorPanel(b: b)))
        mh.sizingOptions = []
        monitor = mh
        let mr = NSHostingView(rootView: SkinRoot(content: MonitorRow(b: b)))
        mr.sizingOptions = []
        monitorRow = mr
        let sv = NSTextView.scrollableTextView()
        scroll = sv
        tv = sv.documentView as! NSTextView
        super.init(frame: NSRect(x: 0, y: 0, width: 480, height: 800))
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false                       // v23: the honeycomb shows through; the page colour is the window's
        tv.backgroundColor = Look.nsBg
        tv.textContainerInset = NSSize(width: 6, height: 6)
        scroll.drawsBackground = false
        scroll.backgroundColor = tv.backgroundColor
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        addSubview(honey)
        addSubview(header)
        addSubview(scroll)
        addSubview(monitor)
        addSubview(monitorRow)
        monitor.isHidden = true
        addSubview(jump)
        jump.target = self
        jump.action = #selector(jumpNow)
        jump.bezelStyle = .rounded
        jump.isHidden = true
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        honey.frame = bounds
        let hH = showLog ? headH : 0
        header.isHidden = !showLog; scroll.isHidden = !showLog
        header.frame = NSRect(x: 0, y: 0, width: w, height: hH)
        var mH: CGFloat = showMon ? (showLog ? min(monH, max(0, h - hH - 80)) : h) : 0
        if showMon && !showLog && !monBig { mH = min(h, 40) }
        scroll.frame = NSRect(x: 0, y: hH, width: w, height: max(0, h - hH - mH))
        let mv = monBig ? monitor : monitorRow
        monitor.isHidden = !(showMon && monBig); monitorRow.isHidden = !(showMon && !monBig)
        mv.frame = NSRect(x: 0, y: showLog ? h - mH : 0, width: w, height: mH)
        jump.sizeToFit()
        jump.frame.origin = NSPoint(x: max(4, w - jump.frame.width - 22), y: max(hH, h - mH - jump.frame.height - 10))
        if !showLog { jump.isHidden = true }
    }

    var atBottom: Bool {
        let vis = scroll.contentView.bounds
        return vis.maxY >= tv.frame.height - 30
    }

    @objc func scrolled() { jump.isHidden = atBottom }
    @objc func jumpNow() { tv.scrollToEndOfDocument(nil); jump.isHidden = true }

    static func color(_ src: String) -> NSColor {
        switch src {
        case "FABLE": return Warm.ns(0xf5b84a)          // v22: no blue; Fable amber, its touch a white ring
        case "MARKO": return Warm.ns(0x5fd08a)
        case "DESK": return Warm.ns(0xe9b44c)
        case "BUILD": return Warm.ns(0xff7a9a)
        case "ERROR": return Warm.ns(0xff5a4a)
        case "LINK": return Warm.ns(0xc76a8a)
        case "DJAY": return Warm.ns(0xf5b84a)
        default: return Warm.ns(0x9a9ca0)
        }
    }

    static func attr(_ l: BenchLine) -> NSAttributedString {
        let m = NSMutableAttributedString()
        m.append(NSAttributedString(string: l.time + "  ", attributes: [.font: font, .foregroundColor: Warm.ns(0x9a9ca0)]))
        m.append(NSAttributedString(string: l.src.padding(toLength: 6, withPad: " ", startingAt: 0) + " ",
                                    attributes: [.font: bold, .foregroundColor: color(l.src)]))
        let tc: NSColor = l.src == "ERROR" ? color("ERROR") : NSColor(Look.text)
        m.append(NSAttributedString(string: l.text + "\n", attributes: [.font: font, .foregroundColor: tc]))
        return m
    }

    func fill(_ ls: [BenchLine]) {
        let m = NSMutableAttributedString()
        for l in ls.suffix(2000) { m.append(LogColumn.attr(l)) }
        tv.textStorage?.setAttributedString(m)
        lines = min(2000, ls.count)
        tv.scrollToEndOfDocument(nil)
    }

    func append(_ l: BenchLine) {
        guard let ts = tv.textStorage else { return }
        let bottom = atBottom
        ts.append(LogColumn.attr(l))
        lines += 1
        if lines > 2200 {
            let str = ts.string as NSString
            var idx = 0, cut = 0
            while cut < lines - 2000 {
                let r = str.range(of: "\n", options: [], range: NSRange(location: idx, length: str.length - idx))
                if r.location == NSNotFound { break }
                idx = r.location + 1; cut += 1
            }
            ts.deleteCharacters(in: NSRange(location: 0, length: idx))
            lines -= cut
        }
        if bottom { tv.scrollToEndOfDocument(nil) } else { jump.isHidden = false }
    }
}

// ---------------------------------------------------------------- the grid
/// a split of two panes with a visible, draggable divider; remembers its position (a fraction, or the second pane's size).
/// v8: our own view, not NSSplitView (whose internal divider positions drew ghost dividers where it thought they were).
final class BenchSplit: NSView {
    let key: String
    let min0: CGFloat
    let min1: CGFloat
    let fromEnd: Bool
    let def: Double
    let isVertical: Bool
    let handle = DividerHandle()
    let thickness: CGFloat = 7
    private var value: Double                 // fromEnd: the second pane's size in points; else the first pane's fraction
    var show = 3 { didSet { if show != oldValue { needsLayout = true } } }          // v11: bit 0 = pane a shown, bit 1 = pane b
    var forceB: CGFloat? { didSet { if forceB != oldValue { needsLayout = true } } } // v11: pane b gets exactly this size
    private let a: NSView
    private let b: NSView

    init(key: String, vertical: Bool, min0: CGFloat, min1: CGFloat, fromEnd: Bool = false, def: Double, _ a: NSView, _ b: NSView) {
        self.key = key; self.min0 = min0; self.min1 = min1; self.fromEnd = fromEnd; self.def = def
        self.isVertical = vertical; self.a = a; self.b = b
        self.value = UserDefaults.standard.object(forKey: "bench.split." + key) as? Double ?? def
        super.init(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
        addSubview(a); addSubview(b); addSubview(handle)
        handle.split = self
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    var total: CGFloat { isVertical ? bounds.width : bounds.height }
    var defaultsKey: String { "bench.split." + key }

    func clamp(_ p: CGFloat) -> CGFloat {
        let hi = total - min1 - thickness
        if hi < min0 { return max(0, (total - thickness) * (min0 / max(1, min0 + min1))) }
        return max(min0, min(hi, p))
    }

    var position: CGFloat {
        clamp(fromEnd ? total - CGFloat(value) - thickness : CGFloat(value) * total)
    }

    override func layout() {
        super.layout()
        var p = position, t = thickness
        let bd = bounds
        a.isHidden = show & 1 == 0; b.isHidden = show & 2 == 0
        handle.isHidden = show != 3 || forceB != nil
        if show == 1 { p = total; t = 0 } else if show == 2 { p = 0; t = 0 }
        else if let f = forceB { p = max(0, total - f); t = 0 }
        if isVertical {
            a.frame = NSRect(x: 0, y: 0, width: p, height: bd.height)
            handle.frame = NSRect(x: p, y: 0, width: t, height: bd.height)
            b.frame = NSRect(x: p + t, y: 0, width: max(0, bd.width - p - t), height: bd.height)
        } else {
            a.frame = NSRect(x: 0, y: 0, width: bd.width, height: p)
            handle.frame = NSRect(x: 0, y: p, width: bd.width, height: t)
            b.frame = NSRect(x: 0, y: p + t, width: bd.width, height: max(0, bd.height - p - t))
        }
        window?.invalidateCursorRects(for: handle)
    }

    /// the divider dragged to `p` (in this view's coordinates, the divider's leading edge)
    func drag(to p: CGFloat) {
        guard total > 50 else { return }
        let q = clamp(p)
        value = fromEnd ? Double(total - q - thickness) : Double(q / total)
        UserDefaults.standard.set(value, forKey: defaultsKey)
        needsLayout = true
    }

    func restore() { value = UserDefaults.standard.object(forKey: defaultsKey) as? Double ?? def; needsLayout = true }

    func reset() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        value = def
        needsLayout = true
    }
}

/// the divider itself: drawn, with the resize cursor, and dragged
final class DividerHandle: NSView {
    weak var split: BenchSplit?
    private var grab: CGFloat = 0
    override var isFlipped: Bool { true }

    override func draw(_ r: NSRect) {
        NSColor(Look.panel).setFill(); bounds.fill()
        guard let s = split else { return }
        Warm.ns(0x4a4c52).setFill()
        let g = s.isVertical ? NSRect(x: bounds.midX - 0.5, y: bounds.midY - 18, width: 1, height: 36)
                             : NSRect(x: bounds.midX - 18, y: bounds.midY - 0.5, width: 36, height: 1)
        g.fill()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: (split?.isVertical ?? true) ? .resizeLeftRight : .resizeUpDown)
    }

    override func mouseDown(with e: NSEvent) {
        guard let s = split else { return }
        let p = s.convert(e.locationInWindow, from: nil)
        grab = s.isVertical ? p.x - frame.minX : p.y - frame.minY
    }

    override func mouseDragged(with e: NSEvent) {
        guard let s = split else { return }
        let p = s.convert(e.locationInWindow, from: nil)
        s.drag(to: (s.isVertical ? p.x : p.y) - grab)
    }
}

/// a fixed-height head over a body that takes the rest
final class HeadBody: NSView {
    let head: NSView
    let body: NSView
    var headH: CGFloat { didSet { if headH != oldValue { head.isHidden = headH <= 0; needsLayout = true } } }   // v12: 0 = no head
    init(_ head: NSView, _ body: NSView, headH: CGFloat) {
        self.head = head; self.body = body; self.headH = headH
        super.init(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
        addSubview(head); addSubview(body)
        head.isHidden = headH <= 0
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        head.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headH)
        body.frame = NSRect(x: 0, y: headH, width: bounds.width, height: max(0, bounds.height - headH))
    }
}

func hosted<V: View>(_ v: V) -> NSView {
    let h = NSHostingView(rootView: SkinRoot(content: v))        // sliders and progress in the accent (v22: pink-red)
    h.sizingOptions = []
    return h
}

/// the whole bench window: [ [controls / [ORIGINAL | CLONE] / [transport / [VOX / GUITAR]]] | log column ]
final class BenchLayout {
    let root: BenchSplit
    let outer: HeadBody                 // v12: the window's content: [TABS head | root]; the head is 0 high in GRID
    var tabs: TabBox!
    var benchTab = "bench"
    weak var panelsRef: Panels?

    func showTab(_ t: String) { benchTab = t; refreshTab() }
    func refreshTab() {
        if benchTab == "desk" { tabs.show(1); return }
        if let p = panelsRef, p.tabs, p.tab == "SONG DATA" { tabs.show(2); return }
        tabs.show(0)
    }
    let splits: [BenchSplit]
    var editors: BenchSplit!, songLanes: BenchSplit!, rowsS: BenchSplit!, col: LogColumn!
    var mainHB: HeadBody!, bottomHB: HeadBody!
    /// v18: the measured height of each wrapping bar ("bar", "transport", and their TABS twins); apply() gives them that room
    var barH: [String: CGFloat] = [:]
    func barHeight(_ slot: String, _ h: CGFloat) {
        guard h > 1 else { return }
        let r = h.rounded(.up)
        if barH[slot] == r { return }
        barH[slot] = r
        if let p = panelsRef { apply(p) }
    }
    private var sub: AnyCancellable?

    /// v11: the panel toggles and expand applied to the splits (Panels.visible); v12: TABS, one panel at a time
    func apply(_ p: Panels) {
        panelsRef = p
        if p.tabs {
            outer.headH = barH["bar.tabs"].map { $0 + max(64, barH["transport.tabs"] ?? 64) } ?? 128
            mainHB.headH = 0; bottomHB.headH = 0
            let t = p.tab
            root.forceB = nil; rowsS.forceB = nil
            root.show = (t == "LOG" || t == "MONITOR") ? 2 : 1
            col.showLog = t == "LOG"; col.showMon = t == "MONITOR"; col.monBig = t == "MONITOR"
            switch t {
            case "ORIGINAL": rowsS.show = 1; editors.show = 1
            case "CLONE": rowsS.show = 1; editors.show = 2
            case "SONG": rowsS.show = 2; songLanes.show = 1
            case "TIMELINE": rowsS.show = 2; songLanes.show = 2
            default: rowsS.show = 3; editors.show = 3; songLanes.show = 3
            }
            refreshTab()
            outer.needsLayout = true
            return
        }
        outer.headH = 0; mainHB.headH = barH["bar"] ?? 62; bottomHB.headH = max(64, barH["transport"] ?? 64)
        refreshTab()
        let v = p.visible
        let O = v.contains("ORIGINAL"), Cl = v.contains("CLONE"), S = v.contains("SONG"), T = v.contains("TIMELINE")
        let L = v.contains("LOG"), M = v.contains("MONITOR")
        editors.show = (O ? 1 : 0) | (Cl ? 2 : 0)
        if editors.show == 0 { editors.show = 3 }
        songLanes.show = (S ? 1 : 0) | (T ? 2 : 0)
        if songLanes.show == 0 { songLanes.show = 3 }
        let top = O || Cl, bot = S || T
        rowsS.show = top ? 3 : 2
        rowsS.forceB = (top && !bot) ? bottomHB.headH : nil
        let leftOn = top || bot || !(L || M)
        // the left side always keeps its control bar (the panel boxes live there): with nothing else on it, it shrinks
        root.show = (L || M) ? 3 : 1
        root.forceB = leftOn ? nil : max(300, root.bounds.width - 620)
        if !leftOn { rowsS.show = 2; rowsS.forceB = nil; songLanes.show = 3 }
        col.showLog = L; col.showMon = M
        col.monBig = M && (p.expanded == "MONITOR" || p.maxed == "MONITOR")
    }

    init(b: BenchController) {
        let lanes = BenchSplit(key: "lanes", vertical: false, min0: 60, min1: 40, def: 0.5,
                               hosted(LaneView(b: b, clock: b.clock, idx: 0)), hosted(LaneView(b: b, clock: b.clock, idx: 1)))
        let songAndLanes = BenchSplit(key: "song", vertical: false, min0: 90, min1: 100, def: 0.34,
                                      hosted(SongView(b: b, clock: b.clock)), lanes)      // v11: the song as djay shows it
        let bottom = HeadBody(hosted(TransportBar(b: b, clock: b.clock).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(SkinPanelBack())), songAndLanes, headH: 64)
        bottomHB = bottom
        let editors = BenchSplit(key: "editors", vertical: true, min0: 260, min1: 260, def: 0.5,
                                 hosted(SidePanel(b: b, s: b.orig, clock: b.clock)), hosted(SidePanel(b: b, s: b.clone, clock: b.clock)))
        let rows = BenchSplit(key: "rows", vertical: false, min0: 240, min1: 64 + 200, def: 0.60, editors, bottom)
        let deskPane = hosted(DeskView(model: b.desk ?? DeskModel()))
        let tb = TabBox(rows, deskPane, hosted(SongDataPanel(b: b)))      // v12: the third pane is the SONG DATA tab
        tabs = tb
        let main = HeadBody(hosted(ControlBar(b: b, clock: b.clock).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(SkinPanelBack())), tb, headH: 62)
        mainHB = main
        let col = LogColumn(b: b)
        b.logView = col
        root = BenchSplit(key: "column", vertical: true, min0: 700, min1: 220, fromEnd: true, def: 420, main, col)
        outer = HeadBody(hosted(TabsHead(b: b, clock: b.clock, p: b.panels)), root, headH: 0)
        splits = [root, rows, editors, songAndLanes, lanes]
        self.editors = editors; self.songLanes = songAndLanes; self.rowsS = rows; self.col = col
        sub = b.panels.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self, weak b] _ in
            DispatchQueue.main.async { if let self, let b { self.apply(b.panels) } }
        }
        DispatchQueue.main.async { [weak self] in self?.apply(b.panels) }
    }

    /// outer first, so the inner splits are measured in their real size
    func restore() {
        for s in splits {
            s.restore()
            s.window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func reset() {
        for s in splits {
            s.reset()
            s.window?.contentView?.layoutSubtreeIfNeeded()
        }
    }
}

// ---------------------------------------------------------------- screens
/// Marko, 13.12.2026 (v6): "show me the benchmark for cloning the plugin and run it so it works on the left screen ... On the
/// right screen, put a streaming test." Each window keeps the screen and frame it was last on (setFrameAutosaveName);
/// a window whose screen is gone goes to the main display. Window > Move to screen, or the API (move_window), moves it.
enum Screens {
    static func name(_ sc: NSScreen) -> String { sc.localizedName }

    static func find(_ q: String) -> NSScreen? {
        let all = NSScreen.screens
        let k = q.lowercased()
        if k == "main" { return all.first }
        if k == "builtin" || k == "built-in" || k == "macbook" { return all.first(where: { isBuiltIn($0) }) }
        if let n = Int(k), n >= 1, n <= all.count { return all[n - 1] }
        return all.first(where: { $0.localizedName.lowercased().contains(k) })
    }

    static func isBuiltIn(_ sc: NSScreen) -> Bool {
        if let n = sc.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           CGDisplayIsBuiltin(CGDirectDisplayID(n.uint32Value)) != 0 { return true }
        return sc.localizedName.localizedCaseInsensitiveContains("built-in")
    }

    /// v25 (Marko, 23.12.2026: "You don't grab my windows"): a window on the screen or in the Dock is never moved, and a saved
    /// place stays exactly as he left it while any part of it is on a screen. Its screen gone, or no saved place: fitted, on the
    /// screen it is on, else the main display.
    static func place(_ w: NSWindow, saved: Bool, preferred: NSSize) {
        var f = w.frame
        if w.isVisible || w.isMiniaturized || (saved && NSScreen.screens.contains(where: { $0.frame.intersects(f) })) { return }
        let mid = NSPoint(x: f.midX, y: f.midY)
        let on = NSScreen.screens.first(where: { $0.frame.contains(mid) })
        guard let sc = on ?? NSScreen.screens.first else { return }
        let v = sc.visibleFrame
        if on == nil {
            let size = NSSize(width: min(preferred.width, v.width), height: min(preferred.height, v.height))
            f = NSRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height)
        }
        f = fit(f, in: v)
        if f != w.frame { w.setFrame(f, display: true) }
    }

    static func fit(_ r: NSRect, in v: NSRect) -> NSRect {
        var f = r
        f.size.width = min(f.width, v.width); f.size.height = min(f.height, v.height)
        f.origin.x = max(v.minX, min(v.maxX - f.width, f.origin.x))
        f.origin.y = max(v.minY, min(v.maxY - f.height, f.origin.y))
        return f
    }

    /// to another screen: the same size (fitted), centred there; the autosaved frame remembers it
    static func move(_ w: NSWindow, to sc: NSScreen) {
        let v = sc.visibleFrame
        let size = NSSize(width: min(w.frame.width, v.width), height: min(w.frame.height, v.height))
        w.setFrame(NSRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height), display: true)
        w.saveFrame(usingName: w.frameAutosaveName)
    }
}

/// Window > Move Desk / Bench to screen …: the screens by name, filled when the menu opens
final class ScreenMenu: NSObject, NSMenuDelegate {
    static let shared = ScreenMenu()
    var desk: () -> NSWindow? = { nil }

    func install() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(Lessons.menuItem())                       // v13: Lessons ⌘L
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit \(APP_NAME)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(NSMenuItem.separator())
        for (t, tag) in [("Move the window to screen", 2)] {
            let it = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: t); sub.delegate = self
            it.tag = tag
            it.submenu = sub
            win.addItem(it)
        }
        winItem.submenu = win
        NSApp.mainMenu = main
        NSApp.windowsMenu = win
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let tag = menu.title.contains("Bench") ? 2 : 1
        for (i, sc) in NSScreen.screens.enumerated() {
            let it = NSMenuItem(title: "\(i + 1)  \(sc.localizedName)\(i == 0 ? "  (main)" : "")", action: #selector(pick(_:)), keyEquivalent: "")
            it.target = self
            it.tag = tag * 100 + i
            menu.addItem(it)
        }
    }

    @objc func pick(_ it: NSMenuItem) {
        let which = it.tag / 100, i = it.tag % 100
        guard i < NSScreen.screens.count else { return }
        let sc = NSScreen.screens[i]
        if which == 1 { if let w = desk() { Screens.move(w, to: sc) } }
        else { BenchController.shared.act(["cmd": "move_window", "window": "bench", "screen": String(i + 1)], .marko) }
    }
}

/// the two tabs of the one window: the bench grid, or the desk (both stay alive; only one is shown)
final class TabBox: NSView {
    let panes: [NSView]
    private var shown = 0
    init(_ all: NSView...) {
        panes = all
        super.init(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
        for (k, p) in all.enumerated() { addSubview(p); p.isHidden = k != 0 }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    func show(_ i: Int) { shown = i; for (k, p) in panes.enumerated() { p.isHidden = k != i }; needsLayout = true }
    override func layout() { super.layout(); for p in panes { p.frame = bounds } }
}

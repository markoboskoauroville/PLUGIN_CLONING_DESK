// THE BENCH, drawn: the activity strip (what Fable does now, the test n/N and ETA, the log of every action with its
// source), the A/B bar, the two halves ORIGINAL | CLONE with each plugin's own editor, the transport and the two
// waveform lanes VOX and GUITAR with a shared playhead, region and loop. A control Fable touches flashes orange.
import AppKit
import SwiftUI

enum BC {
    static let a = Color(red: 0.25, green: 0.78, blue: 1.0)       // ORIGINAL, side A
    static let b = Color(red: 0.72, green: 0.52, blue: 1.0)       // CLONE, side B
    static let flash = Color(red: 1.0, green: 0.55, blue: 0.10)
    static let play = Color(red: 0.30, green: 0.90, blue: 0.45)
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
                .foregroundColor(on ? Color.black : (enabled ? C.text : C.dim))
                .padding(.horizontal, big ? 26 : 12).padding(.vertical, big ? 12 : 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? color : Color.white.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(flashing ? BC.flash : (on ? color : C.line), lineWidth: flashing ? 4 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .animation(.easeOut(duration: 0.15), value: flashing)
    }
}

struct BenchView: View {
    @ObservedObject var b: BenchController
    @ObservedObject var desk: DeskModel
    let clock: BenchClock

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Color.clear.frame(width: 70)
                Text("THE BENCH  ·  ORIGINAL (A)  |  CLONE (B)").font(ui(13, .bold)).tracking(1.2)
                Spacer()
                Text("black box only: hosted through Apple's Audio Unit API").font(ui(10)).foregroundColor(C.dim)
                Text("v\(VERSION)").font(ui(11, .semibold)).foregroundColor(C.dim)
            }.padding(.horizontal, 12).frame(height: 28)
            ActivityStrip(b: b, desk: desk).frame(height: 128)
            Hairline()
            ControlBar(b: b, clock: clock)
            Hairline()
            HStack(spacing: 12) {
                SidePanel(b: b, s: b.orig, clock: clock)
                SidePanel(b: b, s: b.clone, clock: clock)
            }
            .padding(10)
            Hairline()
            TransportBar(b: b, clock: clock)
            LanesView(b: b, clock: clock).frame(height: 250)
        }
        .background(C.bg)
        .foregroundColor(C.text)
    }
}

// ---------------------------------------------------------------- activity strip
struct ActivityStrip: View {
    @ObservedObject var b: BenchController
    @ObservedObject var desk: DeskModel
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("FABLE NOW:").font(ui(24, .heavy)).foregroundColor(b.flash.contains("fable") ? BC.flash : C.accent)
                    Text(b.fableNow).font(ui(24, .semibold)).lineLimit(2)
                }
                TimelineView(.periodic(from: Date(), by: 1.0)) { ctx in
                    Text(runLine(ctx.date)).font(ui(15, .semibold)).foregroundColor(desk.running ? C.amber : C.dim).lineLimit(1)
                }
                if !b.engineNote.isEmpty { Text(b.engineNote).font(ui(13)).foregroundColor(C.red) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text("BENCH LOG  ·  MARKO = by mouse, FABLE = by API").font(ui(10, .semibold)).foregroundColor(C.dim)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(b.log) { l in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(l.time).font(mono(11)).foregroundColor(C.dim)
                                Text(l.src).font(mono(11, .bold)).foregroundColor(l.src == "FABLE" ? BC.flash : (l.src == "MARKO" ? BC.play : C.dim))
                                    .frame(width: 50, alignment: .leading)
                                Text(l.text).font(mono(11)).lineLimit(1).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .frame(width: 900)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    func runLine(_ now: Date) -> String {
        if desk.running {
            return "TEST \(desk.n) / \(desk.total)  ·  \(desk.current)  ·  ETA \(clock(desk.timeLeft(now)))"
        }
        if desk.runState != "idle" { return "last battery run: \(desk.runState)  ·  \(desk.runTitle)" }
        return "no battery running"
    }
}

// ---------------------------------------------------------------- A/B, match, link, master, stems
struct ControlBar: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    var body: some View {
        HStack(spacing: 14) {
            Text("LISTEN").font(ui(12, .bold)).foregroundColor(C.dim)
            BenchButton(label: "A · ORIGINAL", on: b.listening == "orig", color: BC.a, flashing: b.flash.contains("listen.orig"), big: true) {
                b.act(["cmd": "listen", "side": "orig"], .marko)
            }
            BenchButton(label: "B · CLONE", on: b.listening == "clone", color: BC.b, flashing: b.flash.contains("listen.clone"), big: true) {
                b.act(["cmd": "listen", "side": "clone"], .marko)
            }
            Rectangle().fill(C.line).frame(width: 1, height: 36)
            BenchButton(label: "LEVEL MATCH", on: b.match, color: C.amber, flashing: b.flash.contains("match")) { b.act(["cmd": "match"], .marko) }
            Text(b.match ? "clone trim \(String(format: "%+.1f", b.clone.trimDb)) dB" : "A \(dbText(clock.rmsO))  ·  B \(dbText(clock.rmsC))")
                .font(mono(12)).foregroundColor(C.dim).frame(width: 210, alignment: .leading)
            BenchButton(label: "LINK A → B", on: b.link, color: C.green, flashing: b.flash.contains("link")) { b.act(["cmd": "link"], .marko) }
            Rectangle().fill(C.line).frame(width: 1, height: 36)
            ForEach(["vox", "guitar"], id: \.self) { st in
                Text(st.uppercased()).font(ui(12, .bold))
                BenchButton(label: "S", on: b.solo == st, color: C.amber, flashing: b.flash.contains("solo.\(st)")) {
                    b.act(["cmd": "solo", "stem": st, "toggle": true], .marko)
                }
                BenchButton(label: "M", on: st == "vox" ? b.muteV : b.muteG, color: C.red, flashing: b.flash.contains("mute.\(st)")) {
                    b.act(["cmd": "mute", "stem": st], .marko)
                }
            }
            Rectangle().fill(C.line).frame(width: 1, height: 36)
            BenchButton(label: "RESCAN", flashing: b.flash.contains("rescan")) { b.act(["cmd": "rescan"], .marko) }
            Spacer()
            Text("MASTER").font(ui(12, .bold)).foregroundColor(b.flash.contains("master") ? BC.flash : C.dim)
            Slider(value: Binding(get: { b.masterDb }, set: { v in b.act(["cmd": "master_db", "db": v], .marko, quiet: true) }),
                   in: -60...0, onEditingChanged: { editing in
                       if !editing { b.addLog(.marko, String(format: "MASTER %.1f dB", b.masterDb)) }
                   })
                .frame(width: 260)
            Text(String(format: "%.1f dB", b.masterDb)).font(mono(13, .semibold)).frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 14).frame(height: 62)
    }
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
            HStack(alignment: .center, spacing: 12) {
                Text("\(s.letter) · \(s.title)").font(ui(30, .heavy)).foregroundColor(col)
                if listening {
                    Text("LISTENING").font(ui(15, .heavy)).foregroundColor(.black)
                        .padding(.horizontal, 10).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 4).fill(col))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.loaded ? "\(s.name)  \(s.version)" : (s.loading ? "loading …" : "not loaded")).font(ui(15, .semibold))
                    Text(s.loaded ? "latency \(Int((s.latencyS * b.sr).rounded())) samples  ·  \(s.params.count) parameters  ·  \(s.component)" : s.component)
                        .font(mono(11)).foregroundColor(C.dim)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("RMS 3 s  \(dbText(s.key == "orig" ? clock.rmsO : clock.rmsC))").font(mono(13, .semibold))
                    Text(s.key == "clone" ? "gain \(String(format: "%+.1f", s.trimDb)) dB" : "gain +0.0 dB").font(mono(11)).foregroundColor(C.dim)
                }
                BenchButton(label: "LISTEN", on: listening, color: col, flashing: b.flash.contains("listen.\(s.key)")) {
                    b.act(["cmd": "listen", "side": s.key], .marko)
                }
                BenchButton(label: s.bypass ? "BYPASSED" : "BYPASS", on: s.bypass, color: C.red, flashing: b.flash.contains("bypass.\(s.key)"), enabled: s.loaded) {
                    b.act(["cmd": "bypass", "side": s.key], .marko)
                }
                BenchButton(label: "DELTA", on: s.delta, color: C.amber, flashing: b.flash.contains("delta.\(s.key)"), enabled: s.loaded && s.deltaParam != nil) {
                    b.act(["cmd": "delta", "side": s.key], .marko)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Hairline()
            ZStack {
                if let v = s.editorView, s.loaded {
                    AUEditorHost(view: v)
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
    func makeNSView(context: Context) -> EditorBox { let e = EditorBox(); e.set(view); return e }
    func updateNSView(_ e: EditorBox, context: Context) { e.set(view) }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

final class EditorBox: NSView {
    let scroll = NSScrollView()
    let doc = FlippedView()
    private(set) weak var child: NSView?
    private var size = NSSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = doc
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ v: NSView) {
        guard child !== v else { return }
        child?.removeFromSuperview()
        size = v.frame.size
        v.autoresizingMask = []
        doc.addSubview(v)
        child = v
        v.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: v, queue: .main) { [weak self] _ in
            guard let self, let c = self.child else { return }
            if c.frame.size != self.size { self.size = c.frame.size; self.needsLayout = true }
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        guard let c = child else { return }
        let clip = scroll.contentView.bounds.size
        let w = max(size.width, clip.width), h = max(size.height, clip.height)
        doc.frame = NSRect(x: 0, y: 0, width: w, height: h)
        let o = NSPoint(x: ((w - size.width) / 2).rounded(), y: ((h - size.height) / 2).rounded())
        if c.frame.origin != o { c.setFrameOrigin(o) }
    }
}

// ---------------------------------------------------------------- transport
struct TransportBar: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    var body: some View {
        HStack(spacing: 14) {
            BenchButton(label: b.playing ? "▶  PLAYING" : "▶  PLAY", on: b.playing, color: BC.play, flashing: b.flash.contains("play"), big: true,
                        enabled: !b.voxPath.isEmpty || !b.guitarPath.isEmpty) {
                b.act(["cmd": "play"], .marko)
            }
            BenchButton(label: "■  STOP", flashing: b.flash.contains("stop"), big: true) { b.act(["cmd": "stop"], .marko) }
            Text("\(hms(clock.pos))  /  \(hms(b.duration))").font(mono(24, .semibold)).frame(width: 300, alignment: .leading)
            BenchButton(label: "LOOP", on: b.loop, color: C.accent, flashing: b.flash.contains("loop")) { b.act(["cmd": "loop"], .marko) }
            Text(b.regionStart != nil ? "region \(hms(b.regionStart!)) – \(hms(b.regionEnd ?? 0))" : "no region (drag on a lane)")
                .font(mono(13)).foregroundColor(b.flash.contains("region") ? BC.flash : C.dim)
            BenchButton(label: "ZOOM TO REGION", enabled: b.regionStart != nil) {
                if let a = b.regionStart, let e = b.regionEnd, e > a { b.viewStart = a; b.viewEnd = e }
            }
            BenchButton(label: "ZOOM OUT") { b.viewStart = 0; b.viewEnd = max(1, b.duration) }
            Spacer()
            Text("click a lane to seek, drag to select a region").font(ui(11)).foregroundColor(C.dim)
        }
        .padding(.horizontal, 14).frame(height: 64)
    }
}

// ---------------------------------------------------------------- the two lanes, ruler, playhead
struct LanesView: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    @State private var dragA: Double? = nil
    @State private var dragB: Double? = nil
    let labelW: CGFloat = 96
    let rulerH: CGFloat = 22

    var body: some View {
        GeometryReader { g in
            let w = max(10, g.size.width - labelW)
            let laneH = (g.size.height - rulerH) / 2
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in drawAll(ctx, size, w: w, laneH: laneH) }
                // labels
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: rulerH)
                    laneLabel("VOX", b.progV, b.peaksV.isEmpty, b.voxPath.isEmpty).frame(height: laneH)
                    laneLabel("GUITAR", b.progG, b.peaksG.isEmpty, b.guitarPath.isEmpty).frame(height: laneH)
                }.frame(width: labelW)
                // the hit area
                Color.clear.contentShape(Rectangle())
                    .frame(width: w, height: g.size.height)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if dragA == nil { dragA = t(v.startLocation.x, w) }
                            dragB = t(v.location.x, w)
                        }
                        .onEnded { v in
                            let a = t(v.startLocation.x, w), e = t(v.location.x, w)
                            if abs(v.location.x - v.startLocation.x) < 4 { b.act(["cmd": "seek", "s": a], .marko) }
                            else { b.act(["cmd": "region", "start_s": min(a, e), "end_s": max(a, e)], .marko) }
                            dragA = nil; dragB = nil
                        })
                    .offset(x: labelW)
            }
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(b.flash.contains("lanes") ? BC.flash : Color.clear, lineWidth: 4))
        }
        .background(Color.black.opacity(0.25))
    }

    func laneLabel(_ name: String, _ prog: Double, _ empty: Bool, _ missing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(ui(15, .heavy))
            if missing { Text("no file").font(ui(10)).foregroundColor(C.dim) }
            else if empty { Text("reading \(Int(prog * 100)) %").font(ui(10)).foregroundColor(C.amber) }
        }
        .padding(.leading, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    func t(_ x: CGFloat, _ w: CGFloat) -> Double {
        let span = max(0.001, b.viewEnd - b.viewStart)
        return max(0, min(b.duration, b.viewStart + Double(x / w) * span))
    }

    func x(_ t: Double, _ w: CGFloat) -> CGFloat {
        let span = max(0.001, b.viewEnd - b.viewStart)
        return labelW + CGFloat((t - b.viewStart) / span) * w
    }

    func drawAll(_ ctx: GraphicsContext, _ size: CGSize, w: CGFloat, laneH: CGFloat) {
        // ruler
        let span = max(0.001, b.viewEnd - b.viewStart)
        let steps: [Double] = [0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
        let step = steps.first(where: { span / $0 <= 24 }) ?? 600
        var tk = (b.viewStart / step).rounded(.up) * step
        while tk <= b.viewEnd {
            let px = x(tk, w)
            ctx.fill(Path(CGRect(x: px, y: rulerH - 7, width: 1, height: 7)), with: .color(C.dim))
            ctx.draw(Text(hms(tk)).font(mono(10)).foregroundColor(C.dim), at: CGPoint(x: px + 3, y: 2), anchor: .topLeading)
            tk += step
        }
        ctx.fill(Path(CGRect(x: labelW, y: rulerH - 1, width: w, height: 1)), with: .color(C.line))
        // region (or the one being dragged)
        var ra = b.regionStart, rb = b.regionEnd
        if let a = dragA, let e = dragB, abs(a - e) > 0.001 { ra = min(a, e); rb = max(a, e) }
        if let ra, let rb {
            let x0 = max(labelW, x(ra, w)), x1 = min(labelW + w, x(rb, w))
            if x1 > x0 {
                ctx.fill(Path(CGRect(x: x0, y: rulerH, width: x1 - x0, height: size.height - rulerH)), with: .color(C.accent.opacity(b.loop ? 0.20 : 0.11)))
                ctx.fill(Path(CGRect(x: x0, y: rulerH, width: 1, height: size.height - rulerH)), with: .color(C.accent))
                ctx.fill(Path(CGRect(x: x1 - 1, y: rulerH, width: 1, height: size.height - rulerH)), with: .color(C.accent))
            }
        }
        // lanes
        for (i, pk) in [b.peaksV, b.peaksG].enumerated() {
            let top = rulerH + CGFloat(i) * laneH
            let mid = top + laneH / 2
            ctx.fill(Path(CGRect(x: labelW, y: top + laneH - 1, width: w, height: 1)), with: .color(C.line))
            let cols = pk.count / 2
            guard cols > 0, b.duration > 0 else { continue }
            var path = Path()
            let n = Int(w)
            for px in 0..<n {
                let t0 = b.viewStart + Double(px) / Double(w) * span
                let t1 = b.viewStart + Double(px + 1) / Double(w) * span
                let c0 = max(0, min(cols - 1, Int(t0 / b.duration * Double(cols))))
                let c1 = max(c0, min(cols - 1, Int(t1 / b.duration * Double(cols))))
                var mn: Float = 0, mx: Float = 0
                for c in c0...c1 { mn = min(mn, pk[2 * c]); mx = max(mx, pk[2 * c + 1]) }
                let y0 = mid - CGFloat(mx) * (laneH / 2 - 4), y1 = mid - CGFloat(mn) * (laneH / 2 - 4)
                path.addRect(CGRect(x: labelW + CGFloat(px), y: y0, width: 1, height: max(1, y1 - y0)))
            }
            ctx.fill(path, with: .color(i == 0 ? BC.a.opacity(0.85) : BC.b.opacity(0.85)))
        }
        // playhead
        let ph = x(clock.pos, w)
        if ph >= labelW && ph <= labelW + w {
            ctx.fill(Path(CGRect(x: ph - 1, y: 0, width: 2, height: size.height)), with: .color(b.playing ? BC.play : Color.white))
        }
    }
}

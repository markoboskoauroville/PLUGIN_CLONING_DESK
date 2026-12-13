import SwiftUI
import AppKit

// v11 (13.12.2026): the song as djay Pro shows it, read from the song's sidecar "<file>.analysis.json"
// (schema mantra-song-analysis/1, written by djayan in DJAY_ANALYSIS_PRIVATE).
// Marko: "make this bench actually show the songs the same way the DJ app is showing" and "After that, I want to see song
// data. Everything you can give me about the song ... Everything from DJ Pro plus, analysis of sample rate ... and bit rate."
// The look is copied by eye from djay's screen (3-band colours, phrase blocks, bar numbers); no djay asset is used.

/// One song's sidecar, decoded once
final class SongData {
    let path: String
    let doc: [String: Any]
    let pps: Double
    let count: Int
    let wmin: [UInt8], wmax: [UInt8], low: [UInt8], mid: [UInt8], high: [UInt8]
    let cues: [(Double, String)]
    let rows: [(String, [(String, String)])]
    let strip: String
    private var colCache: (Int, [Col]) = (0, [])
    struct Col { var env: Float; var lo: Float; var mi: Float; var hi: Float }

    init?(path: String) {
        guard let data = FileManager.default.contents(atPath: path),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        self.path = path; doc = d
        let w = d["waveform"] as? [String: Any] ?? [:]
        func bytes(_ k: String) -> [UInt8] {
            guard let s = w[k] as? String, let b = Data(base64Encoded: s) else { return [] }
            return [UInt8](b)
        }
        pps = SongData.num(w["points_per_second"]) ?? 100
        wmin = bytes("min"); wmax = bytes("max"); low = bytes("low"); mid = bytes("mid"); high = bytes("high")
        count = [wmin.count, wmax.count, low.count, mid.count, high.count].min() ?? 0
        var cs: [(Double, String)] = []
        let c = d["cues"] as? [String: Any] ?? [:]
        if let m = SongData.num(c["magic_first_cue_s"]) { cs.append((m, "MAGIC")) }
        for (i, u) in (c["djay_user_cues_s"] as? [Any] ?? []).enumerated() {
            if let t = SongData.num(u) { cs.append((t, "\(i + 1)")) }
            else if let o = u as? [String: Any], let t = SongData.num(o["time"] ?? o["t"]) { cs.append((t, "\(i + 1)")) }
        }
        cues = cs
        let dr = SongData.describe(d)
        rows = dr.0; strip = dr.1
    }

    static func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    static func mmss(_ t: Double?) -> String {
        guard let t, t.isFinite else { return "–" }
        let m = Int(t) / 60, s = t - Double(m * 60)
        return String(format: "%d:%05.2f", m, s)
    }

    /// every value as rows for the SONG DATA panel, and the one-line strip for the transport row
    static func describe(_ d: [String: Any]) -> ([(String, [(String, String)])], String) {
        func s(_ v: Any?) -> String {
            if v == nil || v is NSNull { return "–" }
            if let n = v as? NSNumber { return n.stringValue }
            return "\(v!)"
        }
        let f = d["file"] as? [String: Any] ?? [:]
        let src = d["source"] as? [String: Any] ?? [:]
        let k = d["key"] as? [String: Any] ?? [:]
        let ko = d["key_ours"] as? [String: Any] ?? [:]
        let bp = d["bpm"] as? [String: Any] ?? [:]
        let g = d["beatgrid"] as? [String: Any] ?? [:]
        let tc = g["tempo_curve"] as? [String: Any] ?? [:]
        let l = d["loudness"] as? [String: Any] ?? [:]
        let c = d["cues"] as? [String: Any] ?? [:]
        let dj = d["djay"] as? [String: Any] ?? [:]
        let sr = num(f["sample_rate"]), kb = num(f["bitrate_kbps"]), size = num(f["size_bytes"] ?? src["size_bytes"])
        let fmt = (f["sample_format"] as? String) ?? ""
        let depth: String = {
            if let b = num(f["bit_depth"]), b > 0 { return "\(Int(b))-bit" + ((f["float"] as? Bool) == true ? " float" : "") }
            if (f["lossy"] as? Bool) == true { return "– (lossy, decoded as \(fmt))" }
            return fmt.isEmpty ? "–" : fmt
        }()
        let srT = sr.map { String(format: $0.truncatingRemainder(dividingBy: 1000) == 0 ? "%.0f kHz" : "%.1f kHz", $0 / 1000) } ?? "–"
        let kbT = kb.map { String(format: "%.0f kbps", $0) } ?? "–"
        let sizeT = size.map { $0 > 1e9 ? String(format: "%.2f GB", $0 / 1e9) : String(format: "%.1f MB", $0 / 1e6) } ?? "–"
        let codec = (s(f["codec"]) == "–" ? "" : s(f["codec"]).uppercased())
        let per = (tc["per_beat_bpm"] as? [Any] ?? []).compactMap { num($0) }.sorted()
        let curve = per.isEmpty ? "–" : String(format: "%.1f – %.1f BPM (median %.1f)", per[per.count / 20], per[per.count * 19 / 20], per[per.count / 2])
        let beats = (g["beats"] as? [Any])?.count ?? 0, bars = (g["downbeats"] as? [Any])?.count ?? 0
        let keysAll = (d["keys_djay"] as? [[String: Any]] ?? []).map { "\(s($0["camelot"])) \(s($0["name"]))" }.joined(separator: ", ")
        let secs = (d["djay_sections"] as? [[String: Any]] ?? [])          // djay's only (Marko, 13.12.2026)
        var secList = secs.enumerated().map { i, x in
            "\(i + 1). \(s(x["name"]))  \(mmss(num(x["start"]))) – \(mmss(num(x["end"])))"
        }
        if secList.isEmpty { secList = ["djay sections not read yet (djayan analyze <file> --djay-sections)"] }
        let sm = d["sections_match"] as? [String: Any]
        let user = (c["djay_user_cues_s"] as? [Any] ?? [])
        typealias KV = (String, String)
        var rows: [(String, [KV])] = []
        var g1: [KV] = []
        g1.append(("title", s(d["title"]))); g1.append(("artist", s(d["artist"]))); g1.append(("album", s(d["album"])))
        g1.append(("file", s(src["name"]))); g1.append(("duration", mmss(num(d["duration_s"]))))
        rows.append(("SONG", g1))
        var g2: [KV] = []
        g2.append(("BPM", "\(s(bp["value"])) [\(s(bp["source"]))]"))
        g2.append(("key", "\(s(k["camelot"])) · \(s(k["name"])) [\(s(k["source"]))]"))
        g2.append(("djay key candidates", keysAll.isEmpty ? "–" : keysAll))
        g2.append(("magic start", mmss(num(c["magic_start_s"]))))
        g2.append(("magic first cue", mmss(num(c["magic_first_cue_s"]))))
        g2.append(("magic earliest cue", mmss(num(c["magic_earliest_cue_s"]))))
        let userT: String = user.isEmpty ? "none set" : user.map { s($0) }.joined(separator: ", ")
        g2.append(("cue points", userT))
        g2.append(("analysed by djay", s(dj["analyzed"]))); g2.append(("djay duration", mmss(num(dj["duration_s"]))))
        g2.append(("djay library id", s(dj["id"])))
        rows.append(("djay Pro", g2))
        var g3: [KV] = []
        for x in secList { g3.append(("", x)) }
        if let sm { g3.append(("ours vs djay", "\(s(sm["percent"])) % (our algorithm, never shown)")) }
        rows.append(("SECTIONS (djay Pro)", g3))
        var g4: [KV] = []
        g4.append(("first downbeat", mmss(num(g["first_downbeat"])))); g4.append(("bar phase", s(g["bar_phase"])))
        g4.append(("beats · bars", "\(beats) · \(bars)")); g4.append(("live tempo", curve))
        let fluid: Bool = (g["fluid"] as? Bool) == true
        g4.append(("grid", fluid ? "fluid (follows the live tempo)" : "fixed"))
        g4.append(("key (ours)", "\(s(ko["camelot"])) · \(s(ko["name"])) (confidence \(s(ko["confidence"])))"))
        rows.append(("GRID (ours, on djay's BPM)", g4))
        var g5: [KV] = []
        g5.append(("integrated", num(l["integrated_lufs"]).map { String(format: "%.1f LUFS", $0) } ?? "–"))
        g5.append(("true peak", num(l["true_peak_dbtp"]).map { String(format: "%.1f dBTP", $0) } ?? "–"))
        g5.append(("loudness range", num(l["range_lu"]).map { String(format: "%.1f LU", $0) } ?? "–"))
        rows.append(("LOUDNESS (ours, EBU R128)", g5))
        var g6: [KV] = []
        g6.append(("format", s(f["format"]))); g6.append(("codec", s(f["codec_long"] ?? f["codec"]))); g6.append(("sample rate", srT))
        g6.append(("bit depth", depth)); g6.append(("bit rate", kbT))
        g6.append(("channels", "\(s(f["channels"])) (\(s(f["channel_layout"])))")); g6.append(("size", sizeT))
        g6.append(("path", s(src["path"]))); g6.append(("sha256 (first MB)", String(s(src["sha256_first_mb"]).prefix(16)) + "…"))
        rows.append(("FILE", g6))
        rows.append(("SIDECAR", [("schema", s(d["schema"])), ("analysed at", s(d["analysed_at"])), ("tool", s(d["tool"]))]))
        rows = rows.filter { !$0.1.isEmpty }
        let lufs = num(l["integrated_lufs"]).map { String(format: "%.1f LUFS", $0) } ?? "– LUFS"
        let tp = num(l["true_peak_dbtp"]).map { String(format: "TP %.1f", $0) } ?? ""
        let strip = "\(srT) · \(depth.hasPrefix("–") ? "lossy" : depth) · \(codec) \(kbT) · \(s(f["channels"])) ch · \(sizeT) · \(lufs) \(tp)"
        return (rows, strip)
    }

    /// per-pixel columns over the whole song, cached by width
    func columns(_ n: Int) -> [Col] {
        if colCache.0 == n { return colCache.1 }
        var out = [Col](repeating: Col(env: 0, lo: 0, mi: 0, hi: 0), count: max(0, n))
        guard n > 0, count > 0 else { return out }
        for i in 0..<n {
            let a = i * count / n, e = max(a + 1, (i + 1) * count / n)
            var c = Col(env: 0, lo: 0, mi: 0, hi: 0)
            for j in a..<min(e, count) {
                c.env = max(c.env, (Float(wmax[j]) - Float(wmin[j])) / 510)
                c.lo = max(c.lo, Float(low[j]) / 255); c.mi = max(c.mi, Float(mid[j]) / 255); c.hi = max(c.hi, Float(high[j]) / 255)
            }
            out[i] = c
        }
        colCache = (n, out)
        return out
    }

    func col(at t: Double, span: Double) -> Col {
        let a = max(0, Int(t * pps)), e = min(count, max(a + 1, Int((t + span) * pps)))
        var c = Col(env: 0, lo: 0, mi: 0, hi: 0)
        guard a < count else { return c }
        for j in a..<e {
            c.env = max(c.env, (Float(wmax[j]) - Float(wmin[j])) / 510)
            c.lo = max(c.lo, Float(low[j]) / 255); c.mi = max(c.mi, Float(mid[j]) / 255); c.hi = max(c.hi, Float(high[j]) / 255)
        }
        return c
    }
}

/// djay-like band colours (low deep blue, mid amber, high near-white), by eye
enum WaveC {
    static let low = Color(red: 0.13, green: 0.42, blue: 1.0)
    static let mid = Color(red: 1.0, green: 0.60, blue: 0.16)
    static let high = Color(red: 0.92, green: 0.95, blue: 1.0)
}

/// three centred bars, the lows widest, the highs on top (the 3-band look)
func drawBands(_ ctx: GraphicsContext, x: CGFloat, w: CGFloat, mid: CGFloat, h: CGFloat, c: SongData.Col) {
    let full = CGFloat(min(1, c.env * 1.15)) * h
    let tot = max(0.001, c.lo + c.mi + c.hi)
    let hl = full, hm = full * CGFloat(min(1, (c.mi + c.hi) / tot)) , hh = full * CGFloat(min(1, c.hi / tot))
    ctx.fill(Path(CGRect(x: x, y: mid - hl / 2, width: w, height: max(1, hl))), with: .color(WaveC.low))
    ctx.fill(Path(CGRect(x: x, y: mid - hm / 2, width: w, height: hm)), with: .color(WaveC.mid))
    ctx.fill(Path(CGRect(x: x, y: mid - hh / 2, width: w, height: hh)), with: .color(WaveC.high))
}

// ---------------------------------------------------------------- the song view: overview (whole song) over detail (around the playhead)
struct SongView: View {
    @ObservedObject var b: BenchController
    @ObservedObject var clock: BenchClock
    let labelW: CGFloat = 96
    let detailSpan: Double = 12          // seconds shown in the detail view

    var body: some View {
        GeometryReader { g in
            let w = max(10, g.size.width - labelW)
            let ovH: CGFloat = 52
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    drawOverview(ctx, w: w, h: ovH)
                    drawDetail(ctx, w: w, top: ovH + 4, h: size.height - ovH - 4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("SONG").font(ui(15, .heavy)).maximizes(b.panels, "SONG")
                        ExpandButton(p: b.panels, name: "SONG")
                    }
                    Text(b.song == nil ? "no sidecar" : "djay view").font(ui(10)).foregroundColor(b.song == nil ? C.amber : C.dim)
                }.padding(.leading, 12).padding(.top, 6).frame(width: labelW, alignment: .leading)
                Color.clear.contentShape(Rectangle())
                    .frame(width: w, height: g.size.height)
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        let x = v.location.x
                        let t: Double
                        if v.startLocation.y < ovH { t = Double(x / w) * b.duration }
                        else { t = clock.pos - detailSpan / 2 + Double(x / w) * detailSpan }
                        b.act(["cmd": "seek", "s": max(0, min(b.duration, t))], .marko)
                    })
                    .offset(x: labelW)
            }
        }
        .background(Color.black.opacity(0.45))
    }

    func drawOverview(_ ctx: GraphicsContext, w: CGFloat, h: CGFloat) {
        let dur = max(0.001, b.duration)
        func x(_ t: Double) -> CGFloat { labelW + CGFloat(t / dur) * w }
        let secH: CGFloat = 13
        for sc in b.sections {                                  // phrase blocks, named
            let x0 = x(sc.start), x1 = x(sc.end)
            let r = CGRect(x: x0, y: 1, width: max(1, x1 - x0 - 1), height: secH)
            ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(sectionColor(sc.label).opacity(0.75)))
            if x1 - x0 > 26 {
                var c2 = ctx; c2.clip(to: Path(r))
                c2.draw(Text(sc.label).font(ui(9, .bold)).foregroundColor(.black), at: CGPoint(x: x0 + 3, y: 1 + secH / 2), anchor: .leading)
            }
        }
        let top = secH + 3, wh = h - top
        if let s = b.song {
            let cols = s.columns(Int(w))
            for (i, c) in cols.enumerated() { drawBands(ctx, x: labelW + CGFloat(i), w: 1, mid: top + wh / 2, h: wh - 2, c: c) }
            for (t, _) in s.cues { ctx.fill(Path(CGRect(x: x(t), y: top, width: 1.5, height: wh)), with: .color(C.red)) }
        }
        if let ra = b.regionStart, let rb = b.regionEnd {
            ctx.fill(Path(CGRect(x: x(ra), y: top, width: max(1, x(rb) - x(ra)), height: wh)), with: .color(C.accent.opacity(0.16)))
        }
        if b.viewEnd - b.viewStart < dur - 0.5 {                 // the lanes' zoom window
            ctx.stroke(Path(CGRect(x: x(b.viewStart), y: top, width: max(2, x(b.viewEnd) - x(b.viewStart)), height: wh)), with: .color(.white.opacity(0.6)), lineWidth: 1)
        }
        ctx.fill(Path(CGRect(x: x(clock.pos) - 1, y: 0, width: 2, height: h)), with: .color(.white))
    }

    func drawDetail(_ ctx: GraphicsContext, w: CGFloat, top: CGFloat, h: CGFloat) {
        guard h > 8 else { return }
        let t0 = clock.pos - detailSpan / 2
        func x(_ t: Double) -> CGFloat { labelW + CGFloat((t - t0) / detailSpan) * w }
        ctx.fill(Path(CGRect(x: labelW, y: top, width: w, height: h)), with: .color(Color.black.opacity(0.35)))
        if let sc = b.sectionAt(clock.pos) {                    // the current phrase, as a coloured band on top
            let x0 = max(labelW, x(sc.start)), x1 = min(labelW + w, x(sc.end))
            ctx.fill(Path(CGRect(x: x0, y: top, width: max(1, x1 - x0), height: 3)), with: .color(sectionColor(sc.label)))
        }
        if let s = b.song {
            let step = detailSpan / Double(w)
            let mid = top + h / 2
            var px: CGFloat = 0
            while px < w {
                let t = t0 + Double(px) * step
                if t >= 0 && t <= b.duration { drawBands(ctx, x: labelW + px, w: 2, mid: mid, h: h - 18, c: s.col(at: t, span: step * 2)) }
                px += 2
            }
            for (t, n) in s.cues where t >= t0 && t <= t0 + detailSpan {
                let cx = x(t)
                ctx.fill(Path(CGRect(x: cx, y: top, width: 2, height: h)), with: .color(C.red))
                var tri = Path(); tri.move(to: CGPoint(x: cx - 5, y: top + h)); tri.addLine(to: CGPoint(x: cx + 6, y: top + h)); tri.addLine(to: CGPoint(x: cx + 0.5, y: top + h - 8)); tri.closeSubpath()
                ctx.fill(tri, with: .color(C.red))
                ctx.draw(Text(n).font(ui(9, .bold)).foregroundColor(C.red), at: CGPoint(x: cx + 4, y: top + h - 10), anchor: .bottomLeading)
            }
        }
        // the beat grid: beats faint, downbeats strong with their bar numbers
        var pb = Path()
        for t in b.beats where t >= t0 && t <= t0 + detailSpan { pb.addRect(CGRect(x: x(t), y: top + 4, width: 1, height: h - 4)) }
        ctx.fill(pb, with: .color(.white.opacity(0.28)))
        for (i, t) in b.downbeats.enumerated() where t >= t0 && t <= t0 + detailSpan {
            ctx.fill(Path(CGRect(x: x(t) - 0.5, y: top + 4, width: 2, height: h - 4)), with: .color(C.amber.opacity(0.9)))
            ctx.draw(Text("\(i + 1)").font(mono(10, .bold)).foregroundColor(C.amber), at: CGPoint(x: x(t) + 3, y: top + 5), anchor: .topLeading)
        }
        // the playhead in the middle, and the chip
        let cx = labelW + w / 2
        ctx.fill(Path(CGRect(x: cx - 1, y: top, width: 2, height: h)), with: .color(.white))
        var chip = b.anBpm > 0 ? String(format: "%.1f BPM", b.anBpm) : ""
        if !b.anKey.isEmpty { chip += "  ·  \(b.anKey)" }
        let sec = b.sectionAt(clock.pos)
        chip += "  ·  " + barLine(b.barBeat(clock.pos), sec)
        ctx.draw(Text(chip).font(mono(11, .bold)).foregroundColor(sec.map { sectionColor($0.label) } ?? C.amber),
                 at: CGPoint(x: labelW + w - 8, y: top + 6), anchor: .topTrailing)
    }
}

// ---------------------------------------------------------------- SONG DATA: the strip in the transport row and its panel
struct SongDataStrip: View {
    @ObservedObject var b: BenchController
    @State private var open = false
    var body: some View {
        HStack(spacing: 8) {
            BenchButton(label: open ? "SONG DATA ▴" : "SONG DATA ▾", on: open, color: C.amber, flashing: b.flash.contains("songdata"),
                        enabled: b.song != nil) { open.toggle() }
                .popover(isPresented: $open, arrowEdge: .top) { SongDataPanel(b: b).frame(width: 640, height: 620) }
            Text(b.song?.strip ?? "no song data yet (pcdesk bench analysis refresh)").font(mono(12, .semibold))
                .foregroundColor(b.song == nil ? C.dim : C.text).lineLimit(1).fixedSize()
        }
    }
}

struct SongDataPanel: View {
    @ObservedObject var b: BenchController
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("SONG DATA").font(ui(16, .heavy)).foregroundColor(C.amber)
                Text(b.song?.path ?? "").font(mono(10)).foregroundColor(C.dim).textSelection(.enabled)
                ForEach(Array((b.song?.rows ?? []).enumerated()), id: \.offset) { _, grp in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(grp.0).font(ui(12, .bold)).foregroundColor(C.accent)
                        ForEach(Array(grp.1.enumerated()), id: \.offset) { _, kv in
                            HStack(alignment: .top, spacing: 10) {
                                if !kv.0.isEmpty { Text(kv.0).font(ui(12)).foregroundColor(C.dim).frame(width: 150, alignment: .leading) }
                                Text(kv.1).font(mono(12)).foregroundColor(C.text).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }.padding(16)
        }
        .background(C.panel)
    }
}

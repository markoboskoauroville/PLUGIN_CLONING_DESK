// The window: a workflow ① PLUGIN ② BATTERY ③ RUN (MANTRA_MANIFEST workflow-interface.md), then what is going on at a
// glance: the status line with the test n/N and the time left, a table of labelled cells, the battery with the running
// render highlighted, the live plots of the last finished render, its numbers, the plugin's parameters and the log.
// Everything here is drawn from what the desk service says; nothing is measured in Swift.
import SwiftUI

enum C {
    // v22 (Marko, 14.12.2026: "Anything audio is skipping my rule about orange and black background things." and, of LiquidSonics
    // Lustrous Plates Surround, "forget the blue this is a role model"): the audio palette Plates (Lessons.swift, from the kit;
    // MANTRA_MANIFEST modules/audio-design-language.md, ROLE MODEL). v18-v20 were warm (orange on black), v21 Illusion blue.
    static var bg: Color { Look.bg }
    static var panel: Color { Look.panel }
    static var line: Color { Look.line }
    static var text: Color { Look.text }
    static var dim: Color { Look.muted }
    static var accent: Color { Look.accent }
    static var green: Color { Look.ok }
    static var amber: Color { Look.amber }
    static var red: Color { Look.bad }
    static var raised: Color { Look.raised }
    static var onAccent: Color { Look.onAccent }
    static func named(_ s: String) -> Color {
        switch s {
        case "gray": return dim
        case "orange": return Warm.orange
        case "cyan": return Look.accentLight
        case "red": return red
        case "green": return green
        case "purple": return Look.second
        default: return amber
        }
    }
}

func mono(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w, design: .monospaced) }
func ui(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w) }

func clock(_ s: Double) -> String {
    let t = Int(s.rounded())
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}

struct Hairline: View {
    var body: some View { Rectangle().fill(C.line).frame(height: 1) }
}

/// a 1 px line that fills like a progress line
struct HairProgress: View {
    let frac: Double
    var color: Color = C.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(C.line).frame(height: 1)
                Rectangle().fill(color).frame(width: g.size.width * CGFloat(max(0, min(1, frac))), height: 1)
            }
        }.frame(height: 1)
    }
}

/// the round number is the button (workflow-interface.md §1): it lights and grows on hover
struct StepButton: View {
    let number: String
    let word: String
    let enabled: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(number).font(ui(hover && enabled ? 22 : 19, .bold))
                    .foregroundColor(enabled ? (hover ? C.accent : C.text) : C.dim)
                Text(word).font(ui(14, .semibold)).underline(hover && enabled)
                    .foregroundColor(enabled ? C.text : C.dim)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled)
        .onHover { h in hover = h; if h && enabled { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
        .accessibilityLabel(word)
    }
}

struct Cell: View {
    let label: String
    let value: String
    var frac: Double? = nil
    var color: Color = C.text
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(ui(10, .semibold)).foregroundColor(C.dim)
            Text(value).font(mono(15, .semibold)).foregroundColor(color).lineLimit(1)
            if let f = frac { HairProgress(frac: f) } else { Hairline() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DeskView: View {
    @ObservedObject var model: DeskModel
    @State private var picking = false

    var body: some View {
        VStack(spacing: 0) {
            topRow
            Hairline()
            steps
            Hairline()
            TimelineView(.periodic(from: Date(), by: 1.0)) { ctx in statusBlock(ctx.date) }
            Hairline()
            GeometryReader { g in                       // v18: the side panes give way in a narrow window, the charts keep a third
                HStack(spacing: 0) {
                    BatteryList(model: model).frame(width: min(340, max(220, g.size.width * 0.27)))
                    Rectangle().fill(C.line).frame(width: 1)
                    ChartsPane(model: model)
                    Rectangle().fill(C.line).frame(width: 1)
                    ParamsPane(model: model).frame(width: min(300, max(200, g.size.width * 0.24)))
                }
            }
            Text("© 2026 Mantra Production").font(.caption).foregroundStyle(C.dim)
                .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.vertical, 6)
        }
        .background(SkinPage())
        .foregroundColor(C.text)
        .sheet(isPresented: $picking) { PluginPicker(model: model, shown: $picking) }
    }

    var topRow: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 70)              // the window's own buttons sit here
            Text("PLUGIN CLONING DESK").font(ui(13, .bold)).tracking(0.5)
            Circle().fill(model.online ? C.green : C.red).frame(width: 7, height: 7)
            Text(model.status).font(ui(11)).foregroundColor(C.dim).lineLimit(1).layoutPriority(-1)
            Text(model.hostLine).font(ui(11)).foregroundColor(C.dim).lineLimit(1).layoutPriority(-2)
            Button(action: { BenchController.shared.act(["cmd": "tab", "name": "bench"], .marko) }) {
                Text("BACK TO THE BENCH  ·  A | B").font(ui(13, .heavy)).foregroundColor(C.onAccent)
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(C.accent))
                    .fixedSize()
            }.buttonStyle(.plain)
            Spacer(minLength: 4)
            Text("black box only: signals in, signals out").font(ui(10)).foregroundColor(C.dim).lineLimit(1).layoutPriority(-3)
            Text("v\(VERSION)").font(ui(11, .semibold)).foregroundColor(C.dim)
        }
        .padding(.horizontal, 12).frame(height: 30)
    }

    var steps: some View {
        FlowRows(hSpacing: 26, vSpacing: 6) {             // v18: the three steps wrap in a narrow window
            StepButton(number: "①", word: model.pluginName.isEmpty ? "PUT A PLUGIN ON THE DESK" : "PLUGIN", enabled: !model.running) { picking = true }
            if !model.pluginName.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.pluginName).font(ui(15, .bold))
                    Text("\(DeskModel.str(model.plugin["manufacturer"])) · \(model.paramCount) parameters · latency \(DeskModel.str(model.plugin["latency_samples"])) samples")
                        .font(ui(10)).foregroundColor(C.dim)
                }
            }
            if !model.loading.isEmpty { Text(model.loading).font(ui(11)).foregroundColor(C.amber) }
            Text("|").foregroundColor(C.dim)
            Text("②").font(ui(19, .bold)).foregroundColor(model.running ? C.dim : C.text)
            Menu {
                ForEach(model.batteries) { b in
                    Button(b.ok ? "\(b.title)  ·  \(b.tests) tests, \(b.renders) renders, ~\(clock(b.estS))" : "\(b.name)  ·  BROKEN: \(b.error)") {
                        model.batteryName = b.name
                    }.disabled(!b.ok)
                }
                Divider()
                Button("Read the battery folders again") { model.reloadBatteries() }
            } label: {
                Text(model.batteryName.isEmpty ? "BATTERY" : "BATTERY  \(model.batteryName)").font(ui(14, .semibold))
            }
            .menuStyle(.borderlessButton).fixedSize().disabled(model.running)
            Text("|").foregroundColor(C.dim)
            if model.running {
                StepButton(number: "③", word: model.runState == "stopping" ? "STOPPING …" : "STOP", enabled: model.runState != "stopping") { model.stop() }
            } else {
                StepButton(number: "③", word: "RUN", enabled: !model.pluginName.isEmpty && !model.batteryName.isEmpty && model.online) { model.runBattery() }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 50)
    }

    func statusBlock(_ now: Date) -> some View {
        let left = model.timeLeft(now)
        let el = model.elapsed(now)
        let doneFrac = model.total > 0 ? (Double(max(0, model.n - 1)) + model.pct / 100) / Double(model.total) : 0
        let overall = model.running ? doneFrac : (model.runState == "finished" ? 1.0 : doneFrac)
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        let line: String
        switch model.runState {
        case "idle": line = model.pluginName.isEmpty ? "Put a plugin on the desk, choose a battery, press RUN." : "Ready: \(model.pluginName) on the desk. Choose a battery and press RUN."
        case "running", "starting": line = "Running \(model.n)/\(model.total)  ·  \(model.current)  ·  \(Int(model.pct)) %"
        case "stopping": line = "Stopping after the current render  ·  \(model.current)"
        default: line = "Run \(model.runState) in \(clock(el))  ·  \(model.runTitle)"
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(line).font(ui(17, .semibold)).foregroundColor(model.runState == "failed" ? C.red : C.text).lineLimit(1)
            HairProgress(frac: overall, color: model.runState == "failed" ? C.red : C.accent)
            HStack(spacing: 18) {
                Cell(label: "TEST", value: model.total > 0 ? "\(model.n) / \(model.total)" : "—", frac: overall)
                Cell(label: "RENDER", value: model.running ? "\(Int(model.pct)) %" : "—", frac: model.running ? model.pct / 100 : nil)
                Cell(label: "TIME LEFT", value: model.running ? clock(left) : "—", color: C.accent)
                Cell(label: "ENDS AT", value: model.running ? f.string(from: now.addingTimeInterval(left)) : "—")
                Cell(label: "RUNNING", value: model.runState == "idle" ? "—" : clock(el))
                Cell(label: "SPEED vs ESTIMATE", value: model.runState == "idle" ? "—" : String(format: "%.2f×", model.speedRatio),
                     color: model.speedRatio > 1.5 ? C.amber : C.text)
                VStack(alignment: .leading, spacing: 3) {
                    Text("RUN FOLDER").font(ui(10, .semibold)).foregroundColor(C.dim)
                    Button(action: { model.runDir.isEmpty ? model.openRuns() : model.openRun() }) {
                        Text(model.runId.isEmpty ? "runs/" : model.runId).font(mono(12)).foregroundColor(C.accent).lineLimit(1).truncationMode(.middle)
                    }.buttonStyle(.plain).onHover { h in if h { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
                    Hairline()
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

struct BatteryList: View {
    @ObservedObject var model: DeskModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.runTitle.isEmpty ? "THE BATTERY" : model.runTitle.uppercased()).font(ui(10, .semibold)).foregroundColor(C.dim)
                .lineLimit(2).padding(.horizontal, 10).padding(.vertical, 6)
            Hairline()
            ScrollViewReader { sp in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.jobs) { j in JobLine(j: j).id(j.n) }
                    }
                }
                .onChange(of: model.n) { _, v in withAnimation { sp.scrollTo(v, anchor: .center) } }
            }
            if model.jobs.isEmpty {
                Text("The renders of a run appear here, the running one highlighted.").font(ui(11)).foregroundColor(C.dim).padding(10)
                Spacer()
            }
        }
        .background(C.panel)
    }
}

struct JobLine: View {
    let j: JobRow
    var body: some View {
        let running = j.state == "running"
        let mark = j.state == "done" ? "✓" : (j.state == "failed" ? "✗" : (running ? "▶" : "·"))
        let col: Color = j.state == "done" ? C.green : (j.state == "failed" ? C.red : (running ? C.accent : C.dim))
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(mark).font(mono(12, .bold)).foregroundColor(col).frame(width: 14)
                Text("\(j.n)").font(mono(11)).foregroundColor(C.dim).frame(width: 20, alignment: .trailing)
                Text(j.testId + (j.variant.isEmpty ? "" : " · \(j.variant)") + (j.role == "ref" ? " · ref" : ""))
                    .font(ui(12, running ? .bold : .regular)).lineLimit(1)
                Spacer()
                Text(j.state == "done" || j.state == "failed" ? String(format: "%.1f s", j.elapsed) : "~\(String(format: "%.1f", j.estS)) s")
                    .font(mono(10)).foregroundColor(C.dim)
            }
            Text(j.kind + (j.headline.isEmpty ? "" : "  ·  " + j.headline)).font(ui(10)).foregroundColor(j.state == "failed" ? C.red : C.dim)
                .lineLimit(2).padding(.leading, 40)
            if running { HairProgress(frac: j.pct / 100).padding(.leading, 40) }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(running ? C.accent.opacity(0.14) : Color.clear)
    }
}

struct ChartsPane: View {
    @ObservedObject var model: DeskModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.chartsOf.isEmpty ? "LIVE PLOTS" : "LIVE PLOTS  ·  \(model.chartsOf)").font(ui(10, .semibold)).foregroundColor(C.dim)
                Spacer()
            }
            if model.charts.isEmpty {
                Spacer()
                Text("Each render's plots appear here as soon as it is analysed:\ninput vs output spectrum, transfer, gain reduction over time and frequency, null level.")
                    .font(ui(12)).foregroundColor(C.dim).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                Spacer()
            } else {
                HStack(spacing: 10) {
                    ForEach(model.charts) { c in ChartBox(c: c) }
                }
                .frame(maxHeight: .infinity)
            }
            if !model.numbers.isEmpty {
                Hairline()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], alignment: .leading, spacing: 6) {
                    ForEach(0..<model.numbers.count, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.numbers[i].0.uppercased()).font(ui(9, .semibold)).foregroundColor(C.dim)
                            Text(model.numbers[i].1).font(mono(12)).lineLimit(2)
                        }
                    }
                }
            }
        }
        .padding(10)
    }
}

/// one live plot: lines, steps (bands) or points, log or linear x, drawn with Canvas
struct ChartBox: View {
    let c: ChartData
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(c.title).font(ui(11, .semibold)).lineLimit(1)
            HStack(spacing: 8) {
                ForEach(c.series) { s in
                    HStack(spacing: 3) {
                        Rectangle().fill(C.named(s.color)).frame(width: 10, height: 2)
                        Text(s.name).font(ui(9)).foregroundColor(C.dim)
                    }
                }
                Spacer()
                Text(c.ylabel).font(ui(9)).foregroundColor(C.dim)
            }
            Canvas { ctx, size in draw(ctx, size) }
                .background(Color.black.opacity(0.35))
            Text(c.xlabel).font(ui(9)).foregroundColor(C.dim).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(minWidth: 180, maxWidth: .infinity)
    }

    func tx(_ x: Double) -> Double { c.xlog ? log10(max(x, 1e-9)) : x }

    func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let xs = c.series.flatMap { $0.xs }.map { tx($0) }.filter { $0.isFinite }
        let ys = c.series.flatMap { $0.ys }.filter { $0.isFinite && $0 > -200 }
        guard let x0 = xs.min(), let x1 = xs.max(), var y0 = ys.min(), var y1 = ys.max(), x1 > x0 else { return }
        if y1 - y0 < 2 { y0 -= 1; y1 += 1 }
        let pad = (y1 - y0) * 0.08; y0 -= pad; y1 += pad
        let L: CGFloat = 34, B: CGFloat = 14, W = size.width - L - 4, H = size.height - B - 4
        func px(_ x: Double) -> CGFloat { L + CGFloat((tx(x) - x0) / (x1 - x0)) * W }
        func py(_ y: Double) -> CGFloat { 4 + CGFloat((y1 - y) / (y1 - y0)) * H }
        // grid and labels
        let grid = GraphicsContext.Shading.color(.white.opacity(0.10))
        let ticks = niceTicks(y0, y1, 5)
        let ystep = ticks.count > 1 ? abs(ticks[1] - ticks[0]) : 1.0
        for t in ticks {
            var p = Path(); p.move(to: CGPoint(x: L, y: py(t))); p.addLine(to: CGPoint(x: L + W, y: py(t)))
            ctx.stroke(p, with: grid, lineWidth: 1)
            ctx.draw(Text(fmt(t, ystep)).font(.system(size: 8)).foregroundColor(.white.opacity(0.5)), at: CGPoint(x: L - 3, y: py(t)), anchor: .trailing)
        }
        let xt: [Double] = c.xlog ? [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000].filter { tx($0) >= x0 && tx($0) <= x1 }
                                  : niceTicks(x0, x1, 6)
        for t in xt {
            var p = Path(); p.move(to: CGPoint(x: px(t), y: 4)); p.addLine(to: CGPoint(x: px(t), y: 4 + H))
            ctx.stroke(p, with: grid, lineWidth: 1)
            let xstep = xt.count > 1 ? abs(xt[1] - xt[0]) : 1.0
            let s = c.xlog ? (t >= 1000 ? "\(Int(t / 1000))k" : "\(Int(t))") : fmt(t, xstep)
            ctx.draw(Text(s).font(.system(size: 8)).foregroundColor(.white.opacity(0.5)), at: CGPoint(x: px(t), y: 4 + H + 7), anchor: .center)
        }
        // series
        for s in c.series {
            let col = GraphicsContext.Shading.color(C.named(s.color))
            let pts = zip(s.xs, s.ys).filter { $0.0.isFinite && $0.1.isFinite && $0.1 > -200 }
            if c.kind == "points" {
                for (x, y) in pts { ctx.fill(Path(ellipseIn: CGRect(x: px(x) - 2, y: py(y) - 2, width: 4, height: 4)), with: col) }
                continue
            }
            var p = Path()
            for (i, (x, y)) in pts.enumerated() {
                let pt = CGPoint(x: px(x), y: py(y))
                if i == 0 { p.move(to: pt) } else if c.kind == "bars" {
                    let prev = pts[i - 1]
                    let mid = (px(prev.0) + px(x)) / 2
                    p.addLine(to: CGPoint(x: mid, y: py(prev.1))); p.addLine(to: CGPoint(x: mid, y: pt.y)); p.addLine(to: pt)
                } else { p.addLine(to: pt) }
            }
            ctx.stroke(p, with: col, lineWidth: 1.4)
        }
    }

    /// as many decimals as the tick step needs: 0.25 apart -> two, 0.5 -> one, 5 -> none
    func fmt(_ v: Double, _ step: Double) -> String {
        var d = 0
        var st = step
        while st < 0.999 && d < 3 { st *= 10; d += 1 }
        if d < 3 && abs(st - st.rounded()) > 0.01 { d += 1 }          // 2.5, 0.25 ... need one more
        return String(format: "%.\(d)f", v)
    }

    func niceTicks(_ a: Double, _ b: Double, _ n: Int) -> [Double] {
        let span = b - a
        guard span > 0 else { return [a] }
        let raw = span / Double(n)
        let mag = pow(10, floor(log10(raw)))
        let step = [1.0, 2.0, 2.5, 5.0, 10.0].map { $0 * mag }.first { $0 >= raw } ?? raw
        var out: [Double] = []
        var t = ceil(a / step) * step
        while t <= b + 1e-9 { out.append(t); t += step }
        return out
    }
}

struct ParamsPane: View {
    @ObservedObject var model: DeskModel
    @State private var q = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.pluginName.isEmpty ? "PARAMETERS" : "PARAMETERS OF \(model.pluginName.uppercased())").font(ui(10, .semibold)).foregroundColor(C.dim)
                Spacer()
            }.padding(.horizontal, 10).padding(.vertical, 6)
            TextField("find a parameter", text: $q).textFieldStyle(.roundedBorder).font(ui(11)).padding(.horizontal, 8).padding(.bottom, 6)
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.params.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(p.name).font(mono(11)).lineLimit(1)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(p.text).font(mono(11)).foregroundColor(C.accent).lineLimit(1)
                                Text(p.range).font(ui(9)).foregroundColor(C.dim).lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 3)
                    }
                }
            }
        }
        .background(C.panel)
    }
}

struct LogPane: View {
    @ObservedObject var model: DeskModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("LOG  ·  everything the desk does").font(ui(10, .semibold)).foregroundColor(C.dim).padding(.horizontal, 10).padding(.vertical, 5)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(model.log) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(l.time).font(mono(10)).foregroundColor(C.dim)
                            Text(l.text).font(mono(11)).textSelection(.enabled)
                                .foregroundColor(l.level == "error" ? C.red : (l.level == "warn" ? C.amber : C.text))
                        }
                        .padding(.horizontal, 10)
                    }
                }
            }
        }
    }
}

struct PluginPicker: View {
    @ObservedObject var model: DeskModel
    @Binding var shown: Bool
    @State private var q = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("① Put a plugin on the desk").font(ui(15, .bold))
            Text("Installed plugins, from Audio Plugin Host. The plugin is described (parameters, ranges, latency); nothing is changed in it.")
                .font(ui(11)).foregroundColor(C.dim)
            TextField("find", text: $q).textFieldStyle(.roundedBorder)
            List(model.plugins.filter { q.isEmpty || ($0.name + " " + $0.vendor).localizedCaseInsensitiveContains(q) }) { p in
                Button(action: { model.put(p); shown = false }) {
                    HStack {
                        Text(p.name).font(ui(12, .semibold))
                        Text(p.vendor).font(ui(11)).foregroundColor(.secondary)
                        Spacer()
                        Text(p.format).font(mono(10)).foregroundColor(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack { Spacer(); Button("Close") { shown = false }.keyboardShortcut(.cancelAction) }
        }
        .padding(16).frame(width: 560, height: 520)
    }
}

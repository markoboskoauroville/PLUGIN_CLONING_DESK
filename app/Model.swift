// DeskModel: everything the window shows comes from the Python desk service (pcdesk, 127.0.0.1:8970). The event stream
// (GET /events?who=window) drives the window; the desk, the batteries and the plugin list are re-read when an event
// says they changed. The buttons only ask the service; Python does the work.
import AppKit
import Foundation
import SwiftUI

struct LogLine: Identifiable {
    let id: Int
    let time: String
    let level: String
    let text: String
}

struct PluginRow: Identifiable {
    var id: String { path + name }
    let name: String
    let format: String
    let path: String
    let vendor: String
}

struct ParamRow: Identifiable {
    var id: String { name }
    let name: String
    let text: String
    let range: String
}

struct BatteryRow: Identifiable {
    var id: String { path }
    let name: String
    let title: String
    let path: String
    let tests: Int
    let renders: Int
    let estS: Double
    let ok: Bool
    let error: String
}

struct JobRow: Identifiable {
    var id: Int { n }
    let n: Int
    let key: String
    let testId: String
    let title: String
    let kind: String
    let role: String
    let variant: String
    let estS: Double
    var state = "waiting"          // waiting | running | done | failed
    var elapsed = 0.0
    var pct = 0.0
    var headline = ""
}

struct Series: Identifiable {
    let id = UUID()
    let name: String
    let xs: [Double]
    let ys: [Double]
    let color: String
}

struct ChartData: Identifiable {
    let id = UUID()
    let title: String
    let xlabel: String
    let ylabel: String
    let xlog: Bool
    let kind: String
    let series: [Series]
}

final class DeskModel: ObservableObject {
    @Published var online = false
    @Published var status = "connecting"
    @Published var hostLine = ""
    @Published var plugin: [String: Any] = [:]
    @Published var paramCount = 0
    @Published var params: [ParamRow] = []
    @Published var plugins: [PluginRow] = []
    @Published var batteries: [BatteryRow] = []
    @Published var batteryName = ""
    @Published var log: [LogLine] = []
    // the run
    @Published var runId = ""
    @Published var runDir = ""
    @Published var runState = "idle"     // idle | starting | running | stopping | finished | stopped | failed
    @Published var runTitle = ""
    @Published var jobs: [JobRow] = []
    @Published var n = 0
    @Published var total = 0
    @Published var current = ""
    @Published var pct = 0.0
    @Published var etaS = 0.0
    @Published var etaAt = Date()
    @Published var started = Date()
    @Published var endedElapsed: Double? = nil
    @Published var speedRatio = 1.0
    @Published var charts: [ChartData] = []
    @Published var chartsOf = ""
    @Published var numbers: [(String, String)] = []
    @Published var loading = ""

    static let root = NSHomeDirectory() + "/Developer/PLUGIN_CLONING_DESK"
    private var cachedBase: String? = nil
    var base: String {
        if let b = cachedBase { return b }
        let b = Ports.url("pcdesk", fallback: 8970); cachedBase = b; return b
    }
    private var lastSeq = 0
    private var startedServer = false

    var pluginName: String { plugin["name"] as? String ?? "" }
    var running: Bool { ["starting", "running", "stopping"].contains(runState) }

    // ---- start
    func start() { Task.detached { [weak self] in await self?.connectLoop() } }

    private func connectLoop() async {
        while true {
            cachedBase = nil
            if await health() {
                await MainActor.run { self.online = true }
                await refreshDesk(); await refreshBatteries(); await refreshPlugins()
                await stream()
                await MainActor.run { self.online = false; self.status = "connection lost, reconnecting" }
            } else {
                await MainActor.run { self.online = false }
                if !startedServer { startServer() }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
    }

    /// the Python service, detached, when it does not answer (the same as `pcdesk up`)
    private func startServer() {
        startedServer = true
        let py = DeskModel.root + "/.venv/bin/python"
        guard FileManager.default.isExecutableFile(atPath: py) else {
            DispatchQueue.main.async { self.status = "desk service not installed: run ~/Developer/PLUGIN_CLONING_DESK/install.sh" }
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "mkdir -p '\(DeskModel.root)/state'; cd '\(DeskModel.root)' && nohup '\(py)' -u -m desk.desk_server >> '\(DeskModel.root)/state/server.log' 2>&1 &"]
        try? p.run()
        DispatchQueue.main.async { self.status = "starting the desk service" }
    }

    // ---- HTTP
    private func getJSON(_ path: String, timeout: Double = 5) async -> Any? {
        guard let u = URL(string: base + path) else { return nil }
        var r = URLRequest(url: u); r.timeoutInterval = timeout
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }

    func post(_ path: String, _ body: [String: Any], then: (([String: Any]) -> Void)? = nil) {
        guard let u = URL(string: base + path) else { return }
        var r = URLRequest(url: u); r.httpMethod = "POST"; r.timeoutInterval = 300
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: r) { d, _, _ in
            let j = (d.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            DispatchQueue.main.async {
                if j["ok"] as? Bool != true, let e = j["error"] as? String {
                    self.addLog(-Int(Date().timeIntervalSince1970), "error", e)
                }
                then?(j)
            }
        }.resume()
    }

    private func health() async -> Bool {
        guard let d = await getJSON("/health", timeout: 2) as? [String: Any], d["ok"] as? Bool == true else { return false }
        let v = d["version"] as? Int ?? 0, port = d["port"] as? Int ?? 0
        let h = d["host"] as? [String: Any] ?? [:]
        if let es = d["events_seq"] as? Int, es < lastSeq { lastSeq = 0 }      // a restarted service counts again
        let hl = (h["ok"] as? Bool == true) ? "Audio Plugin Host v\(DeskModel.str(h["version"])) answers" : "Audio Plugin Host is not answering (it starts when needed)"
        await MainActor.run { self.status = "desk service v\(v) · 127.0.0.1:\(port)"; self.hostLine = hl }
        return true
    }

    static func str(_ v: Any?) -> String {
        guard let v = v, !(v is NSNull) else { return "" }
        if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            let d = n.doubleValue
            return d == d.rounded() && abs(d) < 1e9 ? String(Int(d)) : String(format: "%.2f", d)
        }
        if let a = v as? [Any] { return "[" + a.map { str($0) }.joined(separator: ", ") + "]" }
        if let m = v as? [String: Any] { return m.keys.sorted().map { "\($0) \(str(m[$0]))" }.joined(separator: ", ") }
        return "\(v)"
    }

    static func dbl(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }

    func refreshDesk() async {
        guard let d = await getJSON("/desk", timeout: 10) as? [String: Any], let r = d["result"] as? [String: Any] else { return }
        let p = r["plugin"] as? [String: Any] ?? [:]
        let ps = (r["params"] as? [[String: Any]] ?? []).map { x -> ParamRow in
            let lo = DeskModel.str(x["min"]), hi = DeskModel.str(x["max"])
            let ch = (x["choices"] as? [Any])?.count ?? 0
            let range = ch > 0 ? "\(ch) choices" : (lo.isEmpty ? "" : "\(lo) … \(hi)")
            return ParamRow(name: x["name"] as? String ?? "", text: (x["text"] as? String) ?? DeskModel.str(x["value"]), range: range)
        }
        await MainActor.run { self.plugin = p; self.params = ps; self.paramCount = r["param_count"] as? Int ?? ps.count }
    }

    func refreshBatteries() async {
        guard let d = await getJSON("/batteries", timeout: 10) as? [String: Any], let arr = d["result"] as? [[String: Any]] else { return }
        let rows = arr.map { b in
            BatteryRow(name: b["name"] as? String ?? "?", title: b["title"] as? String ?? (b["name"] as? String ?? "?"),
                       path: b["path"] as? String ?? "", tests: b["tests"] as? Int ?? 0, renders: b["renders"] as? Int ?? 0,
                       estS: DeskModel.dbl(b["est_s"]), ok: b["ok"] as? Bool ?? false, error: b["error"] as? String ?? "")
        }
        await MainActor.run {
            self.batteries = rows
            if self.batteryName.isEmpty || !rows.contains(where: { $0.name == self.batteryName }) {
                self.batteryName = rows.first(where: { $0.ok })?.name ?? ""
            }
        }
    }

    func refreshPlugins() async {
        guard let d = await getJSON("/plugins", timeout: 30) as? [String: Any], let arr = d["result"] as? [[String: Any]] else { return }
        var seen = Set<String>()
        let rows = arr.compactMap { p -> PluginRow? in
            let r = PluginRow(name: p["name"] as? String ?? "?", format: p["format"] as? String ?? "", path: p["path"] as? String ?? "",
                              vendor: p["vendor"] as? String ?? "")
            return seen.insert(r.id).inserted ? r : nil
        }
        await MainActor.run { self.plugins = rows }
    }

    // ---- the event stream
    private func stream() async {
        guard let u = URL(string: base + "/events?who=window&since=\(lastSeq)") else { return }
        var r = URLRequest(url: u); r.timeoutInterval = 3600 * 24
        guard let (bytes, _) = try? await URLSession.shared.bytes(for: r) else { return }
        do {
            for try await line in bytes.lines {
                guard line.hasPrefix("data: "),
                      let d = line.dropFirst(6).data(using: .utf8),
                      let e = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                await handle(e)
            }
        } catch {}
    }

    static func charts(_ any: Any?) -> [ChartData] {
        guard let arr = any as? [[String: Any]] else { return [] }
        return arr.map { v in
            let ss = (v["series"] as? [[String: Any]] ?? []).map { s in
                Series(name: s["name"] as? String ?? "", xs: (s["x"] as? [Any] ?? []).map { dbl($0) },
                       ys: (s["y"] as? [Any] ?? []).map { dbl($0) }, color: s["color"] as? String ?? "")
            }
            return ChartData(title: v["title"] as? String ?? "", xlabel: v["xlabel"] as? String ?? "", ylabel: v["ylabel"] as? String ?? "",
                             xlog: v["xlog"] as? Bool ?? false, kind: v["kind"] as? String ?? "line", series: ss)
        }
    }

    static func flat(_ any: Any?) -> [(String, String)] {
        guard let m = any as? [String: Any] else { return [] }
        return m.keys.sorted().map { ($0, str(m[$0])) }
    }

    private func handle(_ e: [String: Any]) async {
        let seq = e["seq"] as? Int ?? 0
        let type = e["type"] as? String ?? "?"
        if seq <= lastSeq && seq > 0 { return }
        lastSeq = max(lastSeq, seq)
        let t = Date(timeIntervalSince1970: DeskModel.dbl(e["t"]))
        func s(_ k: String) -> String { DeskModel.str(e[k]) }
        await MainActor.run {
            switch type {
            case "run.started":
                self.runId = s("id"); self.runDir = s("dir"); self.runState = "running"; self.endedElapsed = nil
                self.started = t; self.total = e["N"] as? Int ?? 0; self.n = 0; self.pct = 0
                self.etaS = DeskModel.dbl(e["eta_s"]); self.etaAt = t; self.speedRatio = 1
                let b = e["battery"] as? [String: Any] ?? [:]
                self.runTitle = b["title"] as? String ?? ""
                if let bn = b["name"] as? String, !bn.isEmpty { self.batteryName = bn }
                self.jobs = (e["jobs"] as? [[String: Any]] ?? []).map { j in
                    JobRow(n: j["n"] as? Int ?? 0, key: j["key"] as? String ?? "", testId: j["test_id"] as? String ?? "",
                           title: j["title"] as? String ?? "", kind: j["kind"] as? String ?? "", role: j["role"] as? String ?? "",
                           variant: DeskModel.str(j["variant"]), estS: DeskModel.dbl(j["est_s"]))
                }
                self.charts = []; self.numbers = []; self.chartsOf = ""
            case "job.started":
                self.n = e["n"] as? Int ?? 0; self.pct = 0
                self.current = s("title") + (s("variant").isEmpty ? "" : " · \(s("variant"))") + (s("role") == "ref" ? " · reference (silent sidechain)" : "")
                self.etaS = DeskModel.dbl(e["eta_s"]); self.etaAt = t
                if let i = self.jobs.firstIndex(where: { $0.n == self.n }) { self.jobs[i].state = "running" }
            case "job.progress":
                self.pct = DeskModel.dbl(e["pct"]); self.etaS = DeskModel.dbl(e["eta_s"]); self.etaAt = t
                if let i = self.jobs.firstIndex(where: { $0.n == (e["n"] as? Int ?? -1) }) { self.jobs[i].pct = self.pct }
            case "job.finished":
                let ok = e["ok"] as? Bool ?? false
                self.etaS = DeskModel.dbl(e["eta_s"]); self.etaAt = t; self.speedRatio = DeskModel.dbl(e["speed_ratio"])
                if let i = self.jobs.firstIndex(where: { $0.n == (e["n"] as? Int ?? -1) }) {
                    self.jobs[i].state = ok ? "done" : "failed"; self.jobs[i].elapsed = DeskModel.dbl(e["elapsed_s"]); self.jobs[i].pct = 100
                    self.jobs[i].headline = ok ? DeskModel.str(e["headline"]) : s("error")
                }
                let ch = DeskModel.charts(e["views"])
                let of = s("analysis_of").isEmpty ? s("key") : s("analysis_of") + " (with its reference)"
                if !ch.isEmpty && s("role") != "ref" { self.charts = ch; self.chartsOf = of; self.numbers = DeskModel.flat(e["headline"]) }
                else if !ch.isEmpty && self.charts.isEmpty { self.charts = ch; self.chartsOf = s("key") }
            case "run.stopping": self.runState = "stopping"
            case "run.finished":
                self.runState = s("state"); self.endedElapsed = DeskModel.dbl(e["elapsed_s"]); self.etaS = 0; self.etaAt = t
                self.current = ""
            case "desk.loading": self.loading = "putting \(s("name")) on the desk …"
            case "desk.plugin": self.loading = ""
            case "bench.cmd":
                // only commands sent after this app started (a reconnect replays old events)
                if DeskModel.dbl(e["t"]) >= BenchController.launchedAt {
                    BenchController.shared.remote(e["args"] as? [String: Any] ?? [:])
                }
            case "bench.log":
                if DeskModel.dbl(e["t"]) >= BenchController.launchedAt { BenchController.shared.remoteLog(e["args"] as? [String: Any] ?? [:]) }
            case "bench.analysis":
                BenchController.shared.fetchAnalysis()
            case "bench.step":
                if DeskModel.dbl(e["t"]) >= BenchController.launchedAt { BenchController.shared.remoteStep(e["args"] as? [String: Any] ?? [:]) }
            default: break
            }
            if type != "job.progress" {
                let text = DeskModel.describe(type, e)
                if !text.isEmpty { self.addLog(seq, type == "log" ? s("level") : "event", text, t) }
                // the desk's own battery events also go to the bench column (only what happened since this app started)
                if DeskModel.dbl(e["t"]) >= BenchController.launchedAt && !type.hasPrefix("bench.") && !type.hasPrefix("window.") {
                    var bt = text
                    if type == "run.started" { bt = "battery run started: \(self.runTitle), \(self.total) renders, about \(clock(DeskModel.dbl(e["eta_s"])))" }
                    if type == "run.finished" { bt = "battery run \(s("state")) in \(clock(DeskModel.dbl(e["elapsed_s"]))): \(s("dir"))" }
                    if type == "desk.plugin" { bt = "desk: plugin \(s("name")) on the desk" }
                    if !bt.isEmpty { BenchController.shared.addLine("DESK", bt, error: type == "log" && s("level") == "error") }
                }
            }
        }
        if type == "desk.plugin" { await refreshDesk() }
        if type == "run.finished" { await refreshBatteries() }
    }

    func addLog(_ id: Int, _ level: String, _ text: String, _ t: Date = Date()) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        log.insert(LogLine(id: id, time: f.string(from: t), level: level, text: text), at: 0)
        if log.count > 600 { log.removeLast(log.count - 600) }
    }

    static func describe(_ type: String, _ e: [String: Any]) -> String {
        func s(_ k: String) -> String { str(e[k]) }
        switch type {
        case "log": return s("msg")
        case "job.started": return "▶ \(s("n"))/\(s("N")) \(s("key"))" + (s("params").isEmpty ? "" : "  ·  \(s("params"))")
        case "job.finished": return (e["ok"] as? Bool == true ? "✓ " : "✗ ") + "\(s("key")) in \(s("elapsed_s")) s" +
            (e["ok"] as? Bool == true ? "  ·  \(s("headline"))" : "  ·  \(s("error"))")
        case "window.connected", "window.disconnected", "server.started": return type == "server.started" ? "desk service started on port \(s("port"))" : ""
        case "run.started", "run.finished", "desk.plugin", "desk.loading", "run.stopping": return ""
        case "bench.cmd": return "bench: \(str((e["args"] as? [String: Any])?["cmd"])) (by API)"
        case "bench.log", "bench.step", "bench.analysis": return ""
        default: return type
        }
    }

    // ---- what the buttons ask (Python does it)
    func put(_ p: PluginRow) { loading = "putting \(p.name) on the desk …"; post("/desk", ["path": p.path]) { _ in self.loading = "" } }
    func runBattery() { guard !batteryName.isEmpty else { return }; post("/run", ["battery": batteryName, "wait_window": false]) }
    func stop() { post("/stop", [:]) }
    func openRun() { if !runDir.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: runDir)) } }
    func openRuns() { NSWorkspace.shared.open(URL(fileURLWithPath: DeskModel.root + "/runs")) }
    func reloadBatteries() { Task { await refreshBatteries() } }

    /// the time left now: the last estimate from the service, counted down between events
    func timeLeft(_ now: Date) -> Double {
        guard running else { return 0 }
        return max(0, etaS - now.timeIntervalSince(etaAt))
    }
    func elapsed(_ now: Date) -> Double {
        if let e = endedElapsed { return e }
        return runState == "idle" ? 0 : now.timeIntervalSince(started)
    }

    // ---- the picture for --shot
    func demo() {
        online = true
        status = "desk service v1 · 127.0.0.1:8970"
        hostLine = "Audio Plugin Host v4 answers"
        plugin = ["name": "Pro-C 2", "manufacturer": "FabFilter", "latency_samples": 0, "path": "/Library/Audio/Plug-Ins/VST3/FabFilter Pro-C 2.vst3"]
        paramCount = 51
        params = [ParamRow(name: "threshold", text: "-18.00 dB", range: "-60 … 0"), ParamRow(name: "ratio", text: "4.00:1", range: "300 choices"),
                  ParamRow(name: "attack", text: "0.255 ms", range: "0.01 … 250"), ParamRow(name: "release", text: "209.2 ms", range: "1 … 997.10")]
        batteries = [BatteryRow(name: "proof_compressor_sc", title: "Proof: a compressor with an external sidechain", path: "/x.json", tests: 6, renders: 9, estS: 23, ok: true, error: "")]
        batteryName = "proof_compressor_sc"
        runTitle = "Proof: a compressor with an external sidechain (short)"
        runState = "running"; runId = "20261213_120000_Pro-C-2_proof"; total = 9; n = 7; pct = 40
        current = "External sidechain: 1 kHz band keys pink noise"
        started = Date().addingTimeInterval(-14); etaS = 9; etaAt = Date()
        let names = [("linear_ess", "ess"), ("static_curve", "level_steps"), ("attack_release", "bursts"), ("threshold_sweep", "noise"),
                     ("threshold_sweep", "noise"), ("threshold_sweep", "noise"), ("sidechain_1k", "sidechain"), ("sidechain_1k", "sidechain"), ("null_vs_wire", "null")]
        var js: [JobRow] = []
        for (i, x) in names.enumerated() {
            let key = String(format: "%02d", i + 1) + "_" + x.0
            let variant = (3...5).contains(i) ? "threshold=\(-40 + 10 * (i - 3))" : ""
            var j = JobRow(n: i + 1, key: key, testId: x.0, title: x.0, kind: x.1, role: i == 7 ? "ref" : "main", variant: variant, estS: 2.1)
            j.state = i < 6 ? "done" : (i == 6 ? "running" : "waiting")
            j.elapsed = i < 6 ? 1.8 : 0
            j.pct = i == 6 ? 40 : 0
            j.headline = i < 6 ? "gain_rms_db -3.1" : ""
            js.append(j)
        }
        jobs = js
        let f: [Double] = stride(from: 0.0, to: 1.0, by: 0.02).map { (v: Double) -> Double in 20.0 * pow(1000.0, v) }
        let sin: [Double] = f.map { (x: Double) -> Double in -40.0 - 3.0 * log2(x / 20.0) }
        let sout: [Double] = f.map { (x: Double) -> Double in
            let notch: Double = abs(log2(x / 1000.0)) < 0.4 ? 8.0 : 0.0
            return -42.0 - 3.0 * log2(x / 20.0) - notch
        }
        let red: [Double] = f.map { (x: Double) -> Double in
            let o: Double = log2(x / 1000.0) * 2.0
            return -12.0 * exp(-(o * o))
        }
        let ts: [Double] = Array(stride(from: 0.0, to: 4.0, by: 0.05))
        let tr: [Double] = ts.map { (t: Double) -> Double in ((t > 0.7 && t < 1.7) || (t > 2.7 && t < 3.7)) ? -11.0 : 0.0 }
        let c1 = ChartData(title: "Input vs output spectrum", xlabel: "Hz", ylabel: "dB", xlog: true, kind: "line",
                           series: [Series(name: "in", xs: f, ys: sin, color: "gray"), Series(name: "out", xs: f, ys: sout, color: "orange")])
        let c2 = ChartData(title: "Reduction per band", xlabel: "Hz", ylabel: "dB", xlog: true, kind: "bars",
                           series: [Series(name: "reduction", xs: f, ys: red, color: "red")])
        let c3 = ChartData(title: "Reduction over time at 1000 Hz", xlabel: "s", ylabel: "dB", xlog: false, kind: "line",
                           series: [Series(name: "gain", xs: ts, ys: tr, color: "red")])
        charts = [c1, c2, c3]
        chartsOf = "07_sidechain_1k"
        numbers = [("max_reduction_db", "-11.80"), ("max_reduction_hz", "1000"), ("attack_ms_63_90", "[4.2, 9.1]")]
        log = [LogLine(id: 3, time: "12:00:14", level: "event", text: "▶ 7/9 07_sidechain_1k"),
               LogLine(id: 2, time: "12:00:12", level: "event", text: "✓ 06_threshold_sweep_threshold_-20.0 in 1.7 s"),
               LogLine(id: 1, time: "12:00:00", level: "info", text: "run 20261213_120000_Pro-C-2_proof: 9 renders, about 23 s")]
    }
}

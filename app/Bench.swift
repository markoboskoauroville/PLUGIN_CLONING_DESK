// THE BENCH (v3): a side-by-side listening bench. Marko, 13.12.2026: "a side-by-side comparison of two plugins. You make
// a split screen, original and ours, and then you go back and forth comparing the results. I can see in the user
// interface which one you are using ... I can test with my mouse ... and also test the sound before and after with
// bypassing." Two stems (VOX, GUITAR) stream from their files by segment, are summed and fanned out into two Audio Units
// (ORIGINAL left, CLONE right); exactly one side is heard (A/B). Fable drives it by API: the desk service publishes
// POST /bench/cmd as the SSE event "bench.cmd"; the bench posts its whole state to /bench/state.
// Black box only: the plugins are hosted through public Apple APIs; nothing of their bundles is read.
import AppKit
import AVFoundation
import AudioToolbox
import CoreAudioKit
import Accelerate
import SwiftUI

enum Src: String { case marko = "MARKO", fable = "FABLE", bench = "BENCH" }

struct BenchLine: Identifiable {
    let id: Int
    let time: String
    let src: String
    let text: String
}

func fourCC(_ s: String) -> OSType {
    var r: OSType = 0
    for c in Array(s.utf8).prefix(4) { r = (r << 8) | OSType(c) }
    return r
}

func fourStr(_ v: OSType) -> String {
    let bytes: [UInt8] = [24, 16, 8, 0].map { (sh: OSType) -> UInt8 in UInt8((v >> sh) & 0xff) }
    return String(bytes: bytes, encoding: .ascii) ?? "????"
}

func dbToLin(_ db: Double) -> Float { Float(pow(10.0, db / 20.0)) }

func normKey(_ s: String) -> String {
    s.lowercased().filter { $0 != " " && $0 != "_" && $0 != "-" && $0 != "." }
}

/// one side of the bench: ORIGINAL or CLONE
final class BenchSide {
    let key: String            // orig | clone
    let title: String          // ORIGINAL | CLONE
    let letter: String         // A | B
    var desc: AudioComponentDescription
    var unit: AVAudioUnit?
    var loading = false
    var error = ""
    let gain = AVAudioMixerNode()      // listening (0/1) x trim
    let wire = AVAudioMixerNode()      // stands in (silent) while no unit is loaded
    var bypass = false
    var delta = false
    var trimDb = 0.0
    var rmsDb = -Double.infinity
    var editorView: NSView?
    var editorVC: NSViewController?
    var editorNote = ""
    var linkToken: AUParameterObserverToken?
    private var ring: [(Double, Double, Int)] = []     // (time, mean square, frames)
    private let lock = NSLock()

    init(key: String, title: String, letter: String, desc: AudioComponentDescription) {
        self.key = key; self.title = title; self.letter = letter; self.desc = desc
        wire.outputVolume = 0
    }

    var insert: AVAudioNode { unit ?? wire }
    var loaded: Bool { unit != nil }
    var name: String { unit?.auAudioUnit.audioUnitName ?? "" }
    var version: String {
        guard let u = unit else { return "" }
        let v = u.auAudioUnit.componentVersion
        return "\(v >> 16).\((v >> 8) & 0xff).\(v & 0xff)"
    }
    var latencyS: Double { unit?.auAudioUnit.latency ?? 0 }
    var component: String { "\(fourStr(desc.componentType))/\(fourStr(desc.componentSubType))/\(fourStr(desc.componentManufacturer))" }
    var params: [AUParameter] { unit?.auAudioUnit.parameterTree?.allParameters ?? [] }

    func feed(_ buf: AVAudioPCMBuffer) {
        let n = Int(buf.frameLength)
        guard n > 0, let data = buf.floatChannelData else { return }
        let ch = Int(buf.format.channelCount)
        var acc: Float = 0
        for c in 0..<ch {
            var m: Float = 0
            vDSP_measqv(data[c], 1, &m, vDSP_Length(n))
            acc += m
        }
        acc /= Float(max(1, ch))
        let now = Date().timeIntervalSince1970
        lock.lock()
        ring.append((now, Double(acc), n))
        while let f = ring.first, now - f.0 > 3.0 { ring.removeFirst() }
        lock.unlock()
    }

    /// RMS over the last 3 s, dB full scale
    func measure() -> Double {
        let now = Date().timeIntervalSince1970
        lock.lock()
        while let f = ring.first, now - f.0 > 3.0 { ring.removeFirst() }
        var s = 0.0, n = 0
        for r in ring { s += r.1 * Double(r.2); n += r.2 }
        lock.unlock()
        guard n > 0, s > 0 else { return -Double.infinity }
        return 10 * log10(s / Double(n))
    }

    func clearRing() { lock.lock(); ring.removeAll(); lock.unlock() }

    func findParam(_ id: String) -> AUParameter? {
        let ps = params
        if let p = ps.first(where: { $0.identifier == id }) { return p }
        if let a = UInt64(id), let p = ps.first(where: { $0.address == a }) { return p }
        let k = normKey(id)
        return ps.first(where: { normKey($0.identifier) == k }) ?? ps.first(where: { normKey($0.displayName) == k })
    }

    var deltaParam: AUParameter? {
        let ps = params
        return ps.first(where: { $0.identifier.lowercased() == "delta" || $0.displayName.lowercased() == "delta" })
            ?? ps.first(where: { $0.identifier.lowercased().contains("delta") || $0.displayName.lowercased().contains("delta") })
    }
}

/// the playhead and the meters: published apart, so 15 updates a second redraw only what moves
final class BenchClock: ObservableObject {
    @Published var pos = 0.0
    @Published var rmsO = -Double.infinity
    @Published var rmsC = -Double.infinity
}

final class BenchController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = BenchController()
    static let launchedAt = Date().timeIntervalSince1970
    static let origDesc = AudioComponentDescription(componentType: fourCC("aufx"), componentSubType: fourCC("Sth3"),
                                                    componentManufacturer: fourCC("OekS"), componentFlags: 0, componentFlagsMask: 0)
    static let cloneDesc = AudioComponentDescription(componentType: fourCC("aufx"), componentSubType: fourCC("MRes"),
                                                     componentManufacturer: fourCC("Mntr"), componentFlags: 0, componentFlagsMask: 0)

    weak var desk: DeskModel?
    var window: NSWindow?
    let clock = BenchClock()

    // the graph
    let engine = AVAudioEngine()
    let pV = AVAudioPlayerNode(), pG = AVAudioPlayerNode()
    let mixV = AVAudioMixerNode(), mixG = AVAudioMixerNode()
    let sum = AVAudioMixerNode()
    let orig = BenchSide(key: "orig", title: "ORIGINAL", letter: "A", desc: BenchController.origDesc)
    let clone = BenchSide(key: "clone", title: "CLONE", letter: "B", desc: BenchController.cloneDesc)
    var sides: [BenchSide] { [orig, clone] }
    private var built = false
    private var setupDone = false

    // published state
    @Published var isOpen = false
    @Published var playing = false
    @Published var listening = "orig"
    @Published var loop = false
    @Published var regionStart: Double? = nil
    @Published var regionEnd: Double? = nil
    @Published var viewStart = 0.0
    @Published var viewEnd = 1.0
    @Published var masterDb = -12.0
    @Published var match = false
    @Published var link = false
    @Published var solo: String? = nil
    @Published var muteV = false
    @Published var muteG = false
    @Published var fableNow = "waiting for Fable"
    @Published var log: [BenchLine] = []
    @Published var flash: Set<String> = []
    @Published var voxPath = ""
    @Published var guitarPath = ""
    @Published var duration = 0.0
    @Published var peaksV: [Float] = []
    @Published var peaksG: [Float] = []
    @Published var progV = 0.0
    @Published var progG = 0.0
    @Published var engineNote = ""

    // files and scheduling
    var fileV: AVAudioFile?
    var fileG: AVAudioFile?
    var sr = 48000.0
    var lengthFrames: AVAudioFramePosition = 0
    private struct Seg { let pStart: AVAudioFramePosition; let fStart: AVAudioFramePosition; let count: AVAudioFramePosition }
    private var segs: [Seg] = []
    private var nextFile: AVAudioFramePosition = 0
    private var nextPlayer: AVAudioFramePosition = 0
    private var pending = 0
    private var gen = 0
    private let chunk: AVAudioFramePosition = 48000 * 3
    private var position = 0.0
    private var timer: Timer?
    private var lastPost = 0.0
    private var logN = 0
    private var peaksGen = 0

    var fmt: AVAudioFormat { AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)! }

    // ---------------------------------------------------------------- window
    func open() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 2300, height: 1300),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Bench"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 1400, height: 860)
            let hv = NSHostingView(rootView: BenchView(b: self, desk: desk ?? DeskModel(), clock: clock))
            hv.sizingOptions = []
            w.contentView = hv
            w.delegate = self
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        isOpen = true
        if !built { buildGraph() }
        if !setupDone {
            setupDone = true
            let home = NSHomeDirectory()
            let v = home + "/Desktop/01VOX.wav", g = home + "/Desktop/02GUITAR.wav"
            let fm = FileManager.default
            loadStems(vox: fm.fileExists(atPath: v) ? v : nil, guitar: fm.fileExists(atPath: g) ? g : nil)
            loadAU(orig, BenchController.origDesc)
            loadAU(clone, BenchController.cloneDesc, quietMissing: true)
        } else {
            startEngine()
        }
        startTimer()
        postState(force: true)
    }

    func closeWindow() { window?.close() }

    func windowWillClose(_ n: Notification) {
        stopPlay()
        engine.stop()
        isOpen = false
        timer?.invalidate(); timer = nil
        addLog(.bench, "bench closed (engine stopped)")
        postState(force: true)
    }

    func windowDidBecomeKey(_ n: Notification) { titleOff() }
    func windowDidResize(_ n: Notification) { titleOff() }
    func titleOff() {
        guard let w = window else { return }
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
    }

    // ---------------------------------------------------------------- graph
    private func buildGraph() {
        built = true
        for n in [pV, pG, mixV, mixG, sum] as [AVAudioNode] { engine.attach(n) }
        for s in sides { engine.attach(s.gain); engine.attach(s.wire) }
        connectAll()
        applyMixer()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.addLog(.bench, "the audio output changed: engine restarted")
            let was = self.playing
            self.stopPlay()
            self.startEngine()
            if was { self.play() }
        }
    }

    private func connectAll() {
        let f = fmt
        engine.disconnectNodeOutput(pV); engine.disconnectNodeOutput(pG)
        engine.connect(pV, to: mixV, format: fileV?.processingFormat ?? f)
        engine.connect(pG, to: mixG, format: fileG?.processingFormat ?? f)
        engine.disconnectNodeOutput(mixV); engine.disconnectNodeOutput(mixG)
        engine.connect(mixV, to: sum, fromBus: 0, toBus: 0, format: f)
        engine.connect(mixG, to: sum, fromBus: 0, toBus: 1, format: f)
        connectSides()
    }

    private func connectSides() {
        let f = fmt
        engine.disconnectNodeOutput(sum)
        for s in sides {
            engine.disconnectNodeOutput(s.wire)
            if let u = s.unit { engine.disconnectNodeOutput(u) }
            engine.disconnectNodeOutput(s.gain)
        }
        engine.connect(sum, to: [AVAudioConnectionPoint(node: orig.insert, bus: 0), AVAudioConnectionPoint(node: clone.insert, bus: 0)],
                       fromBus: 0, format: f)
        for (i, s) in sides.enumerated() {
            engine.connect(s.insert, to: s.gain, format: f)
            engine.connect(s.gain, to: engine.mainMixerNode, fromBus: 0, toBus: AVAudioNodeBus(i), format: f)
        }
    }

    func startEngine() {
        guard isOpen else { return }
        if engine.isRunning { return }
        engine.prepare()
        do { try engine.start(); engineNote = "" }
        catch { engineNote = "the audio engine did not start: \(error.localizedDescription)"; addLog(.bench, engineNote) }
    }

    /// stem solo / mute, master, listening side
    func applyMixer(ramp: Bool = false) {
        mixV.outputVolume = (muteV || (solo != nil && solo != "vox")) ? 0 : 1
        mixG.outputVolume = (muteG || (solo != nil && solo != "guitar")) ? 0 : 1
        engine.mainMixerNode.outputVolume = dbToLin(masterDb)
        let tO: Float = listening == "orig" ? 1 : 0
        let tC: Float = listening == "clone" ? dbToLin(clone.trimDb) : 0
        if !ramp { orig.gain.outputVolume = tO; clone.gain.outputVolume = tC; return }
        let fO = orig.gain.outputVolume, fC = clone.gain.outputVolume
        let og = orig.gain, cg = clone.gain
        DispatchQueue.global(qos: .userInteractive).async {
            for i in 1...10 {                                     // about 10 ms
                let k = Float(i) / 10
                og.outputVolume = fO + (tO - fO) * k
                cg.outputVolume = fC + (tC - fC) * k
                usleep(1000)
            }
        }
    }

    // ---------------------------------------------------------------- stems
    func loadStems(vox: String?, guitar: String?) {
        let was = playing
        stopPlay()
        engine.stop()
        fileV = nil; fileG = nil
        voxPath = vox ?? ""; guitarPath = guitar ?? ""
        for (p, isV) in [(vox, true), (guitar, false)] {
            guard let p, !p.isEmpty else { continue }
            do {
                let f = try AVAudioFile(forReading: URL(fileURLWithPath: (p as NSString).expandingTildeInPath))
                if isV { fileV = f } else { fileG = f }
            } catch { addLog(.bench, "could not open \(p): \(error.localizedDescription)") }
        }
        sr = fileV?.processingFormat.sampleRate ?? fileG?.processingFormat.sampleRate ?? 48000
        lengthFrames = max(fileV?.length ?? 0, fileG?.length ?? 0)
        duration = Double(lengthFrames) / sr
        if built { connectAll() }
        viewStart = 0; viewEnd = max(1, duration)
        if duration > 0 {
            let a = min(60.0, max(0, duration - 1)), b = min(90.0, duration)
            regionStart = a; regionEnd = b
            position = a
        } else { regionStart = nil; regionEnd = nil; position = 0 }
        clock.pos = position
        computePeaks()
        if fileV != nil || fileG != nil {
            addLog(.bench, "stems: VOX \(fileV != nil ? (voxPath as NSString).lastPathComponent : "none"), GUITAR \(fileG != nil ? (guitarPath as NSString).lastPathComponent : "none"), \(hms(duration)) at \(Int(sr)) Hz")
        }
        startEngine()
        if was { play() }
    }

    private func computePeaks() {
        peaksGen += 1
        let g = peaksGen
        peaksV = []; peaksG = []; progV = 0; progG = 0
        for (path, isV) in [(voxPath, true), (guitarPath, false)] where !path.isEmpty {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let r = Peaks.load(path: path, cols: 4000) { p in
                    DispatchQueue.main.async { guard let self, self.peaksGen == g else { return }; if isV { self.progV = p } else { self.progG = p } }
                }
                DispatchQueue.main.async {
                    guard let self, self.peaksGen == g else { return }
                    if isV { self.peaksV = r ?? []; self.progV = 1 } else { self.peaksG = r ?? []; self.progG = 1 }
                }
            }
        }
    }

    // ---------------------------------------------------------------- transport
    private func frame(_ s: Double) -> AVAudioFramePosition { AVAudioFramePosition(max(0, s) * sr) }
    private var primary: AVAudioPlayerNode { fileV != nil ? pV : pG }

    func play() {
        guard !playing else { return }
        guard fileV != nil || fileG != nil else { addLog(.bench, "no stems loaded"); return }
        startEngine()
        guard engine.isRunning else { return }
        var s = position
        if loop, let a = regionStart, let b = regionEnd, s < a || s >= b - 0.01 { s = a }
        if s >= duration - 0.05 { s = regionStart ?? 0 }
        gen += 1
        segs = []; pending = 0
        nextFile = frame(s); nextPlayer = 0
        pV.stop(); pG.stop()
        scheduleNext(); scheduleNext(); scheduleNext()
        let t = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.06))
        if fileV != nil { pV.play(at: t) }
        if fileG != nil { pG.play(at: t) }
        position = s
        playing = true
        for sd in sides { sd.clearRing() }
    }

    private func scheduleNext() {
        let g = gen
        var start = nextFile
        let looping = loop && regionStart != nil && regionEnd != nil
        let endLimit: AVAudioFramePosition = looping ? frame(regionEnd!) : lengthFrames
        if start >= endLimit {
            if looping { start = frame(regionStart!) } else { return }
        }
        let n = min(chunk, endLimit - start)
        guard n > 0 else { return }
        let when = AVAudioTime(sampleTime: nextPlayer, atRate: sr)
        let prim = primary
        for (p, f) in [(pV, fileV), (pG, fileG)] {
            guard let f else { continue }
            let isPrim = p === prim
            if start < f.length {
                let nn = AVAudioFrameCount(min(n, f.length - start))
                if isPrim {
                    p.scheduleSegment(f, startingFrame: start, frameCount: nn, at: when, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                        DispatchQueue.main.async { self?.segmentDone(g) }
                    }
                } else {
                    p.scheduleSegment(f, startingFrame: start, frameCount: nn, at: when, completionHandler: nil)
                }
            } else if isPrim {
                // the clock stem is shorter than the other: keep the rhythm with silence
                let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(n))!
                buf.frameLength = AVAudioFrameCount(n)
                p.scheduleBuffer(buf, at: when, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    DispatchQueue.main.async { self?.segmentDone(g) }
                }
            }
        }
        segs.append(Seg(pStart: nextPlayer, fStart: start, count: n))
        if segs.count > 12 { segs.removeFirst(segs.count - 12) }
        pending += 1
        nextPlayer += n
        nextFile = start + n
    }

    private func segmentDone(_ g: Int) {
        guard g == gen, playing else { return }
        pending -= 1
        scheduleNext()
        if pending <= 0 {
            stopPlay(keep: true)
            position = duration
            clock.pos = position
            addLog(.bench, "reached the end")
            postState(force: true)
        }
    }

    /// where the playhead is now, in seconds of the file
    func currentPos() -> Double {
        guard playing, let nt = primary.lastRenderTime, nt.isSampleTimeValid,
              let pt = primary.playerTime(forNodeTime: nt) else { return position }
        let s = pt.sampleTime
        if s < 0 { return segs.first.map { Double($0.fStart) / sr } ?? position }
        for g in segs.reversed() where s >= g.pStart {
            let off = min(s - g.pStart, g.count)
            return Double(g.fStart + off) / sr
        }
        return position
    }

    func stopPlay(keep: Bool = false) {
        guard playing else { return }
        if !keep { position = currentPos() }
        gen += 1
        playing = false
        pV.stop(); pG.stop()
        clock.pos = position
    }

    func seek(_ s: Double) {
        let t = max(0, min(duration, s))
        if playing { stopPlay(); position = t; play() } else { position = t }
        clock.pos = position
    }

    // ---------------------------------------------------------------- audio units
    func loadAU(_ s: BenchSide, _ d: AudioComponentDescription, quietMissing: Bool = false) {
        s.desc = d
        s.error = ""
        let found = AVAudioUnitComponentManager.shared().components(matching: d)
        if found.isEmpty {
            s.error = "not installed (\(s.component))"
            if s.unit != nil { detachUnit(s) }
            if !quietMissing { addLog(.bench, "\(s.title): \(s.component) is not installed") }
            objectWillChange.send()
            postState(force: true)
            return
        }
        s.loading = true
        objectWillChange.send()
        addLog(.bench, "\(s.title): loading \(found.first?.name ?? s.component) …")
        AVAudioUnit.instantiate(with: d, options: []) { [weak self] u, err in
            DispatchQueue.main.async { self?.attach(u, err, to: s) }
        }
    }

    private func detachUnit(_ s: BenchSide) {
        let was = playing
        stopPlay()
        engine.stop()
        if let old = s.unit {
            if let t = s.linkToken { old.auAudioUnit.parameterTree?.removeParameterObserver(t); s.linkToken = nil }
            old.removeTap(onBus: 0)
            engine.disconnectNodeOutput(old)
            engine.detach(old)
        }
        s.unit = nil; s.editorView = nil; s.editorVC = nil; s.bypass = false; s.delta = false
        if built { connectSides() }
        startEngine()
        if was { play() }
    }

    private func attach(_ u: AVAudioUnit?, _ err: Error?, to s: BenchSide) {
        s.loading = false
        guard let u else {
            s.error = "could not load: \(err?.localizedDescription ?? "unknown")"
            addLog(.bench, "\(s.title): \(s.error)")
            objectWillChange.send(); postState(force: true); return
        }
        if s.unit != nil { detachUnit(s) }
        let was = playing
        stopPlay()
        engine.stop()
        s.unit = u
        engine.attach(u)
        if built { connectSides() }
        u.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak s] buf, _ in s?.feed(buf) }
        s.bypass = false; s.delta = s.deltaParam.map { $0.value > ($0.minValue + $0.maxValue) / 2 } ?? false
        startEngine()
        if was { play() }
        if s === orig { relink() }
        let lat = Int((s.latencyS * sr).rounded())
        addLog(.bench, "\(s.title): \(s.name) \(s.version) loaded, latency \(lat) samples, \(s.params.count) parameters")
        requestEditor(s)
        objectWillChange.send()
        postState(force: true)
    }

    private func requestEditor(_ s: BenchSide) {
        guard let u = s.unit else { return }
        s.editorView = nil; s.editorVC = nil; s.editorNote = "opening the editor …"
        u.auAudioUnit.requestViewController { [weak self] vc in
            DispatchQueue.main.async {
                guard let self, s.unit === u else { return }
                if let vc {
                    let v = vc.view
                    var size = vc.preferredContentSize
                    if size.width < 20 || size.height < 20 { size = v.frame.size }
                    if size.width < 20 || size.height < 20 { size = NSSize(width: 900, height: 560) }
                    v.frame = NSRect(origin: .zero, size: size)
                    s.editorVC = vc; s.editorView = v; s.editorNote = ""
                } else {
                    let g = AUGenericView(audioUnit: u.audioUnit)
                    g.showsExpertParameters = true
                    let sz = g.frame.size
                    g.frame = NSRect(x: 0, y: 0, width: max(600, sz.width), height: max(400, sz.height))
                    s.editorView = g
                    s.editorNote = "the plugin gave no editor of its own: generic parameter view"
                }
                self.objectWillChange.send()
            }
        }
    }

    func rescan() {
        for s in sides where s.unit == nil && !s.loading { loadAU(s, s.desc, quietMissing: s === clone) }
        addLog(.bench, "rescan: ORIGINAL \(orig.loaded ? "loaded" : (orig.error.isEmpty ? "loading" : orig.error)), CLONE \(clone.loaded ? "loaded" : (clone.loading ? "loading" : "not built yet"))")
    }

    // ---------------------------------------------------------------- link (original → clone)
    func relink() {
        if let u = orig.unit, let t = orig.linkToken { u.auAudioUnit.parameterTree?.removeParameterObserver(t); orig.linkToken = nil }
        guard link, let tree = orig.unit?.auAudioUnit.parameterTree else { return }
        orig.linkToken = tree.token(byAddingParameterObserver: { [weak self] addr, value in
            DispatchQueue.main.async { self?.linkCopy(addr, value) }
        })
        // copy everything once, so both start equal
        for p in orig.params { linkCopy(p.address, p.value) }
    }

    private func linkCopy(_ addr: AUParameterAddress, _ value: AUValue) {
        guard link, let op = orig.unit?.auAudioUnit.parameterTree?.parameter(withAddress: addr) else { return }
        let cps = clone.params
        guard !cps.isEmpty else { return }
        let kid = normKey(op.identifier), kname = normKey(op.displayName)
        guard let cp = cps.first(where: { $0.identifier == op.identifier }) ?? cps.first(where: { normKey($0.identifier) == kid })
                ?? cps.first(where: { normKey($0.displayName) == kname }) else { return }
        var v = value
        if cp.minValue != op.minValue || cp.maxValue != op.maxValue {
            let span = op.maxValue - op.minValue
            let n = span != 0 ? (value - op.minValue) / span : 0
            v = cp.minValue + n * (cp.maxValue - cp.minValue)
        }
        if cp.value != v { cp.value = v }
    }

    // ---------------------------------------------------------------- the one entry for every action
    func side(_ a: [String: Any]) -> BenchSide? {
        let s = (a["side"] as? String ?? "").lowercased()
        if ["orig", "original", "a"].contains(s) { return orig }
        if ["clone", "b"].contains(s) { return clone }
        return nil
    }

    static func bool(_ v: Any?, default d: Bool) -> Bool {
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return ["1", "true", "on", "yes"].contains(s.lowercased()) }
        return d
    }

    static func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    /// a command from the API (SSE event "bench.cmd")
    func remote(_ a: [String: Any]) {
        let cmd = a["cmd"] as? String ?? ""
        if cmd != "open" && cmd != "say" && cmd != "log" && window == nil { open() }
        act(a, .fable)
    }

    /// every action of the bench, by mouse or by API, goes through here (logged, flashed when it came from Fable)
    func act(_ a: [String: Any], _ src: Src, quiet: Bool = false) {
        let cmd = a["cmd"] as? String ?? ""
        var text = cmd
        var keys: [String] = []
        switch cmd {
        case "open": open(); text = "open the bench"
        case "close": closeWindow(); text = "close the bench"
        case "load_stems":
            loadStems(vox: a["vox"] as? String ?? (voxPath.isEmpty ? nil : voxPath), guitar: a["guitar"] as? String ?? (guitarPath.isEmpty ? nil : guitarPath))
            text = "load stems"; keys = ["lanes"]
        case "play": play(); text = "PLAY from \(hms(position))"; keys = ["play"]
        case "stop": stopPlay(); text = "STOP at \(hms(position))"; keys = ["stop"]
        case "seek":
            let s = BenchController.num(a["s"]) ?? 0
            seek(s); text = "seek to \(hms(s))"; keys = ["lanes"]
        case "region":
            if let s0 = BenchController.num(a["start_s"]), let s1 = BenchController.num(a["end_s"]), s1 > s0 {
                regionStart = max(0, min(duration, s0)); regionEnd = max(0, min(duration, s1))
                text = "region \(hms(regionStart!)) – \(hms(regionEnd!))"
                if !playing { position = regionStart!; clock.pos = position }
            } else { regionStart = nil; regionEnd = nil; text = "region cleared" }
            keys = ["lanes", "region"]
        case "loop": loop = BenchController.bool(a["on"], default: !loop); text = "LOOP \(loop ? "on" : "off")"; keys = ["loop"]
        case "listen":
            if let s = side(a) { listening = s.key; applyMixer(ramp: true); text = "LISTEN \(s.letter) · \(s.title)"; keys = ["listen.\(s.key)", "panel.\(s.key)"] }
        case "bypass":
            if let s = side(a) {
                s.bypass = BenchController.bool(a["on"], default: !s.bypass)
                s.unit?.auAudioUnit.shouldBypassEffect = s.bypass
                text = "BYPASS \(s.title) \(s.bypass ? "on" : "off")"; keys = ["bypass.\(s.key)"]
            }
        case "delta":
            if let s = side(a) {
                if let p = s.deltaParam {
                    s.delta = BenchController.bool(a["on"], default: !s.delta)
                    p.value = s.delta ? p.maxValue : p.minValue
                    text = "DELTA \(s.title) \(s.delta ? "on" : "off") (\(p.displayName))"
                } else { text = "DELTA \(s.title): the plugin has no delta parameter" }
                keys = ["delta.\(s.key)"]
            }
        case "solo":
            let st = (a["stem"] as? String)?.lowercased()
            if st == "vox" || st == "guitar" {
                solo = (solo == st && BenchController.bool(a["toggle"], default: false)) ? nil : st
            } else { solo = nil }
            applyMixer(); text = "SOLO \(solo?.uppercased() ?? "off")"; keys = ["solo.vox", "solo.guitar"]
        case "mute":
            let st = (a["stem"] as? String ?? "").lowercased()
            if st == "vox" { muteV = BenchController.bool(a["on"], default: !muteV) }
            if st == "guitar" { muteG = BenchController.bool(a["on"], default: !muteG) }
            applyMixer(); text = "MUTE \(st.uppercased()) \((st == "vox" ? muteV : muteG) ? "on" : "off")"; keys = ["mute.\(st)"]
        case "match":
            match = BenchController.bool(a["on"], default: !match)
            if !match { clone.trimDb = 0; applyMixer() } else { matchStep(full: true) }
            text = "LEVEL MATCH \(match ? "on" : "off")"; keys = ["match"]
        case "link":
            link = BenchController.bool(a["on"], default: !link); relink()
            text = "LINK original → clone \(link ? "on" : "off")"; keys = ["link"]
        case "master_db":
            masterDb = max(-60, min(0, BenchController.num(a["db"]) ?? masterDb)); applyMixer()
            text = String(format: "MASTER %.1f dB", masterDb); keys = ["master"]
        case "say":
            fableNow = a["text"] as? String ?? ""; text = "FABLE NOW: \(fableNow)"; keys = ["fable"]
        case "log": text = a["text"] as? String ?? ""
        case "set_param":
            if let s = side(a), let id = (a["id"] as? String) ?? (BenchController.num(a["id"]).map { String(Int($0)) }), let p = s.findParam(id) {
                var v: Double? = nil
                if let m = a["value"] as? [String: Any], let n = BenchController.num(m["norm"]) { v = Double(p.minValue) + n * Double(p.maxValue - p.minValue) }
                else if let n = BenchController.num(a["norm"]) { v = Double(p.minValue) + n * Double(p.maxValue - p.minValue) }
                else { v = BenchController.num(a["value"]) }
                if let v {
                    p.value = AUValue(min(Double(p.maxValue), max(Double(p.minValue), v)))
                    text = "\(s.title) \(p.displayName) = \(p.string(fromValue: nil))"
                } else { text = "set_param: no value" }
                keys = ["panel.\(s.key)"]
            } else { text = "set_param: no such side or parameter (\(DeskModel.str(a["id"])))" }
        case "load_au":
            if let s = side(a) {
                let d = AudioComponentDescription(componentType: fourCC(a["type"] as? String ?? "aufx"),
                                                  componentSubType: fourCC(a["subtype"] as? String ?? ""),
                                                  componentManufacturer: fourCC(a["manufacturer"] as? String ?? ""),
                                                  componentFlags: 0, componentFlagsMask: 0)
                if s.unit != nil { detachUnit(s) }
                loadAU(s, d)
                text = "load \(s.title): \(s.component)"; keys = ["panel.\(s.key)"]
            }
        case "rescan": rescan(); text = "rescan the Audio Units"; keys = ["rescan"]
        default: text = "unknown command \(cmd)"
        }
        if !quiet { addLog(src, text) }
        if src == .fable { flashKeys(keys) }
        objectWillChange.send()
        postState(force: true)
    }

    func flashKeys(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        for k in keys { flash.insert(k) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in for k in keys { self?.flash.remove(k) } }
    }

    func addLog(_ src: Src, _ text: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        logN += 1
        log.insert(BenchLine(id: logN, time: f.string(from: Date()), src: src.rawValue, text: text), at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
    }

    // ---------------------------------------------------------------- the clock: playhead, meters, match, state
    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var lastMatch = 0.0
    private func tick() {
        if playing { clock.pos = currentPos() }
        orig.rmsDb = orig.measure(); clone.rmsDb = clone.measure()
        clock.rmsO = orig.rmsDb; clock.rmsC = clone.rmsDb
        let now = Date().timeIntervalSince1970
        if match && now - lastMatch > 0.5 { lastMatch = now; matchStep(full: false) }
        if now - lastPost > 0.5 { postState(force: false) }
    }

    private func matchStep(full: Bool) {
        let a = orig.rmsDb, b = clone.rmsDb
        guard a.isFinite, b.isFinite, a > -90, b > -90 else { return }
        let target = max(-24, min(24, a - b))
        clone.trimDb = full ? target : clone.trimDb + 0.3 * (target - clone.trimDb)
        applyMixer()
    }

    // ---------------------------------------------------------------- the state, for Fable (POST /bench/state)
    static func j(_ d: Double) -> Any {
        if d.isFinite { return (d * 1000).rounded() / 1000 }
        return NSNull()
    }

    func sideState(_ s: BenchSide) -> [String: Any] {
        var ps: [String: Any] = [:]
        for p in s.params {
            let id = p.identifier.isEmpty ? String(p.address) : p.identifier
            ps[id] = ["value": BenchController.j(Double(p.value)), "min": BenchController.j(Double(p.minValue)),
                      "max": BenchController.j(Double(p.maxValue)), "name": p.displayName, "address": NSNumber(value: p.address)]
        }
        return ["loaded": s.loaded, "loading": s.loading, "name": s.name, "version": s.version, "component": s.component,
                "latency_samples": Int((s.latencyS * sr).rounded()), "latency_s": BenchController.j(s.latencyS),
                "bypass": s.bypass, "delta": s.delta, "has_delta": s.deltaParam != nil,
                "gain_db": BenchController.j(s === clone ? clone.trimDb : 0), "rms_db": BenchController.j(s.rmsDb),
                "editor": s.editorView != nil, "editor_note": s.editorNote, "error": s.error, "params": ps]
    }

    func stateDict() -> [String: Any] {
        let pos = playing ? currentPos() : position
        var region: Any = NSNull()
        if let a = regionStart, let e = regionEnd { region = [BenchController.j(a), BenchController.j(e)] as [Any] }
        return ["open": isOpen, "playing": playing, "position_s": BenchController.j(pos), "duration_s": BenchController.j(duration),
                "region": region, "loop": loop, "listening": listening, "orig": sideState(orig), "clone": sideState(clone),
                "stems": ["vox": voxPath.isEmpty ? NSNull() as Any : voxPath as Any, "guitar": guitarPath.isEmpty ? NSNull() as Any : guitarPath as Any] as [String: Any],
                "solo": solo.map { $0 as Any } ?? NSNull() as Any, "mute": ["vox": muteV, "guitar": muteG], "master_db": BenchController.j(masterDb),
                "match": match, "match_db": BenchController.j(clone.trimDb), "link": link, "fable_now": fableNow,
                "engine_running": engine.isRunning, "engine_note": engineNote, "sample_rate": sr,
                "peaks": ["vox": BenchController.j(progV), "guitar": BenchController.j(progG)],
                "app_version": VERSION, "t": Date().timeIntervalSince1970]
    }

    func postState(force: Bool) {
        lastPost = Date().timeIntervalSince1970
        guard let d = desk, let u = URL(string: d.base + "/bench/state"),
              let body = try? JSONSerialization.data(withJSONObject: stateDict()) else { return }
        var r = URLRequest(url: u); r.httpMethod = "POST"; r.timeoutInterval = 3
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        URLSession.shared.dataTask(with: r) { _, _, _ in }.resume()
    }
}

func hms(_ s: Double) -> String {
    guard s.isFinite else { return "--:--" }
    let t = max(0, s)
    let m = Int(t) / 60, sec = t - Double(m * 60)
    return String(format: "%d:%04.1f", m, sec)
}

// ---------------------------------------------------------------- waveform peaks, streamed once, cached
enum Peaks {
    static var dir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/community.auroville.plugincloningdesk")
    }

    /// min/max pairs for `cols` columns (2*cols floats), from the cache or by streaming the file in chunks
    static func load(path: String, cols: Int, progress: @escaping (Double) -> Void) -> [Float]? {
        let fm = FileManager.default
        guard let at = try? fm.attributesOfItem(atPath: path) else { return nil }
        let size = (at[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = Int((at[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.filter { $0.isLetter || $0.isNumber }
        let cache = dir.appendingPathComponent("peaks_\(name)_\(size)_\(mtime).bin")
        if let d = try? Data(contentsOf: cache), d.count == cols * 2 * 4 {
            return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: path)) else { return nil }
        let len = f.length
        guard len > 0 else { return nil }
        let per = Double(len) / Double(cols)
        let cap: AVAudioFrameCount = 1 << 16
        guard let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: cap) else { return nil }
        var mins = [Float](repeating: 0, count: cols), maxs = [Float](repeating: 0, count: cols)
        var idx: Int64 = 0
        var lastP = -1.0
        while idx < len {
            do { try f.read(into: buf, frameCount: cap) } catch { break }
            let n = Int(buf.frameLength)
            if n == 0 { break }
            guard let data = buf.floatChannelData else { break }
            let ch = Int(buf.format.channelCount)
            var i = 0
            while i < n {
                let col = min(cols - 1, Int(Double(idx + Int64(i)) / per))
                let colEnd = Int64((Double(col + 1) * per).rounded(.up))
                let runEnd = col == cols - 1 ? n : max(i + 1, min(n, Int(colEnd - idx)))
                let cnt = vDSP_Length(runEnd - i)
                for c in 0..<ch {
                    var mx: Float = 0, mn: Float = 0
                    vDSP_maxv(data[c] + i, 1, &mx, cnt)
                    vDSP_minv(data[c] + i, 1, &mn, cnt)
                    if mx > maxs[col] { maxs[col] = mx }
                    if mn < mins[col] { mins[col] = mn }
                }
                i = runEnd
            }
            idx += Int64(n)
            let p = Double(idx) / Double(len)
            if p - lastP > 0.01 { lastP = p; progress(p) }
        }
        var out = [Float](repeating: 0, count: cols * 2)
        for c in 0..<cols { out[2 * c] = mins[c]; out[2 * c + 1] = maxs[c] }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let d = out.withUnsafeBufferPointer { Data(buffer: $0) }
        try? d.write(to: cache, options: .atomic)
        return out
    }
}

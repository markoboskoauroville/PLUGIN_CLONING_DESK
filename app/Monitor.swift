// Monitor.swift (v10): THE MONITOR, a listening output strip for Marko's ears only.
// Marko, 13.12.2026: "Please add to the bench an audio output mixer, just for previewing and listening. There is a sound in
// loop. It drives me crazy ... Copy my mixer we created already. This is mixer standard from now on, aam, and bring it there
// so I can choose an output device and also output volume, not affecting testing, only my hearing."
// The strip is copied from Application Audio Mixer (Mantra) (APP_AUDIO_MIXER_PRIVATE/app: App.swift Meter/Fader/FaderCap,
// Outputs.swift device list, the strip's layout and colours), not linked to it.
// Where it sits in the sound: AU inserts -> [RMS taps, LEVEL MATCH, delta, LINK] -> side gain -> MASTER (mainMixerNode)
// -> MONITOR (this node) -> the output device. Nothing measured is after the MASTER; the monitor is the very last stage, so
// its volume, mute and device never change a number the bench, the desk or Fable reads. It never touches the Mac's volume.
import SwiftUI
import AppKit
import AVFoundation
import CoreAudio

// ---------------------------------------------------------------- AAM's look (copied from App.swift of AAM v31)
struct AAMK {
    static let strip = Color(red: 0.155, green: 0.16, blue: 0.175)
    static let well = Color(red: 0.06, green: 0.065, blue: 0.07), dim = Color.white.opacity(0.55)
    static let tint = Color(red: 0.95, green: 0.62, blue: 0.15)           // AAM's orange
}

final class AAMLive: ObservableObject {
    @Published var v: Float
    init(_ v: Float) { self.v = v }
}
final class AAMLevels: ObservableObject {
    @Published var l: Float = 0
    @Published var r: Float = 0
}
struct AAMMeterPair: View {
    @ObservedObject var lv: AAMLevels
    var body: some View { HStack(spacing: 2) { AAMMeter(v: lv.l); AAMMeter(v: lv.r) } }
}
struct AAMLiveText: View {
    @ObservedObject var live: AAMLive
    let text: (Float) -> String
    var body: some View { Text(text(live.v)) }
}
/// one meter column: green, yellow from -12 dB, red from -3 dB; v = 0...1 over -60...0 dB
struct AAMMeter: View {
    let v: Float
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Rectangle().fill(AAMK.well)
                Rectangle().fill(LinearGradient(stops: [.init(color: .green, location: 0), .init(color: .green, location: 0.78), .init(color: .yellow, location: 0.82),
                                                        .init(color: .yellow, location: 0.94), .init(color: .red, location: 0.96)], startPoint: .bottom, endPoint: .top))
                    .mask(alignment: .bottom) { Rectangle().frame(height: g.size.height * CGFloat(max(0, min(1, v)))) }
            }
        }.frame(width: 7).clipShape(RoundedRectangle(cornerRadius: 2))
    }
}
/// AAM's fader: -60 (off) at the bottom, 0 dB at 80 % of the travel, +6 at the top; double click = home
struct AAMFader: View {
    @Binding var db: Float
    @State private var lastTap = Date.distantPast
    let tint: Color
    let live: AAMLive
    let home: Float
    init(db: Binding<Float>, tint: Color, live: AAMLive, home: Float) { _db = db; self.tint = tint; self.live = live; self.home = home }
    static func pos(_ db: Float) -> CGFloat { db >= 0 ? 0.8 + CGFloat(db) / 6 * 0.2 : max(0, 0.8 * CGFloat(1 + db / 60)) }
    static func val(_ p: CGFloat) -> Float { p >= 0.8 ? Float((p - 0.8) / 0.2 * 6) : Float(p / 0.8 - 1) * 60 }
    static let marks: [Float] = [6, 0, -10, -20, -40]
    var body: some View {
        GeometryReader { g in
            let h = g.size.height - 34
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 2).fill(AAMK.well).frame(width: 5).frame(maxHeight: .infinity).padding(.vertical, 17)
                ForEach(AAMFader.marks, id: \.self) { m in
                    HStack(spacing: 3) { Rectangle().fill(Color.white.opacity(m == 0 ? 0.6 : 0.25)).frame(width: 9, height: 1); Spacer() }
                        .offset(y: 17 + h * (1 - AAMFader.pos(m)))
                }
                AAMFaderCap(live: live, h: h, tint: tint)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { e in
                    let p = max(0, min(1, 1 - (e.location.y - 17) / max(1, h)))
                    db = max(-60, min(6, AAMFader.val(p)))
                }
                .onEnded { e in
                    guard abs(e.translation.height) < 3, abs(e.translation.width) < 3 else { return }
                    if Date().timeIntervalSince(lastTap) < 0.4 { db = home; lastTap = .distantPast } else { lastTap = Date() }
                })
        }
    }
}
struct AAMFaderCapShape: View {
    let tint: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.62)], startPoint: .top, endPoint: .bottom))
            .overlay(Rectangle().fill(tint).frame(height: 3))
            .frame(width: 30, height: 34).shadow(color: .black.opacity(0.6), radius: 2, y: 2)
    }
}
struct AAMFaderCap: View {
    @ObservedObject var live: AAMLive
    let h: CGFloat
    let tint: Color
    var body: some View {
        let p = max(0, min(1, AAMFader.pos(live.v)))
        return AAMFaderCapShape(tint: tint).offset(y: h * (1 - p))
    }
}

// ---------------------------------------------------------------- output devices (copied from AAM's Outputs.swift)
struct MonDev: Identifiable, Hashable { let id: AudioDeviceID; let uid: String; let name: String }

enum MonOuts {
    static func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func string(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
        var a = addr(sel); var v: Unmanaged<CFString>?; var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &v) == noErr, let s = v else { return "" }
        return s.takeRetainedValue() as String
    }
    /// every device that can play, sorted by name
    static func all() -> [MonDev] {
        var a = addr(kAudioHardwarePropertyDevices); var size: UInt32 = 0
        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sysObj, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sysObj, &a, 0, nil, &size, &ids) == noErr else { return [] }
        var out: [MonDev] = []
        for d in ids {
            var sa = addr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput); var ss: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(d, &sa, 0, nil, &ss) == noErr, ss > 0 else { continue }
            let uid = string(d, kAudioDevicePropertyDeviceUID), name = string(d, kAudioObjectPropertyName)
            if uid.isEmpty || uid.hasPrefix("mantra.appmixer.") { continue }
            out.append(MonDev(id: d, uid: uid, name: name.isEmpty ? uid : name))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    static func find(_ q: String, in list: [MonDev]) -> MonDev? {
        let l = q.lowercased()
        return list.first { $0.uid == q } ?? list.first { $0.name.lowercased() == l } ?? list.first { $0.name.lowercased().contains(l) }
    }
    static func defaultID() -> AudioDeviceID {
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice); var d = AudioDeviceID(0); var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &d)
        return d
    }
}

// ---------------------------------------------------------------- the monitor itself
final class Monitor: ObservableObject {
    static let shared = Monitor()
    /// the last stage before the speakers: mainMixerNode (MASTER) -> node -> outputNode
    let node = AVAudioMixerNode()
    let live: AAMLive
    let levels = AAMLevels()
    @Published var db: Float { didSet { if live.v != db { live.v = db } } }
    @Published var mute: Bool
    @Published var uid: String                     // "" = the Mac's default output
    @Published var devices: [MonDev] = []
    @Published var playingOn = ""                  // the device the bench plays to now
    @Published var fallback = false                // his chosen device is not connected: playing on the default
    private var peakL: Float = 0, peakR: Float = 0  // written by the tap (audio thread), read by tick()
    private let lock = NSLock()
    private var boundID = AudioDeviceID(0)
    weak var engine: AVAudioEngine?
    var onChange: (() -> Void)?                     // the bench re-routes (engine stop, device, start)

    init() {
        let d = UserDefaults.standard
        let v = d.object(forKey: "monitor.db") as? Double ?? -12        // start quiet: -12 dB when nothing is saved
        db = Float(v); live = AAMLive(Float(v))
        mute = d.bool(forKey: "monitor.mute")
        uid = d.string(forKey: "monitor.uid") ?? ""
        devices = MonOuts.all()
        var a = MonOuts.addr(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, DispatchQueue.main) { [weak self] _, _ in self?.devicesChanged() }
        var b = MonOuts.addr(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &b, DispatchQueue.main) { [weak self] _, _ in self?.devicesChanged() }
    }

    var gain: Float { mute ? 0 : dbToLin(Double(db)) }

    /// apply the volume and mute (the node's own output volume: nothing upstream sees it)
    func apply() { node.outputVolume = gain }

    func set(db v: Float) {
        db = max(-60, min(6, v.isFinite ? v : -12))
        UserDefaults.standard.set(Double(db), forKey: "monitor.db")
        apply()
    }
    func set(mute on: Bool) {
        mute = on
        UserDefaults.standard.set(on, forKey: "monitor.mute")
        apply()
    }
    /// "" = default; a uid of a device that is not there is kept (it is used again when it is plugged in)
    func choose(uid u: String) {
        uid = u
        if u.isEmpty { UserDefaults.standard.removeObject(forKey: "monitor.uid") } else { UserDefaults.standard.set(u, forKey: "monitor.uid") }
        onChange?()
    }

    /// the device the bench should play to now: his choice when connected, else the Mac's default
    func target() -> AudioDeviceID {
        if !uid.isEmpty, let d = devices.first(where: { $0.uid == uid }) { return d.id }
        return MonOuts.defaultID()
    }

    private func devicesChanged() {
        let l = MonOuts.all()
        if l != devices { devices = l }
        if target() != boundID { onChange?() }       // unplugged -> the default; plugged back -> his device again
    }

    /// set the output unit's device (the engine must be stopped); true when it is now bound to `id`
    @discardableResult
    func bind(_ e: AVAudioEngine) -> Bool {
        let want = target()
        guard want != 0, let au = e.outputNode.audioUnit else { return false }
        var id = want
        let st = AudioUnitSetProperty(au, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        if st == noErr { boundID = want }
        playingOn = MonOuts.string(want, kAudioObjectPropertyName)
        fallback = !uid.isEmpty && !devices.contains(where: { $0.uid == uid })
        return st == noErr
    }

    /// (re)wire MASTER -> MONITOR -> output at the output's own rate; the meter taps MASTER's output
    func wire(_ e: AVAudioEngine) {
        if node.engine == nil { e.attach(node) }
        let outRate = e.outputNode.outputFormat(forBus: 0).sampleRate
        let f = AVAudioFormat(standardFormatWithSampleRate: outRate > 0 ? outRate : 48000, channels: 2)
        e.disconnectNodeOutput(e.mainMixerNode)
        e.disconnectNodeOutput(node)
        e.connect(e.mainMixerNode, to: node, format: f)
        e.connect(node, to: e.outputNode, format: f)
        e.mainMixerNode.removeTap(onBus: 0)
        e.mainMixerNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buf, _ in self?.feed(buf) }
        apply()
    }

    private func feed(_ buf: AVAudioPCMBuffer) {
        guard let ch = buf.floatChannelData else { return }
        let n = Int(buf.frameLength), c = Int(buf.format.channelCount)
        var l: Float = 0, r: Float = 0
        for i in 0..<n { l = max(l, abs(ch[0][i])); r = max(r, abs(ch[c > 1 ? 1 : 0][i])) }
        lock.lock(); peakL = max(peakL, l); peakR = max(peakR, r); lock.unlock()
    }

    /// the meter: MASTER's output times the monitor gain = what reaches the speakers (15 times a second, from the bench clock)
    func tick() {
        lock.lock(); let l = peakL, r = peakR; peakL = 0; peakR = 0; lock.unlock()
        let g = gain
        func m(_ p: Float) -> Float { let x = p * g; return x <= 0.001 ? 0 : max(0, min(1, (20 * log10(x) + 60) / 60)) }
        let nl = max(m(l), levels.l * 0.8), nr = max(m(r), levels.r * 0.8)     // AAM's fall
        if abs(nl - levels.l) > 0.002 { levels.l = nl < 0.01 ? 0 : nl }
        if abs(nr - levels.r) > 0.002 { levels.r = nr < 0.01 ? 0 : nr }
    }

    var json: [String: Any] {
        ["db": Double((db * 10).rounded() / 10), "mute": mute, "gain": Double(gain), "device_uid": uid.isEmpty ? "default" : uid,
         "playing_on": playingOn, "fallback_to_default": fallback,
         "devices": devices.map { ["name": $0.name, "uid": $0.uid] },
         "meter": [Double(levels.l), Double(levels.r)],
         "note": "listening only: after MASTER, at the very end; never in what the bench measures; never the Mac's volume"]
    }
}

// ---------------------------------------------------------------- the strip (AAM's StripView / MasterStrip layout)
struct MonitorStrip: View {
    @ObservedObject var mo = Monitor.shared
    @ObservedObject var b: BenchController
    var body: some View {
        let tint = AAMK.tint
        VStack(spacing: 6) {
            Image(systemName: mo.mute ? "speaker.slash.fill" : "headphones").font(.system(size: 18)).frame(width: 30, height: 26)
                .foregroundStyle(mo.mute ? AAMK.dim : tint)
            AAMLiveText(live: mo.live) { [mute = mo.mute] v in mute ? "muted" : (v <= -59.5 ? "off" : String(format: "%+.1f dB", v)) }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .frame(width: 70, height: 20).background(AAMK.well, in: RoundedRectangle(cornerRadius: 3))
            Menu {
                Button { b.act(["cmd": "monitor", "do": "device", "value": "default"], .marko) } label: {
                    if mo.uid.isEmpty { Label("Default (the Mac's output)", systemImage: "checkmark") } else { Text("Default (the Mac's output)") }
                }
                Divider()
                ForEach(mo.devices) { d in
                    Button { b.act(["cmd": "monitor", "do": "device", "value": d.uid], .marko) } label: {
                        if d.uid == mo.uid { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
                    }
                }
            } label: {
                Text(mo.playingOn.isEmpty ? "Default" : mo.playingOn).font(.system(size: 9, weight: .medium)).lineLimit(1)
                    .foregroundStyle(mo.fallback ? Color.orange : Color.white)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 78, height: 14)
            .help(mo.fallback ? "Your device is not connected: the bench plays to the Mac's default until it is back." : "Where you hear the bench. Only for your ears.")
            HStack(spacing: 5) {
                AAMMeterPair(lv: mo.levels).padding(.vertical, 17)
                AAMFader(db: Binding(get: { mo.db }, set: { v in mo.set(db: v) }), tint: tint, live: mo.live, home: -12).frame(width: 40)
            }.frame(maxHeight: .infinity)
            Button { b.act(["cmd": "monitor", "do": "mute", "value": mo.mute ? "off" : "on"], .marko) } label: {
                Text("MONITOR").font(.system(size: 11, weight: .bold)).tracking(1)
                    .frame(width: 74, height: 30)
                    .background(mo.mute ? Color(white: 0.28) : tint.opacity(0.85), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(mo.mute ? Color(white: 0.55) : Color.black)
            }.buttonStyle(.plain)
            .help(mo.mute ? "MONITOR is muted: click to hear the bench again." : "Click to mute what you hear (the bench keeps playing and measuring).")
        }
        .padding(.vertical, 8).frame(width: 90)
        .background(AAMK.strip, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(tint.opacity(0.35), lineWidth: 1))
    }
}

/// the bottom of the right column: the strip and what it is
struct MonitorPanel: View {
    @ObservedObject var mo = Monitor.shared
    @ObservedObject var b: BenchController
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MonitorStrip(b: b)
            VStack(alignment: .leading, spacing: 6) {
                Text("MONITOR · for your ears only").font(.system(size: 13, weight: .heavy)).foregroundStyle(AAMK.tint)
                Text("Device, volume and mute of what you hear. It sits after MASTER, at the very end: the measurements, RMS, LEVEL MATCH, delta and the plots never see it. The Mac's own volume is never touched.")
                    .font(.system(size: 11)).foregroundStyle(AAMK.dim).fixedSize(horizontal: false, vertical: true)
                Text("Hearing on: \(mo.playingOn.isEmpty ? "default" : mo.playingOn)\(mo.fallback ? " (your device is unplugged)" : "")")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(mo.fallback ? Color.orange : Color.white).lineLimit(2)
                Text("Double click the fader: -12 dB. API: pcdesk bench monitor device|volume|mute|status").font(.system(size: 10)).foregroundStyle(AAMK.dim)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.10, green: 0.105, blue: 0.115))
    }
}

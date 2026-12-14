// Lessons.swift, kit lessons-window (MANTRA_MANIFEST/kits/lessons-window). ONE module for every audio app: copy this file
// unchanged into the app's Swift sources (one-module-everywhere.md); the app only calls Lessons.setup(...) and Lessons.open().
//
// Marko, 14.12.2026: "build the knowledge in our apps. In every app now, which we built the last three days regarding audio,
// make one window. [...] maximum one page. [...] summarize concepts from the books, not the actual page from the book [...]
// then use Speechify API to read me this. That's how I learn, a page by page, summary by summary."
//
// NEEDS kits/honeycomb/Honeycomb.swift in the app too (the soft honeycomb behind the page, Marko 14.12.2026).
//
// The cards are NEVER bundled into the app (they come from copyrighted books): the window reads them at runtime from the local
// private clone SOURCE_OF_TRUTH_BOOKS_PRIVATE (default ~/Developer/SOURCE_OF_TRUTH_BOOKS_PRIVATE, changeable in the window),
// music/lessons/INDEX.json [{app, order, title, path}] and music/lessons/<app-id>/NNN-<slug>.md (front matter: title, app,
// books, concepts, spoken; then the body; last line "Try it in the app: ..."). Opening the window runs git pull --ff-only.
// The voice is the house voice: `langsay --from "Lessons (<app>)" en "<text>"` (Speechify through MANTRA_VOICE :8837);
// no key and no TTS server in the app. The Voice Engine switch (~/.mantra/voice_engine_state) is respected: OFF = no sound.
// Read state: ~/Library/Application Support/<supportName>/lessons_read.json.
import AppKit
import SwiftUI

// ------------------------------------------------------------------ the house palette (MANTRA_MANIFEST modules/warm-palette.md)
/// Marko, 14.12.2026: "in general, you need to make everything in orange color, not blue. I want warm palettes to relax my
/// eyes." and "the background should be pure black, not gray ... The look of Worker is good. Sometimes a little bit of blue
/// here, and there to emphasize some things." The values are Workers (Mantra)'s (app/Style.swift), the page pure black.
/// Every app that copies this kit gets them: use Warm.* for its own colours too (one palette everywhere).
enum Warm {
    static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, opacity: a)
    }
    static func ns(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: a)
    }
    static let bg = hex(0x000000)          // the page: pure black
    static let surface = hex(0x1e1a16)     // cards, bars, panels on the black
    static let raised = hex(0x28221c)      // a button at rest, hover
    static let selected = hex(0x332b23)    // the chosen segment / row
    static let line = hex(0x3b3229)        // every hairline and border
    static let lineHover = hex(0x55483a)
    static let ink = hex(0xf3ecdf)         // text: warm off-white
    static let muted = hex(0xa5998a)       // secondary text, labels
    static let orange = hex(0xe9853b)      // PRIMARY accent: on-states, selection, focus, the main series (A, VOX)
    static let amber = hex(0xffb56b)       // light orange: links, section labels, "running", highlights
    static let rose = hex(0xf2a0a8)        // the soft SECOND accent (was the blue/violet pair): B, the second series (GUITAR)
    static let gold = hex(0xe6c25a)        // a third warm hue, for data series only
    static let ok = hex(0x8fd19e)          // green: ONLY good states
    static let bad = hex(0xff6f5b)         // red: ONLY bad states, errors, clipping
    static let blue = hex(0x7cc4ff)        // RARE emphasis only (a small chip, like SONNET in Workers); never an accent, never an area
    static let onAccent = hex(0x1a0f05)    // text on an orange / amber / rose fill
    static let nsBg = ns(0x000000)
}

// ------------------------------------------------------------------ the audio palette (MANTRA_MANIFEST modules/audio-design-language.md)
/// Marko, 14.12.2026: "Anything audio is skipping my rule about orange and black background things." and, sending a screenshot
/// of LiquidSonics Lustrous Plates Surround: "forget the blue this is a role model". Audio apps (mixers, plug-in desks and
/// hosts, music desks, macro boxes, this window inside them) take that look: charcoal panels, a pink-red accent for arcs, values
/// and meter bars, light-grey labels, soft pink-red glows at the panel edges, tall condensed capitals. NO blue.
/// Values from the rule (sampled from his screenshot); our own drawing, never its artwork or names.
enum Plates {
    static let bg = Warm.hex(0x151619)        // the page: charcoal (between #0f1014 and #1f2123), never pure black
    static let well = Warm.hex(0x0f1014)      // displays, meter wells, the rack
    static let panel = Warm.hex(0x1f2123)     // sections and cards
    static let section = Warm.hex(0x2c2d31)   // a raised section, the top bar
    static let raised = Warm.hex(0x2e3032)    // a button at rest, a knob cap
    static let line = Warm.hex(0x3a3c41)      // hairlines and borders
    static let text = Warm.hex(0xe6e6e8)      // off-white
    static let muted = Warm.hex(0x9a9ca0)     // labels (6.6 on bg)
    static let accent = Warm.hex(0xf73c69)    // THE accent, pink-red: arcs, on-states, values, the first series (A, VOX)
    static let accentLight = Warm.hex(0xff7a9a) // small accent text on raised surfaces, links
    static let bar = Warm.hex(0xcf3960)       // meter bars and fills
    static let accentDim = Warm.hex(0x5a2233) // an inactive arc, tab or bar
    static let second = Warm.hex(0xe9b44c)    // the second series (B, CLONE, GUITAR): gold, told apart from pink at a glance
    static let flash = Warm.hex(0xffffff)     // attention: a white ring (what Fable touches)
    static let amber = Warm.hex(0xf5b84a)     // a warning
    static let ok = Warm.hex(0x5fcf8a)
    static let bad = Warm.hex(0xff5a4a)
    static let onAccent = Warm.hex(0x14080c)  // text on a pink / gold / green fill
    static let nsBg = Warm.ns(0x151619)
    /// a panel's soft depth: charcoal from #1f2123 down to #0f1014
    static let panelGradient = LinearGradient(colors: [Warm.hex(0x1f2123), Warm.hex(0x0f1014)], startPoint: .top, endPoint: .bottom)
    /// the soft pink-red glow at a panel's lower edge (put it in .background after the gradient)
    static let glow = RadialGradient(colors: [Warm.hex(0xf73c69, 0.16), Warm.hex(0xf73c69, 0)], center: .bottom, startRadius: 0, endRadius: 420)
    /// titles and section names: normal width, medium or semibold, no wide tracking (Marko, 14.12.2026: "I don't like these tall
    /// letters. Please make proportional, a little bit more chubby letters."); the name stays for the call sites
    static func condensed(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight) }
}

// ------------------------------------------------------------------ the look: each app passes its own house colours
struct LessonsTheme {
    var bg = Warm.bg
    var panel = Warm.surface
    var line = Warm.line
    var text = Warm.ink
    var dim = Warm.muted
    var accent = Warm.orange
    var done = Warm.ok
    var warn = Warm.amber
    var raised = Warm.raised
    var onAccent = Warm.onAccent
    var link = Warm.amber
    /// the soft honeycomb's hairline tone behind the page (kits/honeycomb, modules/honeycomb-background.md): a light tone of
    /// the background's hue, never the accent
    var honey = Warm.ink

    /// the house warm palette (warm-palette.md): every app that is not an audio app
    static let warm = LessonsTheme()
    /// the audio look (audio-design-language.md, ROLE MODEL Lustrous Plates Surround): every audio app
    static let audio = LessonsTheme(bg: Plates.bg, panel: Plates.panel, line: Plates.line, text: Plates.text,
                                    dim: Plates.muted, accent: Plates.accent, done: Plates.ok, warn: Plates.amber,
                                    raised: Plates.raised, onAccent: Plates.onAccent, link: Plates.accentLight,
                                    honey: Plates.text)
    var nsBg: NSColor { NSColor(self.bg) }
}

// ------------------------------------------------------------------ the public face of the kit
enum Lessons {
    static var appId = ""
    static var appName = ""
    static var supportName = ""
    static var theme = LessonsTheme()
    static let openNotification = Notification.Name("org.mantra.lessons.open")
    private static var controller: LessonsWindowController?

    /// once, in applicationDidFinishLaunching. appId: plugin-cloning-desk, audio-plugin-host, mixing-desk, suno-groq-desk ...
    /// supportName: the folder under ~/Library/Application Support (usually the app's name).
    /// theme: `.audio` for an audio app (audio-design-language.md), `.warm` (the default) for every other app.
    static func setup(appId: String, appName: String, supportName: String, theme: LessonsTheme = LessonsTheme()) {
        self.appId = appId; self.appName = appName; self.supportName = supportName; self.theme = theme
        // `--lessons` on the command line opens the window at start; a distributed notification opens it from outside:
        //   python3 -c 'from Foundation import *; NSDistributedNotificationCenter.defaultCenter().postNotificationName_object_userInfo_deliverImmediately_("org.mantra.lessons.open", "<app-id>", None, True)'
        DistributedNotificationCenter.default().addObserver(forName: openNotification, object: appId, queue: .main) { _ in open() }
        if CommandLine.arguments.contains("--lessons") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { open() } }
    }

    /// a new look while the app runs (an audio app's SKIN switch, kits/audio-skins): the open window is redrawn in it
    static func setTheme(_ t: LessonsTheme) {
        theme = t
        controller?.applyTheme()
    }

    static func open() {
        if controller == nil { controller = LessonsWindowController() }
        controller?.show()
    }

    /// a menu item for the app's menu bar: Lessons ⌘L
    static func menuItem() -> NSMenuItem {
        let it = NSMenuItem(title: "Lessons", action: #selector(LessonsMenuTarget.openLessons(_:)), keyEquivalent: "l")
        it.target = LessonsMenuTarget.shared
        return it
    }
}

final class LessonsMenuTarget: NSObject {
    static let shared = LessonsMenuTarget()
    @objc func openLessons(_ s: Any?) { Lessons.open() }
}

// ------------------------------------------------------------------ one card
struct LessonCard: Identifiable, Equatable {
    let id: String            // the path relative to music/lessons (the read-state key)
    let order: Int
    var title: String
    var body: String
    var books: [String]
    var concepts: [String]
    var spoken: String
    var tryLine: String
}

enum LessonParser {
    /// front matter between the first two `---` lines: `key: value`, `key: [a, b]` or a list of `  - item` lines
    static func parse(_ text: String, id: String, order: Int, fallbackTitle: String) -> LessonCard {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var meta: [String: [String]] = [:]
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            var last = ""
            var item: [(String, String)] = []           // a list item that is a map: "- book: ..." + indented "chapter: ..."
            func closeItem() {
                guard !item.isEmpty, !last.isEmpty else { return }
                meta[last, default: []].append(mapLine(item)); item = []
            }
            for raw in lines[1..<end] {
                let t = raw.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") { continue }
                let indented = raw.hasPrefix(" ") || raw.hasPrefix("\t")
                if t.hasPrefix("- ") && !last.isEmpty {
                    closeItem()
                    let v = String(t.dropFirst(2))
                    if let kv = keyValue(v) { item = [kv] } else { meta[last, default: []].append(unquote(v)) }
                    continue
                }
                if indented && !item.isEmpty, let kv = keyValue(t) { item.append(kv); continue }
                closeItem()
                if !indented, let c = t.firstIndex(of: ":") {
                    let k = t[..<c].trimmingCharacters(in: .whitespaces).lowercased()
                    let v = t[t.index(after: c)...].trimmingCharacters(in: .whitespaces)
                    last = k
                    if v.isEmpty || v == "|" || v == ">" { meta[k] = []; continue }
                    meta[k] = v.hasPrefix("[") && v.hasSuffix("]") ? inlineList(v) : [unquote(v)]
                } else if !last.isEmpty {                       // a folded continuation line
                    var arr = meta[last] ?? []
                    if arr.isEmpty { arr = [t] } else { arr[arr.count - 1] += " " + t }
                    meta[last] = arr
                }
            }
            closeItem()
            lines = Array(lines[(end + 1)...])
        }
        var body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        var tryLine = ""
        if let r = body.range(of: "Try it in the app:", options: [.backwards, .caseInsensitive]) {
            let lineStart = body[..<r.lowerBound].lastIndex(of: "\n").map { body.index(after: $0) } ?? body.startIndex
            tryLine = body[lineStart...].trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "*_> "))
            body = String(body[..<lineStart]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // a first "# Title" line of the body repeats the title: the page shows the title once
        let title = meta["title"]?.first ?? fallbackTitle
        if let first = body.components(separatedBy: "\n").first, first.hasPrefix("# ") {
            body = body.components(separatedBy: "\n").dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let spokenField = (meta["spoken"] ?? []).joined(separator: " ")
        return LessonCard(id: id, order: order, title: title, body: body, books: meta["books"] ?? meta["book"] ?? meta["sources"] ?? [],
                          concepts: meta["concepts"] ?? [], spoken: spokenField, tryLine: tryLine)
    }

    static func keyValue(_ t: String) -> (String, String)? {
        guard let c = t.firstIndex(of: ":"), t[..<c].allSatisfy({ $0.isLetter || $0 == "_" }), !t[..<c].isEmpty else { return nil }
        return (String(t[..<c]).lowercased(), unquote(t[t.index(after: c)...].trimmingCharacters(in: .whitespaces)))
    }

    /// one source as one line: book · ch. chapter · section · pages
    static func mapLine(_ kv: [(String, String)]) -> String {
        var d: [String: String] = [:]
        for (k, v) in kv where !v.isEmpty { d[k] = v }
        var parts: [String] = []
        if let b = d["book"] ?? d["title"] ?? d["source"] { parts.append(b) }
        if let c = d["chapter"] { parts.append(c.lowercased().hasPrefix("ch") ? c : "ch. " + c) }
        if let s = d["section"] { parts.append(s) }
        if let p = d["pages"] ?? d["page"] { parts.append(p.lowercased().hasPrefix("p") ? p : "pp. " + p) }
        for (k, v) in kv where !["book", "title", "source", "chapter", "section", "pages", "page"].contains(k) && !v.isEmpty { parts.append(v) }
        return parts.joined(separator: " · ")
    }

    static func unquote(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.count >= 2, let f = t.first, let l = t.last, (f == "\"" && l == "\"") || (f == "'" && l == "'") {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }

    static func inlineList(_ v: String) -> [String] {
        if let d = v.data(using: .utf8), let a = try? JSONSerialization.jsonObject(with: d) as? [Any] {
            return a.map { "\($0)" }
        }
        return v.dropFirst().dropLast().components(separatedBy: ",").map { unquote($0) }.filter { !$0.isEmpty }
    }

    /// the page as plain sentences for the voice: no markdown signs, no links
    static func plain(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?m)^\s{0,3}#{1,6}\s*(.+)$"#, with: "$1.", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?m)^\s*[-*+]\s+"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?m)^\s*\d+\.\s+"#, with: "", options: .regularExpression)
        for ch in ["**", "__", "`", "*", "_", ">"] { t = t.replacingOccurrences(of: ch, with: "") }
        t = t.replacingOccurrences(of: #"\.\.(\s)"#, with: ".$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// ------------------------------------------------------------------ the store: cards, read state, pull, voice
final class LessonsStore: ObservableObject {
    @Published var cards: [LessonCard] = []
    @Published var index = 0
    @Published var read: Set<String> = []
    @Published var status = ""
    @Published var problem = ""
    @Published var pulling = false
    @Published var voiceOn = true
    @Published var speaking = false        // preparing or playing
    @Published var preparing = false
    @Published var repo: String

    private var proc: Process?
    private var readingId = ""
    private var sawPlaying = false             // the engine said "on" at least once for this reading
    private var handedAt = Date()              // when langsay handed the clips to the engine
    private var speakToken = 0
    private var timer: Timer?

    static let repoKey = "lessons.repo"
    static var defaultRepo: String {
        if let e = ProcessInfo.processInfo.environment["MANTRA_LESSONS_REPO"], !e.isEmpty { return e }
        return NSHomeDirectory() + "/Developer/SOURCE_OF_TRUTH_BOOKS_PRIVATE"
    }

    init() {
        repo = UserDefaults.standard.string(forKey: LessonsStore.repoKey) ?? LessonsStore.defaultRepo
        loadRead()
        reload()
        voiceOn = LessonsStore.voiceEngineOn()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.tick() }
    }

    var current: LessonCard? { cards.indices.contains(index) ? cards[index] : nil }
    var lessonsDir: String { repo + "/music/lessons" }

    // ------------------------------------------------ files
    var readFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Lessons.supportName.isEmpty ? Lessons.appName : Lessons.supportName)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("lessons_read.json")
    }

    private var lastId = ""
    func loadRead() {
        guard let d = try? Data(contentsOf: readFile), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        read = Set(j["read"] as? [String] ?? [])
        lastId = j["last"] as? String ?? ""
    }

    func saveRead() {
        let j: [String: Any] = ["app": Lessons.appId, "read": read.sorted(), "last": current?.id ?? lastId,
                                "updated": ISO8601DateFormatter().string(from: Date())]
        if let d = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: readFile, options: .atomic)
        }
    }

    func setRepo(_ path: String) {
        repo = path
        UserDefaults.standard.set(path, forKey: LessonsStore.repoKey)
        reload()
        pull()
    }

    func reload() {
        let fm = FileManager.default
        problem = ""
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: repo, isDirectory: &isDir), isDir.boolValue else {
            cards = []; problem = "The lessons folder is not on this Mac: \(repo). Clone SOURCE_OF_TRUTH_BOOKS_PRIVATE there, or choose its folder."
            return
        }
        var entries: [(order: Int, title: String, path: String)] = []
        if let d = fm.contents(atPath: lessonsDir + "/INDEX.json"),
           let any = try? JSONSerialization.jsonObject(with: d) {
            let list = (any as? [[String: Any]]) ?? ((any as? [String: Any])?["cards"] as? [[String: Any]]) ?? []
            for e in list where (e["app"] as? String) == Lessons.appId {
                guard let p = e["path"] as? String else { continue }
                let o = (e["order"] as? NSNumber)?.intValue ?? Int((e["order"] as? String) ?? "") ?? 9999
                entries.append((o, e["title"] as? String ?? "", p))
            }
        }
        if entries.isEmpty {        // no index yet: the app's own folder, in file-name order (NNN-slug.md)
            let dir = lessonsDir + "/" + Lessons.appId
            let files = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
            for (i, f) in files.enumerated() { entries.append((Int(f.prefix(3)) ?? i + 1, "", Lessons.appId + "/" + f)) }
        }
        entries.sort { $0.order == $1.order ? $0.path < $1.path : $0.order < $1.order }
        var out: [LessonCard] = []
        for e in entries {
            guard let full = resolve(e.path), let txt = try? String(contentsOfFile: full, encoding: .utf8) else { continue }
            let id = full.hasPrefix(lessonsDir + "/") ? String(full.dropFirst(lessonsDir.count + 1)) : e.path
            let fallback = e.title.isEmpty ? ((e.path as NSString).lastPathComponent as NSString).deletingPathExtension : e.title
            out.append(LessonParser.parse(txt, id: id, order: e.order, fallbackTitle: fallback))
        }
        let keep = current?.id ?? lastId
        cards = out
        if let i = out.firstIndex(where: { $0.id == keep }) { index = i }
        else if let i = out.firstIndex(where: { !read.contains($0.id) }) { index = i }
        else { index = 0 }
        if out.isEmpty {
            problem = "No lessons for this app yet. They come from \(lessonsDir)/\(Lessons.appId)/ (INDEX.json, app \"\(Lessons.appId)\")."
        }
    }

    private func resolve(_ p: String) -> String? {
        let fm = FileManager.default
        let tries = p.hasPrefix("/") ? [p] : [lessonsDir + "/" + p, repo + "/" + p, repo + "/music/" + p]
        return tries.first { fm.fileExists(atPath: $0) }
    }

    /// git pull --ff-only on the private clone, in the background; the cards reload when it ends
    func pull() {
        guard FileManager.default.fileExists(atPath: repo + "/.git"), !pulling else { return }
        pulling = true; status = "Updating the lessons (git pull)…"
        let repo = self.repo
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = ["-C", repo, "pull", "--ff-only", "-q"]
            var env = ProcessInfo.processInfo.environment
            env["GIT_TERMINAL_PROMPT"] = "0"
            p.environment = env
            let err = Pipe(); p.standardError = err; p.standardOutput = Pipe()
            var ok = false
            if (try? p.run()) != nil {
                let deadline = Date().addingTimeInterval(25)
                while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
                if p.isRunning { p.terminate() } else { ok = p.terminationStatus == 0 }
            }
            DispatchQueue.main.async {
                self.pulling = false
                self.status = ok ? "Lessons up to date." : "Could not update the lessons now (offline?): showing the copy on this Mac."
                self.reload()
            }
        }
    }

    // ------------------------------------------------ moving
    func go(_ i: Int) {
        guard cards.indices.contains(i) else { return }
        if i != index { stop() }
        index = i; saveRead()
    }
    func next() {
        if let c = current { read.insert(c.id) }
        if index + 1 < cards.count { go(index + 1) } else { saveRead() }
    }
    func previous() { if index > 0 { go(index - 1) } }
    func toggleRead(_ c: LessonCard) {
        if read.contains(c.id) { read.remove(c.id) } else { read.insert(c.id) }
        saveRead()
    }

    // ------------------------------------------------ the voice
    static func voiceEngineOn() -> Bool {
        let f = NSHomeDirectory() + "/.mantra/voice_engine_state"
        guard let s = try? String(contentsOfFile: f, encoding: .utf8) else { return true }    // missing = on
        return s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "off"
    }

    func spokenText(_ c: LessonCard) -> String {
        if c.spoken.count > 60 { return c.spoken }                    // the card's own listening version
        var t = LessonParser.plain(c.title) + ". " + LessonParser.plain(c.body)
        if !c.tryLine.isEmpty { t += " " + LessonParser.plain(c.tryLine) }
        return t
    }

    func readAloud() {
        voiceOn = LessonsStore.voiceEngineOn()
        guard voiceOn, let c = current, !speaking else { return }
        stopEngine()                                                  // a new reading replaces what plays
        speakToken += 1
        let token = speakToken
        speaking = true; preparing = true
        status = "Preparing the voice…"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // a login shell: the same PATH and python3 as Marko's Terminal; the text travels in the environment, never quoted
        p.arguments = ["-lc", "exec langsay --from \"$LESSONS_FROM\" en \"$LESSONS_TEXT\""]
        var env = ProcessInfo.processInfo.environment
        env["LESSONS_FROM"] = "Lessons (\(Lessons.appName))"
        env["LESSONS_TEXT"] = spokenText(c)
        p.environment = env
        p.standardOutput = Pipe(); p.standardError = Pipe()
        p.terminationHandler = { pr in
            DispatchQueue.main.async {
                guard token == self.speakToken else { return }
                self.preparing = false
                if pr.terminationStatus != 0 {
                    self.speaking = false
                    self.status = "The voice did not answer (langsay exit \(pr.terminationStatus))."
                } else {
                    self.status = "Reading “\(c.title)”."
                    self.readingId = c.id                         // ticked when the reading reaches its end (tick), not on Stop
                    self.sawPlaying = false; self.handedAt = Date()
                }
            }
        }
        do { try p.run(); proc = p } catch {
            speaking = false; preparing = false; status = "langsay could not start: \(error.localizedDescription)"
        }
    }

    func stop() {
        speakToken += 1
        readingId = ""
        if let p = proc, p.isRunning { LessonsStore.killTree(p.processIdentifier) }
        proc = nil
        if speaking { stopEngine(); status = "Stopped." }
        speaking = false; preparing = false
    }

    private func stopEngine() {
        var rq = URLRequest(url: URL(string: "http://127.0.0.1:8837/speak/stop")!)
        rq.httpMethod = "POST"; rq.httpBody = Data("{}".utf8); rq.timeoutInterval = 2
        rq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        URLSession.shared.dataTask(with: rq).resume()
    }

    /// langsay hands over to the voice door, which runs langsay again: stop the whole family, children first
    static func killTree(_ pid: Int32) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-P", String(pid)]
        let out = Pipe(); p.standardOutput = out
        if (try? p.run()) != nil {
            p.waitUntilExit()
            let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            for c in s.split(separator: "\n").compactMap({ Int32($0.trimmingCharacters(in: .whitespaces)) }) { killTree(c) }
        }
        kill(pid, SIGTERM)
    }

    /// every 1.5 s: the Voice Engine switch, and whether the engine still reads our card
    private func tick() {
        let on = LessonsStore.voiceEngineOn()
        if on != voiceOn { voiceOn = on; if !on { stop() } }
        guard speaking, !preparing else { return }
        var rq = URLRequest(url: URL(string: "http://127.0.0.1:8837/speaking")!)
        rq.timeoutInterval = 1.5
        let token = speakToken
        URLSession.shared.dataTask(with: rq) { d, _, _ in
            let j = d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let playing = (j?["on"] as? Bool) ?? false
            DispatchQueue.main.async {
                if playing { self.sawPlaying = true }
                if token == self.speakToken && !playing && self.speaking && !self.preparing
                    && (self.sawPlaying || Date().timeIntervalSince(self.handedAt) > 20) {
                    self.speaking = false; self.status = "Finished reading."
                    if !self.readingId.isEmpty { self.read.insert(self.readingId); self.readingId = ""; self.saveRead() }
                }
            }
        }.resume()
    }
}

// ------------------------------------------------------------------ the window
final class LessonsWindowController: NSObject, NSWindowDelegate {
    var window: NSWindow?
    let store = LessonsStore()

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Lessons"
            w.titleVisibility = .hidden                    // one title only: the page draws it (one-title-only.md)
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 480, height: 420)     // narrow works (14.12.2026): the list and the page take turns
            w.backgroundColor = Lessons.theme.nsBg         // the theme's page colour behind the page
            w.contentView = NSHostingView(rootView: LessonsView(store: store, theme: Lessons.theme))
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("MantraLessonsWindow")
            window = w
        }
        store.reload()
        store.pull()
        window?.makeKeyAndOrderFront(nil)
        hideSystemTitle()
        DispatchQueue.main.async { self.hideSystemTitle() }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applyTheme() {
        guard let w = window else { return }
        w.backgroundColor = Lessons.theme.nsBg
        w.contentView = NSHostingView(rootView: LessonsView(store: store, theme: Lessons.theme))
        hideSystemTitle()
    }

    func windowWillClose(_ n: Notification) { store.stop() }     // closing the page ends its reading; the app stays open

    /// one title only (one-title-only.md): titleVisibility = .hidden alone still lets macOS draw the title in a window that is
    /// not full screen (seen 14.12.2026 in Plugin Cloning Desk v13), so the title text field is hidden by hand, every time
    func hideSystemTitle() {
        guard let w = window else { return }
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        if let bar = w.standardWindowButton(.closeButton)?.superview {
            for v in bar.subviews { if let t = v as? NSTextField, t.stringValue == w.title { t.isHidden = true } }
        }
    }
    func windowDidBecomeKey(_ n: Notification) { hideSystemTitle() }
    func windowDidResignKey(_ n: Notification) { hideSystemTitle() }
    func windowDidResize(_ n: Notification) { hideSystemTitle() }
    func windowDidEnterFullScreen(_ n: Notification) { hideSystemTitle() }
    func windowDidExitFullScreen(_ n: Notification) { hideSystemTitle() }
}

struct LessonsView: View {
    @ObservedObject var store: LessonsStore
    let theme: LessonsTheme
    @State private var showList = false             // narrow window: the list and the page take turns

    /// Marko, 14.12.2026: "Please fix the narrow window of all these application tutorials." Below 760 points the list and
    /// the page take turns (the ☰ button), the buttons shorten, nothing is ever cut off. The window goes down to 480 x 420.
    static let wide: CGFloat = 760

    var body: some View {
        GeometryReader { g in
            let narrow = g.size.width < LessonsView.wide
            VStack(spacing: 0) {
                Color.clear.frame(height: 26)                          // the window's own buttons sit here
                header(narrow)
                Rectangle().fill(theme.line).frame(height: 1)
                HStack(spacing: 0) {
                    if !narrow {
                        list.frame(width: min(270, max(200, g.size.width * 0.28)))
                        Rectangle().fill(theme.line).frame(width: 1)
                        page(narrow)
                    } else if showList {
                        list.frame(maxWidth: .infinity)
                    } else {
                        page(narrow)
                    }
                }
                .frame(maxHeight: .infinity)
                Rectangle().fill(theme.line).frame(height: 1)
                controls
                footer
            }
        }
        .background(ZStack { theme.bg; Honeycomb(tint: theme.honey, strength: 0.05) })   // Marko, 14.12.2026: "Everywhere, beehives."
        .foregroundColor(theme.text)
        .tint(theme.accent)
    }

    func header(_ narrow: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if narrow {
                Button(action: { showList.toggle() }) {
                    Text(showList ? "Page" : "☰ List").font(.system(size: 12, weight: .bold))
                        .foregroundColor(showList ? theme.onAccent : theme.text)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(showList ? theme.accent : theme.raised))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(showList ? theme.accent : theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain).focusable(false).fixedSize()
                .help(showList ? "back to the page" : "the list of lessons")
            }
            Text("LESSONS").font(.system(size: 18, weight: .semibold)).tracking(0.5).fixedSize()   // proportional, tight (Marko 14.12.2026, audio-design-language.md "Titles")
            Text(Lessons.appName).font(.system(size: 13, weight: .semibold)).foregroundColor(theme.dim)
                .lineLimit(1).truncationMode(.tail).layoutPriority(-1)
            Spacer(minLength: 4)
            if !store.cards.isEmpty {
                Text("\(store.read.intersection(store.cards.map { $0.id }).count) of \(store.cards.count) read")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(theme.dim).fixedSize()
            }
        }
        .padding(.horizontal, narrow ? 14 : 20).padding(.bottom, 10)
    }

    var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(store.cards.enumerated()), id: \.element.id) { i, c in
                    let isRead = store.read.contains(c.id)
                    HStack(spacing: 8) {
                        Button(action: { store.toggleRead(c) }) {
                            Image(systemName: isRead ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14)).foregroundColor(isRead ? theme.done : theme.dim)
                        }.buttonStyle(.plain).focusable(false).help(isRead ? "read: click to mark it unread" : "not read yet: click to mark it read")
                        Text("\(i + 1).").font(.system(size: 12, design: .monospaced)).foregroundColor(i == store.index ? theme.accent : theme.dim)
                            .frame(width: 26, alignment: .trailing)
                        Text(c.title).font(.system(size: 13, weight: i == store.index ? .bold : .regular)).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 5).fill(i == store.index ? theme.accent.opacity(0.16) : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(i == store.index ? theme.accent.opacity(0.55) : Color.clear, lineWidth: 1))
                    .contentShape(Rectangle())
                    .onTapGesture { store.go(i); showList = false }
                }
            }
            .padding(8)
        }
        .background(theme.panel)
    }

    func page(_ narrow: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let c = store.current {
                    Text("Lesson \(store.index + 1) of \(store.cards.count)").font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .tracking(0.5).foregroundColor(theme.accent)
                    Text(c.title).font(.system(size: narrow ? 22 : 26, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    if !c.books.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "book.closed").foregroundColor(theme.dim)
                            Text(c.books.joined(separator: "\n")).font(.system(size: 12)).foregroundColor(theme.dim).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !c.concepts.isEmpty {
                        Text(c.concepts.joined(separator: "  ·  ")).font(.system(size: 12, weight: .semibold)).foregroundColor(theme.link)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Rectangle().fill(theme.line).frame(height: 1)
                    LessonBody(text: c.body, theme: theme)
                    if !c.tryLine.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "hand.point.right.fill").foregroundColor(theme.accent)
                            Text(lessonInline(c.tryLine)).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.accent.opacity(0.55)))
                    }
                } else {
                    Text(store.problem.isEmpty ? "Loading the lessons…" : store.problem)
                        .font(.system(size: 15)).foregroundColor(theme.dim).fixedSize(horizontal: false, vertical: true)
                    if !store.problem.isEmpty {
                        LessonButton(label: "Choose the lessons folder…", theme: theme) { chooseRepo() }
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, narrow ? 16 : 32).padding(.vertical, narrow ? 16 : 22)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    /// the buttons in full words when they fit, in short words when the window is narrow: never cut off
    var controls: some View {
        ViewThatFits(in: .horizontal) {
            controlRow(short: false, status: true)
            controlRow(short: false, status: false)
            controlRow(short: true, status: false)
        }
        .padding(.horizontal, 16).frame(height: 56)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.panel)
    }

    func controlRow(short: Bool, status: Bool) -> some View {
        HStack(spacing: short ? 6 : 10) {
            LessonButton(label: short ? "◀" : "◀  Previous", theme: theme, enabled: store.index > 0) { store.previous() }
            LessonButton(label: short ? "▶" : "Next  ▶", theme: theme, enabled: store.index + 1 < store.cards.count || (store.current.map { !store.read.contains($0.id) } ?? false)) { store.next() }
            Rectangle().fill(theme.line).frame(width: 1, height: 28).padding(.horizontal, short ? 2 : 6)
            if store.voiceOn {
                LessonButton(label: store.preparing ? "Preparing…" : (store.speaking ? "Reading…" : (short ? "Read" : "Read to me")), theme: theme,
                        on: store.speaking, enabled: store.current != nil && !store.speaking) { store.readAloud() }
                LessonButton(label: "Stop", theme: theme, enabled: store.speaking) { store.stop() }
            } else {
                Text(short ? "Voice Engine is off" : "Voice Engine is off: switch it on to listen").font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.warn).fixedSize()
            }
            if status {
                Spacer(minLength: 12)
                Text(store.status).font(.system(size: 12)).foregroundColor(theme.dim).lineLimit(1).fixedSize()
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    var footer: some View {
        HStack(spacing: 8) {
            Text("Source: \(store.repo)").font(.system(size: 10, design: .monospaced)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle)
                .layoutPriority(-1)
            Button("Change…") { chooseRepo() }.buttonStyle(.plain).font(.system(size: 10, weight: .semibold)).foregroundColor(theme.link)
                .focusable(false).fixedSize()
            Button(store.pulling ? "Updating…" : "Update") { store.pull() }.buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold)).foregroundColor(theme.link).disabled(store.pulling).focusable(false).fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).frame(height: 24)
        .background(theme.bg)
    }

    func chooseRepo() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.message = "Choose the folder SOURCE_OF_TRUTH_BOOKS_PRIVATE (the private clone with music/lessons)"
        p.directoryURL = URL(fileURLWithPath: store.repo).deletingLastPathComponent()
        if p.runModal() == .OK, let u = p.url { store.setRepo(u.path) }
    }
}

func lessonInline(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        ?? AttributedString(s)
}

/// the body as a readable page: paragraphs, `## headings`, `- bullets`, inline **bold** and *italic*
struct LessonBody: View {
    let text: String
    let theme: LessonsTheme

    var blocks: [(kind: Int, text: String)] {     // 0 paragraph, 1 heading, 2 bullet
        var out: [(kind: Int, text: String)] = []
        var para: [String] = []
        func flush() { if !para.isEmpty { out.append((0, para.joined(separator: " "))); para = [] } }
        for raw in text.components(separatedBy: "\n") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { flush(); continue }
            if t.hasPrefix("#") { flush(); out.append((1, t.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))); continue }
            if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("• ") { flush(); out.append((2, String(t.dropFirst(2)))); continue }
            para.append(t)
        }
        flush()
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b.kind {
                case 1:
                    Text(lessonInline(b.text)).font(.system(size: 17, weight: .bold)).padding(.top, 4)
                case 2:
                    HStack(alignment: .top, spacing: 8) {
                        Text("•").font(.system(size: 16)).foregroundColor(theme.accent)
                        Text(lessonInline(b.text)).font(.system(size: 16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    }
                default:
                    Text(lessonInline(b.text)).font(.system(size: 16)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }
}

struct LessonButton: View {
    let label: String
    let theme: LessonsTheme
    var on: Bool = false
    var enabled: Bool = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(on ? theme.onAccent : (enabled ? theme.text : theme.dim))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? theme.accent : theme.raised))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? theme.accent : theme.line, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)          // a stray Space (another program's key) never starts a reading: only a click does (14.12.2026)
        .disabled(!enabled)
    }
}

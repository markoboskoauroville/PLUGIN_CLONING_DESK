// Lessons.swift, kit lessons-window (MANTRA_MANIFEST/kits/lessons-window). ONE module for every audio app: copy this file
// unchanged into the app's Swift sources (one-module-everywhere.md); the app only calls Lessons.setup(...) and Lessons.open().
//
// Marko, 14.12.2026: "build the knowledge in our apps. In every app now, which we built the last three days regarding audio,
// make one window. [...] maximum one page. [...] summarize concepts from the books, not the actual page from the book [...]
// then use Speechify API to read me this. That's how I learn, a page by page, summary by summary."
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

// ------------------------------------------------------------------ the look: each app passes its own house colours
struct LessonsTheme {
    var bg = Color(red: 0.06, green: 0.065, blue: 0.075)
    var panel = Color(red: 0.09, green: 0.10, blue: 0.115)
    var line = Color.white.opacity(0.12)
    var text = Color.white.opacity(0.90)
    var dim = Color.white.opacity(0.48)
    var accent = Color(red: 0.25, green: 0.72, blue: 1.0)
    var done = Color(red: 0.35, green: 0.85, blue: 0.45)
    var warn = Color(red: 0.98, green: 0.74, blue: 0.25)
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
    static func setup(appId: String, appName: String, supportName: String, theme: LessonsTheme = LessonsTheme()) {
        self.appId = appId; self.appName = appName; self.supportName = supportName; self.theme = theme
        // `--lessons` on the command line opens the window at start; a distributed notification opens it from outside:
        //   python3 -c 'from Foundation import *; NSDistributedNotificationCenter.defaultCenter().postNotificationName_object_userInfo_deliverImmediately_("org.mantra.lessons.open", "<app-id>", None, True)'
        DistributedNotificationCenter.default().addObserver(forName: openNotification, object: appId, queue: .main) { _ in open() }
        if CommandLine.arguments.contains("--lessons") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { open() } }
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
            w.minSize = NSSize(width: 760, height: 520)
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

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 26)                          // the window's own buttons sit here
            header
            Rectangle().fill(theme.line).frame(height: 1)
            HStack(spacing: 0) {
                list.frame(width: 270)
                Rectangle().fill(theme.line).frame(width: 1)
                page
            }
            Rectangle().fill(theme.line).frame(height: 1)
            controls
            footer
        }
        .background(theme.bg)
        .foregroundColor(theme.text)
    }

    var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Lessons").font(.system(size: 22, weight: .bold))
            Text(Lessons.appName).font(.system(size: 13, weight: .semibold)).foregroundColor(theme.dim)
            Spacer()
            if !store.cards.isEmpty {
                Text("\(store.read.intersection(store.cards.map { $0.id }).count) of \(store.cards.count) read")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(theme.dim)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 10)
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
                        Text("\(i + 1).").font(.system(size: 12, design: .monospaced)).foregroundColor(theme.dim).frame(width: 26, alignment: .trailing)
                        Text(c.title).font(.system(size: 13, weight: i == store.index ? .bold : .regular)).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 5).fill(i == store.index ? theme.accent.opacity(0.18) : Color.clear))
                    .contentShape(Rectangle())
                    .onTapGesture { store.go(i) }
                }
            }
            .padding(8)
        }
        .background(theme.panel)
    }

    var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let c = store.current {
                    Text("Lesson \(store.index + 1) of \(store.cards.count)").font(.system(size: 11, weight: .semibold)).foregroundColor(theme.dim)
                    Text(c.title).font(.system(size: 26, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    if !c.books.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "book.closed").foregroundColor(theme.dim)
                            Text(c.books.joined(separator: "\n")).font(.system(size: 12)).foregroundColor(theme.dim).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !c.concepts.isEmpty {
                        Text(c.concepts.joined(separator: "  ·  ")).font(.system(size: 12, weight: .semibold)).foregroundColor(theme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Rectangle().fill(theme.line).frame(height: 1)
                    LessonBody(text: c.body, theme: theme)
                    if !c.tryLine.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "hand.point.right.fill").foregroundColor(theme.warn)
                            Text(lessonInline(c.tryLine)).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.warn.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.warn.opacity(0.45)))
                    }
                } else {
                    Text(store.problem.isEmpty ? "Loading the lessons…" : store.problem)
                        .font(.system(size: 15)).foregroundColor(theme.dim).fixedSize(horizontal: false, vertical: true)
                    if !store.problem.isEmpty {
                        Button("Choose the lessons folder…") { chooseRepo() }
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 32).padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    var controls: some View {
        HStack(spacing: 10) {
            LessonButton(label: "◀  Previous", theme: theme, enabled: store.index > 0) { store.previous() }
            LessonButton(label: "Next  ▶", theme: theme, enabled: store.index + 1 < store.cards.count || (store.current.map { !store.read.contains($0.id) } ?? false)) { store.next() }
            Rectangle().fill(theme.line).frame(width: 1, height: 28).padding(.horizontal, 6)
            if store.voiceOn {
                LessonButton(label: store.preparing ? "Preparing…" : (store.speaking ? "Reading…" : "Read to me"), theme: theme,
                        on: store.speaking, enabled: store.current != nil && !store.speaking) { store.readAloud() }
                LessonButton(label: "Stop", theme: theme, enabled: store.speaking) { store.stop() }
            } else {
                Text("Voice Engine is off: switch it on to listen").font(.system(size: 13, weight: .semibold)).foregroundColor(theme.warn)
            }
            Spacer()
            Text(store.status).font(.system(size: 12)).foregroundColor(theme.dim).lineLimit(1)
        }
        .padding(.horizontal, 16).frame(height: 56)
        .background(theme.panel)
    }

    var footer: some View {
        HStack(spacing: 8) {
            Text("Source: \(store.repo)").font(.system(size: 10, design: .monospaced)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle)
            Button("Change…") { chooseRepo() }.buttonStyle(.plain).font(.system(size: 10, weight: .semibold)).foregroundColor(theme.accent)
            Button(store.pulling ? "Updating…" : "Update") { store.pull() }.buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold)).foregroundColor(theme.accent).disabled(store.pulling)
            Spacer()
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
                .foregroundColor(on ? Color.black : (enabled ? theme.text : theme.dim))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? theme.accent : Color.white.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? theme.accent : theme.line, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)          // a stray Space (another program's key) never starts a reading: only a click does (14.12.2026)
        .disabled(!enabled)
    }
}

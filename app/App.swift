// Plugin Cloning Desk (Mantra): the window where Marko watches a plugin being measured. Marko, 13.12.2026: "I can open
// the Desk, and I can see visual UI. The plugin is there. I can see which test you are running. I see the status line,
// and I see estimated time of finishing the tests. All other data about the process of cloning needs to be available."
// It talks ONLY to the Python desk service (pcdesk, 127.0.0.1:8970): the live event stream, the plugin on the desk, the
// batteries, the run. Python does the work. Opening this app starts the service when it is down; nothing at login.
// Command line: --shot <png>  draws the window off screen with demo data (no service needed) and exits.
import AppKit
import SwiftUI
import AVFoundation

let VERSION = 16
let APP_NAME = "Plugin Cloning Desk (Mantra)"

@main
struct Main {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--shot"), i + 1 < args.count {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            let ok = Shot.render(to: args[i + 1])
            print(ok ? "shot \(args[i + 1])" : "shot failed")
            exit(ok ? 0 : 1)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let model = DeskModel()

    func applicationDidFinishLaunching(_ n: Notification) {
        // v7, Marko 13.12.2026: "I am confused why I have two plugin Cloning Desk, open. I need only one."
        // One instance: a second launch brings the first forward and quits. One window: the bench, with the desk as a tab.
        let me = ProcessInfo.processInfo.processIdentifier
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != me }) {
            other.activate(options: [.activateAllWindows])
            if CommandLine.arguments.contains("--lessons") {      // v13: the running copy opens its Lessons window
                DistributedNotificationCenter.default().postNotificationName(Lessons.openNotification, object: "plugin-cloning-desk",
                                                                             userInfo: nil, deliverImmediately: true)
            }
            exit(0)
        }
        _ = BenchController.launchedAt
        // v13 (Marko, 14.12.2026): the Lessons window, kit MANTRA_MANIFEST/kits/lessons-window; the cards stay in the private
        // clone SOURCE_OF_TRUTH_BOOKS_PRIVATE and are read at runtime, never bundled.
        Lessons.setup(appId: "plugin-cloning-desk", appName: APP_NAME, supportName: APP_NAME,
                      theme: LessonsTheme(bg: C.bg, panel: C.panel, line: C.line, text: C.text, dim: C.dim, accent: C.accent,
                                          done: C.green, warn: C.amber))
        BenchController.shared.desk = model
        ScreenMenu.shared.install()
        BenchController.shared.open()
        window = BenchController.shared.window
        enforceOneTitle()
        DispatchQueue.main.async { self.enforceOneTitle() }
        model.start()
        Updater.checkAtStart()
    }

    /// one title only (MANTRA_MANIFEST modules/one-title-only.md): the system title is never drawn
    func enforceOneTitle() {
        guard let w = window else { return }
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        if let bar = w.standardWindowButton(.closeButton)?.superview {
            for v in bar.subviews { if let t = v as? NSTextField, t.stringValue == w.title { t.isHidden = true } }
        }
    }

    func windowDidBecomeKey(_ n: Notification) { enforceOneTitle() }
    func windowDidResignKey(_ n: Notification) { enforceOneTitle() }
    func windowDidResize(_ n: Notification) { enforceOneTitle() }
    func windowDidEnterFullScreen(_ n: Notification) { enforceOneTitle() }
    func windowDidExitFullScreen(_ n: Notification) { enforceOneTitle() }
    func windowWillClose(_ n: Notification) { DispatchQueue.main.async { NSApp.terminate(nil) } }   // the X quits the app
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

enum Shot {
    static func render(to path: String) -> Bool {
        let m = DeskModel()
        m.demo()
        let view = DeskView(model: m).frame(width: 1320, height: 860)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1320, height: 860)
        let w = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1320, height: 860), styleMask: [.borderless],
                         backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.contentView = host
        w.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}

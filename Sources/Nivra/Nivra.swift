import SwiftUI

@main
struct NivraMain: App {
    init() { Migration.run() }

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var engine = Engine.shared

    var body: some Scene {
        MenuBarExtra("Nivra", systemImage: "water.waves") {
            MenuView().environmentObject(engine)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The main window and the large previews are plain AppKit windows so they open from anywhere:
/// the menu, launching the app from Applications, or clicking the app while it runs.
/// The Dock icon shows while a window is open and goes away when the last one is closed;
/// the menu bar icon stays until you choose Quit.
@MainActor
final class AppWindows {
    static let shared = AppWindows()
    private var windows: [String: NSWindow] = [:]

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] note in
            let closing = note.object as? NSWindow
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                Task { @MainActor in
                    if let closing { self?.release(closing) }
                    self?.updateDockIcon()
                }
            }
        }
    }

    func showMain(_ page: Page? = nil) {
        if let page { Navigation.shared.page = page }
        present("main", title: "Nivra", size: NSSize(width: 1120, height: 740),
                minSize: NSSize(width: 980, height: 640)) {
            MainView().environmentObject(Engine.shared)
        }
    }

    func showSettings() { showMain(.settings) }
    func showLibrary() { showMain(.library) }

    /// Large previews open on top of the main window and slide back when closed.
    func showRemote(_ item: Wallhaven.Item) {
        showMain()
        Navigation.shared.expand(.remote(item))
    }

    func showLocal(_ entry: LibraryEntry) {
        showMain()
        Navigation.shared.expand(.local(entry.id))
    }

    private func makeController<V: View>(_ view: V) -> NSHostingController<V> {
        let controller = NSHostingController(rootView: view)
        // The window decides its own size. Without this, content that changes size while it
        // is laid out makes AppKit loop and crash.
        controller.sizingOptions = []
        return controller
    }

    private func present<V: View>(_ id: String, title: String, size: NSSize,
                                  minSize: NSSize = NSSize(width: 640, height: 420),
                                  replace: Bool = false, @ViewBuilder content: () -> V) {
        if replace, let window = windows[id] {
            window.contentViewController = makeController(content())
            window.title = title
        }
        if windows[id] == nil {
            let window = NSWindow(contentViewController: makeController(content()))
            window.title = title
            if id == "preview" { window.contentAspectRatio = NSSize(width: 16, height: 9) }
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = Theme.nsBackground
            window.setContentSize(size)
            window.contentMinSize = minSize
            window.isReleasedWhenClosed = false
            window.center()
            windows[id] = window
        }
        NSApp.setActivationPolicy(.regular)       // Dock icon appears
        NSApp.activate(ignoringOtherApps: true)
        windows[id]?.makeKeyAndOrderFront(nil)
    }

    /// A closed window gives up its whole view tree, so nothing keeps drawing or holding pictures
    /// while Nivra sits in the menu bar. It is rebuilt the next time you open it.
    private func release(_ window: NSWindow) {
        guard let id = windows.first(where: { $0.value === window })?.key else { return }
        windows[id] = nil
        window.contentViewController = nil
        if windows.isEmpty {
            // Nothing is on screen: give back the memory pictures were using.
            Thumbnails.clear()
            Task { await RemoteImageStore.shared.clear() }
        }
    }

    private func updateDockIcon() {
        let anyOpen = windows.values.contains { $0.isVisible || $0.isMiniaturized }
        if !anyOpen { NSApp.setActivationPolicy(.accessory) }   // back to menu bar only
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Only one Nivra at a time: the newest one wins, older copies
        // (for example one started with `swift run`) are asked to quit.
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications
        where app.processIdentifier != me && app.executableURL?.lastPathComponent == "Nivra" {
            app.terminate()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            Engine.shared.start()
            Household.shared.start()
            PhoneLink.shared.start()
            LocalShare.shared.apply()
            AIStudio.shared.start()
            StatusDrop.install()
            Updater.shared.start()
            // Opened by hand: show the app. Started by "Open at login": stay quiet in the menu bar.
            let startedAtLogin = LaunchAtLogin.isEnabled && ProcessInfo.processInfo.systemUptime < 300
            if !startedAtLogin { AppWindows.shared.showMain(.now) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Store.flushAll()
    }

    // Closing windows must not quit the app; only Quit in the menu does.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Clicking Nivra in Applications while it is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in AppWindows.shared.showMain() }
        return true
    }
}

import AppKit
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--screenshots"), CommandLine.arguments.count > index + 1 {
            let folder = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
            app.setActivationPolicy(.accessory)
            Task { await Screenshots.run(into: folder) }
            app.run()
        }
        if let index = CommandLine.arguments.firstIndex(of: "--self-test"), CommandLine.arguments.count > index + 1 {
            let folder = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
            app.setActivationPolicy(.accessory)
            Task { await SelfTest.run(into: folder) }
            app.run()
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private(set) var model: AppModel!
    private(set) var panel: PanelController!
    private var hotKey: HotKey!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var registeredShortcut: String?
    private var pendingURLs: [URL] = []
    private var lastToggle = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            model = AppModel(store: try SettingsStore(paths: .standard))
        } catch {
            let alert = NSAlert()
            alert.messageText = "\(Branding.name) can't use its settings folder"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return NSApp.terminate(nil)
        }
        panel = PanelController(model: model)
        hotKey = HotKey { [weak self] in self?.toggle() }
        model.openSettings = { [weak self] in self?.showSettings() }
        model.hidePanel = { [weak self] in self?.panel.hide() }
        model.settingsChanged = { [weak self] in self?.registerShortcut() }
        model.pauseShortcut = { [weak self] pause in
            if pause { self?.hotKey.unregister() } else { self?.registerShortcut(force: true) }
        }
        NSApp.mainMenu = makeMainMenu()
        makeStatusItem()
        registerShortcut()
        if !model.state.setupFinished { showSetup() }
        let urls = pendingURLs
        pendingURLs = []
        urls.forEach(open)
    }

    func applicationWillTerminate(_ notification: Notification) { RunningProcess.stopAll() }

    /// Opening the app again from Finder shows the prompt.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { show() }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if model == nil { pendingURLs += urls } else { urls.forEach(open) }
    }

    /// Any app or web page can open these links, so none of them sends anything.
    private func open(_ url: URL) {
        guard url.scheme?.lowercased() == Branding.urlScheme else { return }
        switch url.host()?.lowercased() {
        case "toggle", nil: toggle()
        case "show": show()
        case "hide": panel.hide()
        case "settings": showSettings()
        case "ask":
            let prompt = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "prompt" }?.value
            show()
            if let prompt, setupWindow == nil { model.draft = String(prompt.prefix(20_000)) }
        default: break
        }
    }

    private func toggle() {
        // A held key can repeat.
        guard Date().timeIntervalSince(lastToggle) > 0.25 else { return }
        lastToggle = Date()
        if let setupWindow { return bringForward(setupWindow) }
        panel.toggle()
    }

    @objc private func show() {
        if let setupWindow { return bringForward(setupWindow) }
        panel.show()
    }

    private func registerShortcut(force: Bool = false) {
        guard force || registeredShortcut != model.settings.shortcut else { return }
        registeredShortcut = model.settings.shortcut
        model.shortcutProblem = hotKey.register(model.settings.shortcut)
    }

    // MARK: Windows

    private func bringForward(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    @objc func showSettings() {
        panel.hide()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "\(Branding.name) Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 800, height: 600))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        model.checkReadiness()
        bringForward(settingsWindow!)
    }

    @objc private func showSetup() {
        if setupWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: model) { [weak self] in self?.finishSetup() }))
            window.title = "Welcome to \(Branding.name)"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            setupWindow = window
        }
        bringForward(setupWindow!)
    }

    private func finishSetup() {
        model.store.updateState { $0.setupFinished = true }
        setupWindow?.close()
        panel.show()
    }

    // MARK: Menus

    private func makeStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let path = NSBezierPath()
            path.lineWidth = 1.4
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.move(to: NSPoint(x: 9, y: 15)); path.line(to: NSPoint(x: 13.6, y: 4)); path.line(to: NSPoint(x: 4.4, y: 4)); path.close()
            path.move(to: NSPoint(x: 1, y: 8)); path.line(to: NSPoint(x: 5.8, y: 9))
            for y in [5.5, 8.5, 11.5] { path.move(to: NSPoint(x: 12.2, y: 9)); path.line(to: NSPoint(x: 17, y: y)) }
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = Branding.name
        statusItem.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ key: String = "") {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        }
        if let problem = model.shortcutProblem { add("⚠️ \(problem)", #selector(showSettings)) }
        if model.settingsProblem != nil { add("⚠️ The settings file has a mistake", #selector(showSettings)) }
        let symbols = (try? Shortcut(parsing: model.settings.shortcut).symbols).map { "  \($0)" } ?? ""
        add("Ask Everyone\(symbols)", #selector(show))
        add("New Chat", #selector(newChat))
        add("History", #selector(showHistory))
        menu.addItem(.separator())
        add("Settings…", #selector(showSettings), ",")
        add("Set Up Again…", #selector(showSetup))
        menu.addItem(.separator())
        add("Quit \(Branding.name)", #selector(NSApplication.terminate(_:)), "q")
    }

    @objc private func newChat() { model.newChat(); show() }
    @objc private func showHistory() { show(); if setupWindow == nil { model.showHistory() } }

    /// Never visible for a menu bar app, but it is what makes ⌘C, ⌘V and ⌘Z work.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit \(Branding.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        for menu in [appMenu, edit, window] { main.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu }
        return main
    }
}

extension AppDelegate: NSWindowDelegate {
    /// Closing the setup window counts as finishing it. It can be opened again from the menu.
    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === setupWindow else { return }
        setupWindow = nil
        model.store.updateState { $0.setupFinished = true }
    }
}

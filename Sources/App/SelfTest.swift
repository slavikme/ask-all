#if DEBUG
import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import SwiftUI

/// Opens the real panel for a few seconds and operates it with keyboard and mouse events: `AskAll --self-test <folder>`.
/// Uses made-up providers and refuses to run on the user's own settings.
@MainActor
enum SelfTest {
    private static var failures = 0

    static func run(into folder: URL) async -> Never {
        guard ProcessInfo.processInfo.environment["ASKALL_HOME"] != nil else {
            print("Set ASKALL_HOME to a temporary folder first.")
            exit(2)
        }
        do { try await test(folder) } catch { check("finished without an error: \(error)", false) }
        RunningProcess.stopAll()
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ name: String, _ passed: Bool) {
        print("\(passed ? "PASS" : "FAIL")  \(name)")
        if !passed { failures += 1 }
    }

    private static func wait(_ seconds: Double = 4, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return condition()
    }

    private static func test(_ folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = try SettingsStore(paths: .standard)
        func fake(_ id: String, _ script: String) -> ProviderConfig {
            ProviderConfig(id: id, name: id.capitalized, kind: .command, enabled: true, color: "#5B6CFF", executable: "/bin/sh", arguments: ["-c", script])
        }
        try store.update { settings in
            // Wide enough to overflow any display.
            settings.cardWidth = 800
            settings.providers = [fake("slow", "cat >/dev/null; for w in one two three; do printf \"$w \"; sleep 0.25; done"),
                                  fake("broken", "echo 'it broke' >&2; exit 3"), fake("echo", "cat"), fake("four", "cat"), fake("five", "cat"), fake("six", "cat")]
        }
        store.settings.providers.forEach(store.approve)
        let model = AppModel(store: store)
        let controller = PanelController(model: model)
        let panel = controller.panel
        var openedSettings = false
        model.openSettings = { openedSettings = true }
        model.isPinned = true

        // Shortcut
        var presses = 0
        let first = HotKey { presses += 1 }, second = HotKey { presses += 1 }
        check("a shortcut macOS uses is refused", first.register("cmd+space")?.contains("macOS") == true)
        check("a free shortcut can be registered", first.register("ctrl+opt+shift+cmd+f19") == nil)
        check("a shortcut that is taken is refused", second.register("ctrl+opt+shift+cmd+f19")?.contains("another app") == true)
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeNone), &event)
        SendEventToEventTarget(event, GetApplicationEventTarget())
        check("the shortcut's event reaches the app", presses == 1)
        first.unregister()

        // Opening and typing
        let backdrop = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        backdrop.contentView = NSHostingView(rootView: Stripes())
        let frontApp = NSWorkspace.shared.frontmostApplication
        controller.show()
        check("the panel opens with the keyboard", await wait { panel.isVisible && panel.isKeyWindow && panel.firstResponder is PromptTextView })
        check("the app in front stays in front", NSWorkspace.shared.frontmostApplication == frontApp)
        backdrop.setFrame(panel.frame.insetBy(dx: -40, dy: -40), display: true)
        backdrop.order(.below, relativeTo: panel.windowNumber)
        let compact = panel.frame
        type("hi", panel)
        check("typing goes into the prompt", await wait { model.draft == "hi" })
        try? await Task.sleep(for: .milliseconds(400))
        try await capture([backdrop, panel], backdrop.frame, folder.appendingPathComponent("live-prompt.png"))
        backdrop.orderOut(nil)
        key(36, "\r", [.shift], panel)
        type("all", panel)
        check("Shift-Return adds a line and the bar grows", await wait { model.draft == "hi\nall" && panel.frame.height > compact.height + 10 })
        if model.draft != "hi\nall" { print("      The prompt holds \(model.draft.debugDescription). Typing on the Mac during the test ends up here.") }
        check("its top edge stays in place", abs(panel.frame.maxY - compact.maxY) < 1)

        // Sending
        key(36, "\r", [], panel)
        check("Return asks everyone", await wait { model.threads.count == 6 && model.isBusy && model.draft.isEmpty })
        check("the window grows around the prompt bar", await wait { panel.frame.height > 400 && abs(panel.frame.maxY - compact.maxY) < 1 && abs(panel.frame.midX - compact.midX) < 1 })
        check("text shows before the answer is complete", await wait { model.threads[0].isRunning && model.threads[0].messages.last?.text.contains("one") == true })
        check("one failure doesn't stop the others", await wait {
            !model.isBusy && model.threads[1].failure != nil && model.threads[0].lastAnswer?.text.contains("three") == true && model.threads[2].lastAnswer?.text.contains("hi\nall") == true
        })

        // Moving the row
        try? await Task.sleep(for: .milliseconds(500))
        let scrolls = all(NSScrollView.self, in: panel.contentView!)
        if let row = scrolls.first(where: { ($0.documentView?.frame.width ?? 0) > $0.contentView.bounds.width + 200 && $0.frame.height > 300 }) {
            let start = row.contentView.bounds.origin.x
            let header = row.convert(NSPoint(x: row.bounds.midX, y: row.isFlipped ? 36 : row.bounds.maxY - 36), to: nil)
            for (kind, x) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, -20), (.leftMouseDragged, -120), (.leftMouseDragged, -250), (.leftMouseUp, -250)] {
                if let event = NSEvent.mouseEvent(with: kind, location: NSPoint(x: header.x + x, y: header.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.sendEvent(event) }
                try? await Task.sleep(for: .milliseconds(40))
            }
            print("      The row moved from \(start) to \(row.contentView.bounds.origin.x)")
            check("dragging a card moves the row", await wait { row.contentView.bounds.origin.x > start + 150 })
            key(18, "1", [.command], panel)
            check("⌘1 returns to the first card", await wait { row.contentView.bounds.origin.x < 20 })
        } else { check("the row of cards can scroll", false) }

        // Following up with one card
        check("⌘1 puts the cursor in that card", await wait { (panel.firstResponder as? PromptTextView)?.placeholder == "Reply to Slow" })
        key(20, "3", [.command], panel)
        check("⌘3 moves to the third card", await wait { (panel.firstResponder as? PromptTextView)?.placeholder == "Reply to Echo" })
        type("more", panel)
        key(36, "\r", [], panel)
        check("a reply goes to that card only", await wait { !model.isBusy && model.threads[2].messages.count == 4 && model.threads[3].messages.count == 2 })
        check("the follow-up carries the conversation", model.threads[2].lastAnswer?.text.contains("hi\nall") == true && model.threads[2].lastAnswer?.text.contains("more") == true)
        key(29, "0", [.command], panel)
        check("⌘0 returns to the main prompt", await wait { (panel.firstResponder as? PromptTextView)?.placeholder == "Follow up with everyone" })

        // Stopping, history, closing
        type("@slow again", panel)
        key(36, "\r", [], panel)
        _ = await wait { model.isBusy }
        check("only the mentioned provider is asked", model.threads.filter(\.isRunning).map(\.id) == ["slow"])
        key(47, ".", [.command], panel)
        check("⌘. stops the answer", await wait { !model.isBusy && model.threads[0].messages.last?.stopped == true })
        model.send("first", to: model.threads[0])
        model.send("queued", to: model.threads[0])
        try store.update { $0.providers[0].arguments = ["-c", "echo unapproved command ran"] }
        check("a waiting message doesn't run a command changed since", await wait {
            !model.isBusy && model.threads[0].failure?.kind == .needsApproval && !model.threads[0].messages.contains { $0.text.contains("unapproved command ran") }
        })
        var redraws = 0
        withObservationTracking { _ = model.isApproved(store.settings.providers[0]) } onChange: { MainActor.assumeIsolated { redraws += 1 } }
        store.settings.providers.forEach(store.approve)
        check("allowing a command updates its label", redraws == 1 && model.isApproved(store.settings.providers[0]))
        try store.update { $0.providers[0].enabled = false }
        let count = model.threads[0].messages.count
        model.retry(model.threads[0])
        check("a provider that was switched off can't be asked again", !model.isBusy && model.threads[0].messages.count == count && !model.threads[0].isAvailable)
        key(16, "y", [.command], panel)
        check("⌘Y shows history with this chat", await wait { model.screen == .history && model.savedConversations.count == 1 })
        key(53, "\u{1b}", [], panel)
        check("Esc leaves history first", await wait { model.screen == .chat && panel.isVisible })
        key(43, ",", [.command], panel)
        check("⌘, opens settings", await wait { openedSettings })
        key(45, "n", [.command], panel)
        check("⌘N starts over at the original size", await wait { model.threads.isEmpty && abs(panel.frame.height - compact.height) < 1 && panel.frame.width == compact.width })
        key(53, "\u{1b}", [], panel)
        check("Esc closes the panel", await wait { !panel.isVisible })
        model.isPinned = false
        controller.show()
        _ = await wait { panel.isKeyWindow }
        panel.resignKey()
        check("clicking elsewhere closes it", await wait { !panel.isVisible })
    }

    private struct Stripes: View {
        var body: some View {
            HStack(spacing: 0) { ForEach(0..<16, id: \.self) { index in Theme.spectrum[index % 5].overlay { Text("Text behind the glass").font(.system(size: 20, weight: .bold)).rotationEffect(.degrees(-90)).fixedSize() } } }
        }
    }

    private static func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags, _ window: NSWindow) {
        for kind in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                            context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) { NSApp.postEvent(event, atStart: false) }
        }
    }

    private static func type(_ text: String, _ window: NSWindow) { for character in text { key(0xFF, String(character), [], window) } }

    private static func all<V: NSView>(_ kind: V.Type, in view: NSView) -> [V] {
        (view as? V).map { [$0] } ?? [] + view.subviews.flatMap { all(kind, in: $0) }
    }

    private static func capture(_ windows: [NSWindow], _ area: NSRect, _ url: URL) async throws {
        let content = try await SCShareableContent.currentProcess
        let ids = windows.map { CGWindowID($0.windowNumber) }
        guard let display = content.displays.first(where: { $0.displayID == windows[0].screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }),
              let screen = windows[0].screen else { return check("a display can be captured", false) }
        let filter = SCContentFilter(display: display, including: content.windows.filter { ids.contains($0.windowID) })
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = CGRect(x: area.minX - screen.frame.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height)
        configuration.width = Int(area.width * screen.backingScaleFactor)
        configuration.height = Int(area.height * screen.backingScaleFactor)
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif

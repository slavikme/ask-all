#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Draws every screen to PNG files with made-up content: `AskAll --screenshots <folder> [light|dark]`.
/// Glass exists only in real windows, so each screen opens for a moment behind all others and the app captures
/// its own window, which needs no permission. No provider is contacted.
@MainActor
enum Screenshots {
    static func run(into folder: URL) async -> Never {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Naming one mode lets two processes draw both at the same time.
            let modes = [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)].filter { mode in
                !["light", "dark"].contains(CommandLine.arguments.last) || CommandLine.arguments.last == mode.0
            }
            for (name, appearance) in modes {
                NSApp.appearance = NSAppearance(named: appearance)
                try await all(folder, name)
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(1)
        }
    }

    private static func makeModel(_ change: (inout AppSettings) -> Void = { _ in }) throws -> AppModel {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("askall-screens-\(UUID().uuidString)")
        let store = try SettingsStore(paths: AppPaths(root: root))
        try store.update(change)
        // Empty stand-ins, so the pictures don't depend on which tools this Mac has.
        let tools = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        for name in ProviderKind.allCases.compactMap(\.toolName) {
            FileManager.default.createFile(atPath: tools.appendingPathComponent(name).path, contents: nil, attributes: [.posixPermissions: 0o755])
        }
        let model = AppModel(store: store, engine: ProviderEngine(paths: store.paths, locator: ToolLocator(searchFolders: [tools.path])))
        model.stage([], readiness: [
            "claude": .ready("Signed in with Claude Code"), "chatgpt": .ready("Shows the website. You sign in there."),
            "codex": .notInstalled, "grok": .signedOut, "llama": .notRunning,
        ])
        return model
    }

    private static func thread(_ provider: ProviderConfig, _ messages: [ChatMessage]) -> ThreadModel {
        let thread = ThreadModel(provider: provider)
        thread.messages = messages
        thread.sessionID = UUID().uuidString
        return thread
    }

    private static func all(_ folder: URL, _ mode: String) async throws {
        func save(_ name: String, _ view: some View, _ width: CGFloat, _ height: CGFloat?) async throws {
            try await draw(AnyView(view), width: width, height: height, to: folder.appendingPathComponent("\(name)-\(mode).png"))
        }
        func panel(_ name: String, _ model: AppModel, _ width: CGFloat = PanelView.barWidth + 2 * PanelView.margin, _ height: CGFloat? = nil) async throws {
            try await save(name, PanelView(model: model).background { Wallpaper() }, width, height)
        }

        try await panel("01-prompt", makeModel())
        let targeted = try makeModel()
        targeted.draft = "@claude @grok Compare these two approaches.\nWhich one would you ship, and why?"
        try await panel("02-mention", targeted)
        let typo = try makeModel()
        typo.draft = "@gork is this private?"
        typo.submit()
        try await panel("03-unknown-name", typo)

        let question = ChatMessage(role: .user, text: "How do I debounce a search field in Swift?")
        let answers = try makeModel()
        let followUp = ChatMessage(role: .user, text: "And with Combine?")
        answers.stage([
            thread(.claude, [question, ChatMessage(role: .assistant, text: Sample.long, seconds: 4.2)]),
            thread(ProviderConfig.chatGPTCodex, [question, ChatMessage(role: .assistant, text: Sample.table, seconds: 6.8), followUp,
                                                 ChatMessage(role: .assistant, text: "Use `debounce(for:scheduler:)` on the publisher.", seconds: 3.1)]),
            thread(.grok, [question, ChatMessage(role: .assistant, text: Sample.short, seconds: 2.7)]),
        ])
        try await panel("04-answers", answers, 1364, 860)

        let busy = try makeModel()
        busy.stage([ProviderConfig.claude, .grok, .llama].enumerated().map { index, provider in
            if provider.kind == .grok {  // One the user has stopped.
                return thread(provider, [question, ChatMessage(role: .assistant, text: "There are a few ways to do this. The simplest one is", seconds: 2, stopped: true)])
            }
            let working = thread(provider, [question, ChatMessage(role: .assistant, text: index == 0 ? "Wait a moment after each keystroke, and **cancel the previous" : "")])
            working.pretendToRun(thinking: index > 0)
            return working
        })
        try await panel("04-answers-arriving", busy, 1364, 640)

        let failures = try makeModel()
        let page = ThreadModel(provider: .chatGPTPage)
        page.messages = [question]
        page.page = PageController(url: URL(string: "https://chat.invalid/"))
        page.pageFollowUp = "And with Combine?"
        var custom = ProviderConfig(id: "script", name: "My Script", kind: .command, enabled: true, color: "#3E8E7E", executable: "~/bin/ask", arguments: ["{prompt}"])
        custom.enabled = true
        failures.stage([
            thread(.claude, [question, ChatMessage(role: .assistant, text: "", failure: .init(
                kind: .rateLimited, message: "Claude has reached its usage limit.", advice: "It resets today at 21:00.", action: .retry))]),
            page,
            thread(.grok, [question, ChatMessage(role: .assistant, text: "", failure: .classify("Not signed in.", provider: .grok))]),
            thread(.llama, [question, ChatMessage(role: .assistant, text: "", failure: .init(
                kind: .notRunning, message: "Ollama isn't running.", advice: "Start it here, or run this in Terminal:", action: .startOllama, command: "ollama serve"))]),
            thread(custom, [question, ChatMessage(role: .assistant, text: "", failure: .needsApproval(custom))]),
        ])
        try await panel("05-failures", failures, 2228, 700)

        let many = try makeModel { settings in
            settings.providers = (0..<9).map { index in
                ProviderConfig(id: "p\(index)", name: ["Llama", "Mistral", "Qwen", "DeepSeek", "Gemma", "Phi", "Granite", "OLMo", "A provider with a very long name"][index],
                               kind: .ollama, enabled: true, color: ["#D97757", "#10A37F", "#5B6CFF", "#B45CD6", "#E2832B", "#2F9BD8", "#4263EB", "#2B8A6E", "#8A6E2B"][index], model: "example")
            }
        }
        many.stage(many.providers.enumerated().map { index, provider in
            let (answer, seconds) = Sample.hebrew[index % Sample.hebrew.count]
            return thread(provider, [ChatMessage(role: .user, text: Sample.hebrewQuestion), ChatMessage(role: .assistant, text: answer, seconds: seconds)])
        })
        try await panel("06-many-hebrew", many, 1440, 760)

        let past = try makeModel()
        past.stage([], saved: ["How do I debounce a search field in Swift?", Sample.hebrewQuestion, "Write a haiku about keyboards"].enumerated().map { index, title in
            ConversationRecord(updatedAt: Date(timeIntervalSinceNow: Double(index + 1) * -8000), title: title,
                               threads: past.providers.prefix(4 - index).map { ThreadRecord(providerID: $0.id, providerName: $0.name, kind: $0.kind, messages: []) })
        })
        past.screen = .history
        try await panel("07-history", past, 776, 620)

        try await save("08-setup", SetupView(model: makeModel()) {}, 540, nil)
        try await save("09-settings-providers", SettingsView(model: makeModel()), 800, 600)
        let approval = try makeModel { $0.providers.insert(custom, at: 0) }
        try await save("10-settings-approval", SettingsView(model: approval), 800, 600)
        try await save("11-settings-general", SettingsView(model: makeModel(), tab: "general"), 800, 600)
        try await save("12-settings-history", SettingsView(model: makeModel(), tab: "history"), 800, 600)
        try await save("13-add-command", ProviderEditor(draft: ProviderDraft(custom), model: makeModel()) { _ in }, 520, nil)
        let broken = try makeModel()
        try Data("{ \"cardWidth\": 420,, }".utf8).write(to: broken.store.paths.settings)
        broken.store.reload()
        try await save("14-settings-broken", SettingsView(model: broken, tab: "general"), 800, 600)
    }

    /// Looks active without taking the keyboard from the app in use.
    private final class ActiveWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    /// Something colourful for the glass to bend.
    private struct Wallpaper: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let dark = scheme == .dark
            MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.4], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                         colors: (dark ? ["#10182E", "#25306B", "#5A2A6E", "#0E3A52", "#38307C", "#8A3B5E", "#0B1524", "#17325C", "#3A1F4F"]
                                       : ["#BFE0FF", "#A9C4FF", "#E3C4FF", "#C9F0EA", "#9DB8FF", "#FFC9D6", "#FFE9C7", "#FFD3C2", "#D9C8FF"]).map { Color(hex: $0) })
        }
    }

    private static func draw(_ view: AnyView, width: CGFloat, height: CGFloat?, to url: URL) async throws {
        let hosting = NSHostingView(rootView: AnyView(view.environment(\.appearsActive, true).frame(width: width, height: height)
            .fixedSize(horizontal: false, vertical: height == nil).background(Color(nsColor: .windowBackgroundColor))))
        let window = ActiveWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height ?? 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        window.setContentSize(NSSize(width: width, height: height ?? hosting.fittingSize.height))
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(700))
        let content = try await SCShareableContent.currentProcess
        guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { throw SettingsError("The window isn't on screen") }
        let filter = SCContentFilter(desktopIndependentWindow: own)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(window.frame.width) * 2
        configuration.height = Int(window.frame.height) * 2
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private enum Sample {
        static let long = """
        Wait a moment after each keystroke, and **cancel the previous wait** when a new one arrives.

        ```swift
        @State private var search: Task<Void, Never>?

        func textChanged(_ text: String) {
            search?.cancel()
            search = Task {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await results.load(matching: text)
            }
        }
        ```

        ### Why this works

        1. Each keystroke cancels the task before it.
        2. `Task.sleep` throws when it is cancelled, so the old search never starts.
           - The `guard` covers the case where it finished sleeping just in time.
        3. Only the last pause of 300 ms reaches the network.

        > Keep the delay between 200 and 400 ms. Shorter feels jumpy, longer feels slow.

        See [the Swift documentation](https://docs.swift.org) for how cancellation works.

        ---

        If results can arrive out of order, compare the query again before you show them. This line is here to make the answer long enough to scroll, which is the normal case for a real question.
        """
        static let short = """
        Give SwiftUI the text as an ID and let it do the cancelling:

        ```swift
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.search(query)
        }
        ```

        Every change to `query` cancels the running task and starts a new one, so there is **nothing to store** and nothing to clean up.

        - Leaving the screen cancels it too.
        - An empty field can return early.
        """
        static let table = """
        There are three common ways:

        | Approach | Good for | Cost |
        |---|---|---|
        | `Task` and `sleep` | SwiftUI | None |
        | Combine `debounce` | Existing publishers | Imports Combine |
        | `Timer` | Old AppKit code | Easy to leak |

        - [x] Works on macOS 26
        - [ ] Handles offline mode
        """
        static let hebrewQuestion = "יש לי יומיים בליסבון. מה כדאי לראות?"
        static let hebrew: [(String, Double)] = [
            ("""
            יומיים מספיקים בדיוק ל**טעימה טובה** מהעיר.

            ### יום ראשון

            1. אלפמה, ברגל ובלי למהר
            2. מבצר סאו ז'ורז'
            3. שקיעה בתצפית גראסה

            ### יום שני

            1. מגדל בלם ומנזר ז'רונימוש
            2. פשטל דה נאטה, כמובן
            3. ערב בביירו אלטו

            > כדאי להזמין כרטיסים למנזר מראש. התור ארוך.
            """, 3.8),
            ("""
            תלוי מה אוהבים. הנה חלוקה לפי סגנון:

            | סגנון | לאן ללכת |
            |---|---|
            | היסטוריה | בלם |
            | אווירה | אלפמה |
            | אוכל | שוק ריביירה |
            | נוף | גשר 25 באפריל |

            אם מזג האוויר יפה, הייתי מוותר על מוזיאון אחד לטובת **שיט קצר בנהר**.
            """, 2.4),
            ("""
            הייתי מקדיש יום אחד לעיר ויום אחד ל**סינטרה**, כארבעים דקות ברכבת.

            - בסינטרה: ארמון פנה בבוקר, לפני שמגיעים הקבוצות
            - בליסבון: להתחיל בבאישה ולעלות ברגל לאלפמה
            - בערב: מופע פאדו קטן, לא מסעדה לתיירים

            נעליים נוחות הן חובה. העיר בנויה על גבעות, והמדרכות חלקות.
            """, 6.1),
            ("""
            לפני שממליצים, שתי שאלות: באיזו עונה הטיול, והאם יש ילדים?

            בינתיים, שלושה מקומות שמתאימים כמעט לכולם:

            - האוקיינריום
            - רובע בלם
            - מעלית סנטה ז'וסטה
            """, 4.5),
        ]
    }
}
#endif

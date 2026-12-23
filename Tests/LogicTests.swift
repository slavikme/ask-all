import Foundation
import Testing

@Suite struct TargetingTests {
    let providers = ProviderConfig.defaults

    @Test(arguments: [
        ("hello", nil, "hello", []),
        ("@grok hello", ["grok"], "hello", []),
        ("＠grok hello", ["grok"], "hello", []),
        ("  @Grok, @claude: hi there", ["grok", "claude"], "hi there", []),
        ("@grok@claude hi", ["grok", "claude"], "hi", []),
        ("@ChatGPT\nhi", ["chatgpt"], "hi", []),
        ("mail me@grok.com", nil, "mail me@grok.com", []),
        ("what does @property do", nil, "what does @property do", []),
        ("@gork secret", nil, "@gork secret", ["gork"]),
        ("@grok @nobody hi", ["grok"], "@nobody hi", ["nobody"]),
        ("@ hi", nil, "@ hi", []),
        ("@grok", ["grok"], "", []),
    ] as [(String, [String]?, String, [String])])
    func mentions(input: String, ids: [String]?, text: String, unknown: [String]) {
        #expect(Targeting.parse(input, providers: providers) == TargetedPrompt(providerIDs: ids, text: text, unknown: unknown))
    }

    @Test func disabledProvidersAreUnknown() {
        #expect(Targeting.parse("@codex hi", providers: providers.filter(\.enabled)).unknown == ["codex"])
    }

    @Test func tabCompletes() {
        #expect(Targeting.complete("@gr", providers: providers) == "@grok ")
        #expect(Targeting.complete("@grok @cl", providers: providers) == "@grok @claude ")
        #expect(Targeting.complete("hi @gr", providers: providers) == nil)
        #expect(Targeting.complete("@zzz", providers: providers) == nil)
    }
}

@Suite struct InvocationTests {
    let sandbox: Sandbox
    let builder: InvocationBuilder

    init() throws {
        sandbox = try Sandbox()
        for name in ["claude", "grok", "codex"] { try sandbox.tool(name, "true") }
        var builder = sandbox.engine.builder
        builder.inherited = ["HOME": "/h", "ANTHROPIC_API_KEY": "k", "XAI_API_KEY": "k", "OPENAI_API_KEY": "k", "CLAUDECODE": "1"]
        self.builder = builder
    }

    @Test(arguments: awkwardPrompts)
    func builtInToolsGetThePromptOnlyOnStandardInput(prompt: String) throws {
        for provider in [ProviderConfig.claude, .grok, .chatGPTCodex] {
            let plain = try builder.build(provider, Turn(prompt: "x", newSession: "s"))
            let awkward = try builder.build(provider, Turn(prompt: prompt, newSession: "s"))
            #expect(awkward.arguments == plain.arguments)
            #expect(awkward.stdin == Data(prompt.utf8))
        }
    }

    @Test func toolsAndPrivateContextAreOff() throws {
        let claude = try builder.build(.claude, Turn(prompt: "x")).arguments
        let tools = try #require(claude.firstIndex(of: "--tools"))
        #expect(claude[tools + 1] == "")
        for flag in ["--safe-mode", "--strict-mcp-config", "dontAsk"] { #expect(claude.contains(flag)) }

        let grok = try builder.build(.grok, Turn(prompt: "x"))
        let allowed = try #require(grok.arguments.firstIndex(of: "--tools"))
        #expect(grok.arguments[allowed + 1] == "todo_write")
        #expect(grok.arguments.contains("read-only") && grok.arguments.contains("--disable-web-search"))
        #expect(grok.environment["GROK_CLAUDE_AGENTS_ENABLED"] == "false" && grok.environment["GROK_CLAUDE_MCPS_ENABLED"] == "false")

        let codex = try builder.build(.chatGPTCodex, Turn(prompt: "x")).arguments
        #expect(codex.contains("read-only") && codex.contains("approval_policy=\"never\"") && codex.last == "-")
        for feature in ["shell_tool", "code_mode_host", "apps", "plugins", "browser_use", "computer_use"] {
            #expect(codex.contains("features.\(feature)=false"))
        }
    }

    @Test func keysInTheEnvironmentAreNotPassedOn() throws {
        for provider in [ProviderConfig.claude, .grok, .chatGPTCodex] {
            let environment = try builder.build(provider, Turn(prompt: "x")).environment
            #expect(environment["HOME"] == "/h")
            #expect(environment.values.allSatisfy { $0 != "k" } && environment["CLAUDECODE"] == nil)
        }
    }

    @Test func followUpsResumeAndOtherwiseCarryTheConversation() throws {
        let earlier = [ChatMessage(role: .user, text: "first"), ChatMessage(role: .assistant, text: "answer")]
        let resumed = try builder.build(.claude, Turn(prompt: "next", earlier: earlier, resumeSession: "abc"))
        #expect(resumed.arguments.suffix(2) == ["--resume", "abc"] && resumed.stdin == Data("next".utf8))
        let fresh = try builder.build(.claude, Turn(prompt: "next", earlier: earlier, newSession: "new"))
        #expect(fresh.arguments.suffix(2) == ["--session-id", "new"])
        let text = String(decoding: fresh.stdin, as: UTF8.self)
        #expect(text.contains("User: first") && text.contains("Assistant: answer") && text.hasSuffix("next"))
        #expect(try builder.build(.chatGPTCodex, Turn(prompt: "n", resumeSession: "abc")).arguments.suffix(3) == ["resume", "abc", "-"])
    }

    @Test func aMissingToolIsReported() {
        #expect(throws: ProviderFailure.self) { try builder.build(command("x", "no-such-tool"), Turn(prompt: "x")) }
        #expect(builder.locator.locate("../bin/claude") == nil)
        #expect(builder.locator.locate("/tmp") == nil)
        #expect(builder.locator.locate("~/bin/claude") != nil)
    }

    @Test func placeholdersInAPromptAreLeftAlone() {
        #expect(InvocationBuilder.fill("a{prompt}b{session}{x}", prompt: "{session}", session: "S") == "a{session}bS{x}")
        #expect(InvocationBuilder.fill("{prompt}", prompt: "--version", session: "S") == " --version")
    }
}

@Suite struct HandoffTests {
    @Test func plansPerProvider() throws {
        let sandbox = try Sandbox()
        for name in ["claude", "grok", "codex", "ollama"] { try sandbox.tool(name, "true") }
        let builder = sandbox.engine.builder
        let id = UUID().uuidString.lowercased()
        func plan(_ provider: ProviderConfig, _ session: String?, page: URL? = nil, approved: Bool = true) -> Handoff {
            Handoff.plan(for: provider, session: session, pageURL: page, firstPrompt: "a&b", model: "llama3.2", approved: approved, builder: builder)
        }
        guard case .run(let run) = plan(.claude, id).step else { Issue.record("claude"); return }
        #expect(run.arguments == ["--desktop", "--resume", id])
        guard case .terminal(let grok) = plan(.grok, id).step else { Issue.record("grok"); return }
        #expect(grok.contains("'--resume' '\(id)'"))
        // An ID that isn't a UUID never reaches a script.
        #expect(plan(.grok, "x'; rm -rf ~; '").step == .unavailable)
        #expect(plan(.claude, nil).step == .unavailable)
        #expect(plan(.llama, nil).copiesConversation)
        // Another Ollama server's model continues on that server.
        var remote = ProviderConfig.llama
        remote.url = "http://192.0.2.1:11434"
        guard case .terminal(let ollama) = plan(remote, nil).step else { Issue.record("ollama"); return }
        #expect(ollama.contains("'/usr/bin/env' 'OLLAMA_HOST=http://192.0.2.1:11434'") && ollama.contains("'run' 'llama3.2'"))
        let page = URL(string: "https://chatgpt.com/c/1")!
        #expect(plan(.chatGPTPage, nil, page: page).step == .open(page))
        // A replaced tool must not run through a side door before it is approved.
        var replaced = ProviderConfig.claude
        replaced.executable = sandbox.bin.appendingPathComponent("claude").path
        #expect(plan(replaced, id, approved: false).step == .unavailable)
        #expect(Handoff.signIn(replaced, approved: false, builder: builder) == nil)
        #expect(Handoff.signIn(.claude, approved: false, builder: builder) != nil)
        var custom = command("x", "echo")
        #expect(plan(custom, id).step == .unavailable)
        custom.continueURL = "https://example.com/?q={prompt}"
        #expect(plan(custom, id).step == .open(URL(string: "https://example.com/?q=a%26b")!))
    }

    @Test func scriptsQuoteEverything() throws {
        let sandbox = try Sandbox()
        let odd = "it's $(touch \(sandbox.root.path)/hacked) `x` \"q\""
        let script = sandbox.root.appendingPathComponent("t.command")
        try Data(Handoff.script(["/bin/echo", odd], folder: sandbox.root).replacingOccurrences(of: "clear\n", with: "").utf8).write(to: script)
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [script.path]
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        #expect(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == odd + "\n")
        #expect(sandbox.read("hacked") == nil)
        #expect(!FileManager.default.fileExists(atPath: script.path))
    }
}

@Suite struct HistoryTests {
    @Test func savesPrunesAndClearsOnlyItsOwnFiles() throws {
        let sandbox = try Sandbox()
        let store = HistoryStore(folder: sandbox.paths.history)
        for index in 0..<5 {
            let failure = ProviderFailure(kind: .offline, message: "m", advice: "a", action: .retry)
            let thread = ThreadRecord(providerID: "claude", providerName: "Claude", kind: .claude, sessionID: "s",
                                      messages: [ChatMessage(role: .assistant, text: "", failure: failure)])
            try store.save(ConversationRecord(updatedAt: Date(timeIntervalSince1970: Double(index)), title: "\(index)", threads: [thread]), keeping: 3)
        }
        #expect(store.load().map(\.title) == ["4", "3", "2"])
        #expect(store.load().first?.threads.first?.messages.first?.failure?.kind == .offline)
        let other = sandbox.paths.history.appendingPathComponent("mine.json")
        try Data("{}".utf8).write(to: other)
        try store.clear()
        #expect(store.load().isEmpty && FileManager.default.fileExists(atPath: other.path))
    }
}

@Suite struct MarkdownTests {
    @Test func blocks() {
        let source = """
        # Title #
        Some **bold**
        text

        - one
          more
          - nested
        - [x] done
        1. first

        ```swift
        let a = "<b>"

        # not a heading
        ```
        > quoted
        > - item

        | A | B |
        |---|:-:|
        | 1 | a\\|b | extra |
        | 2 |
        ---
        """
        #expect(Markdown.parse(source) == [
            .heading(1, "Title"), .paragraph("Some **bold**\ntext"),
            .list([.init(level: 0, marker: "•", text: "one\nmore"), .init(level: 1, marker: "•", text: "nested"),
                   .init(level: 0, marker: "☑", text: "done"), .init(level: 0, marker: "1.", text: "first")]),
            .code(language: "swift", text: "let a = \"<b>\"\n\n# not a heading"),
            .quote([.paragraph("quoted"), .list([.init(level: 0, marker: "•", text: "item")])]),
            .table(header: ["A", "B"], rows: [["1", "a|b"], ["2", ""]]), .rule,
        ])
    }

    /// Every prefix of an answer is parsed while it streams.
    @Test func halfFinishedAnswersNeverCrash() {
        let source = "# a\n```x\ncode\n```\n> > q\n|a|b|\n|-|-|\n|1|\n- x\n  1) y\n\n[l](http://x) ![i](http://y/z.png) `c` **b"
        for end in source.indices { _ = Markdown.parse(String(source[..<end])).count; _ = Markdown.inline(String(source[..<end])) }
        #expect(Markdown.parse("```\nopen") == [.code(language: "", text: "open")])
        _ = Markdown.parse(String(repeating: "> ", count: 5000) + "deep")
    }

    @Test func onlySafeLinksSurviveAndImagesNeverLoad() {
        let text = Markdown.inline("[a](javascript:alert(1)) [b](file:///etc/passwd) [c](https://ok.example) ![pic](https://track.example/x.png) <script>x</script>")
        #expect(text.runs.compactMap(\.link).map(\.absoluteString) == ["https://ok.example", "https://track.example/x.png"])
        #expect(text.runs.allSatisfy { $0.imageURL == nil })
        #expect(String(text.characters).contains("<script>"))
    }

    @Test func direction() {
        #expect(Markdown.isRightToLeft("**שלום** world") && !Markdown.isRightToLeft("1. hello שלום") && !Markdown.isRightToLeft("123"))
        #expect(Markdown.isRightToLeft(Markdown.parse("> שלום\n> hello")))
        #expect(Markdown.isRightToLeft(Markdown.parse("| עיר | City |\n|---|---|\n| חיפה | Haifa |")))
        #expect(!Markdown.isRightToLeft(Markdown.parse("| City | עיר |\n|---|---|\n| Haifa | חיפה |")))
    }
}

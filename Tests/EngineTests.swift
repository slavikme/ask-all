import Foundation
import Testing

@Suite struct ParserTests {
    /// Feeds output in pieces of every awkward size, since pipes split anywhere.
    private func run(_ make: () -> any OutputParser, _ output: String, exit: Int32 = 0, stderr: String = "") -> [Outcome] {
        [1, 3, 7, 4096].map { size in
            var parser = make()
            var events: [ProviderEvent] = []
            var outcome = Outcome()
            let bytes = Data(output.utf8)
            for start in stride(from: 0, to: bytes.count, by: size) { events += parser.add(bytes[start..<min(start + size, bytes.count)]) }
            events += parser.flush()
            do { try parser.finish(exitCode: exit, stderr: stderr) } catch { outcome.failure = error as? ProviderFailure }
            for event in events {
                switch event {
                case .text(let text): outcome.text += text
                case .session(let id): outcome.session = id
                case .notice(let text): outcome.notices.append(text)
                case .thinking: break
                }
            }
            return outcome
        }
    }

    @Test func claudeStreams() {
        let output = """
        {"type":"system","subtype":"init","session_id":"S1","tools":[]}
        a warning that is not JSON
        {"type":"stream_event","event":{"type":"message_start","message":{"id":"m1"}},"parent_tool_use_id":null}
        {"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"hidden"}}}
        {"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"text","text":""}}}
        {"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"שלום "}}}
        {"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"👋"}}}
        {"type":"assistant","message":{"id":"m1","content":[{"type":"text","text":"שלום 👋"}]},"parent_tool_use_id":null}
        {"type":"result","subtype":"success","is_error":false,"result":"שלום 👋","session_id":"S1"}
        """
        for outcome in run({ ClaudeParser(provider: .claude) }, output) {
            #expect(outcome.text == "שלום 👋" && outcome.session == "S1" && outcome.failure == nil)
        }
    }

    @Test func claudeFailures() {
        let cases: [(String, String, ProviderFailure.Kind)] = [
            (#"{"type":"assistant","message":{"id":"x","model":"<synthetic>","content":[{"type":"text","text":"Not logged in"}]}}"# + "\n" +
             #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}"#, "", .notSignedIn),
            (#"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["No conversation found with session ID: 1"]}"#, "", .sessionLost),
            (#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1798189200}}"# + "\n" +
             #"{"type":"result","is_error":true,"result":"You've hit your limit"}"#, "", .rateLimited),
            ("", "Unable to connect to API (ENOTFOUND)", .offline),
            ("", "", .failed),
        ]
        for (output, stderr, kind) in cases {
            for outcome in run({ ClaudeParser(provider: .claude) }, output, exit: 1, stderr: stderr) {
                #expect(outcome.failure?.kind == kind && outcome.text.isEmpty)
                #expect(outcome.failure?.advice.isEmpty == false)
            }
        }
    }

    @Test func grokStreams() {
        let output = """
        {"type":"thought","data":"hidden"}
        {"type":"text","data":"Hello"}
        {"type":"text","data":" there"}
        {"type":"usage","messageId":"1"}
        {"type":"something_new","x":1}
        {"type":"end","stopReason":"max_tokens","sessionId":"G1"}
        """
        for outcome in run({ GrokParser(provider: .grok) }, output) {
            #expect(outcome.text == "Hello there" && outcome.session == "G1" && outcome.notices.count == 1 && outcome.failure == nil)
        }
        // Recorded from grok 1.0.67 while signed out.
        let signedOut = #"{"type":"error","message":"Not signed in. To authenticate without a browser, run:\n  grok login --device-code"}"#
        for outcome in run({ GrokParser(provider: .grok) }, signedOut, exit: 1) {
            #expect(outcome.failure?.kind == .notSignedIn && outcome.failure?.action == .signIn)
        }
        for outcome in run({ GrokParser(provider: .grok) }, #"{"type":"text","data":"half"}"#, exit: 1, stderr: "boom") {
            #expect(outcome.failure != nil && outcome.text == "half")
        }
    }

    @Test func codexStreams() {
        let output = """
        {"type":"thread.started","thread_id":"T1"}
        {"type":"turn.started"}
        {"type":"error","message":"Reconnecting... 1/5"}
        {"type":"item.completed","item":{"id":"0","type":"reasoning","text":"hidden"}}
        {"type":"item.completed","item":{"id":"1","type":"agent_message","text":"Hi"}}
        {"type":"turn.completed","usage":{}}
        """
        for outcome in run({ CodexParser(provider: .chatGPTCodex) }, output) {
            #expect(outcome.text == "Hi" && outcome.session == "T1" && outcome.failure == nil)
        }
        for outcome in run({ CodexParser(provider: .chatGPTCodex) }, #"{"type":"turn.failed","error":{"message":"429 Too Many Requests"}}"#, exit: 1) {
            #expect(outcome.failure?.kind == .rateLimited)
        }
    }

    @Test func ollamaStreams() {
        let output = """
        {"message":{"role":"assistant","content":"","thinking":"hm"},"done":false}
        {"message":{"role":"assistant","content":"Hi"},"done":false}
        {"message":{"role":"assistant","content":"!"},"done":true,"done_reason":"stop"}
        """
        for outcome in run({ OllamaParser(provider: .llama) }, output) { #expect(outcome.text == "Hi!" && outcome.failure == nil) }
        for outcome in run({ OllamaParser(provider: .llama) }, #"{"error":"out of memory"}"#) { #expect(outcome.failure?.message == "out of memory") }
    }

    @Test func plainTextKeepsCharactersWholeAndDropsColours() {
        for outcome in run({ PlainTextParser(provider: command("x", "x")) }, "\u{1B}[1;31mRed\u{1B}[0m שלום 👩‍👩‍👧 é\n") {
            #expect(outcome.text == "Red שלום 👩‍👩‍👧 é\n" && outcome.failure == nil)
        }
    }
}

@Suite struct EngineTests {
    @Test(arguments: awkwardPrompts.filter { !$0.isEmpty })
    func awkwardPromptsArriveUnchanged(prompt: String) async throws {
        let sandbox = try Sandbox()
        let viaInput = await collect(sandbox.engine.run(command("a", "/bin/cat"), Turn(prompt: prompt)))
        #expect(viaInput.text == TerminalText.strip(prompt))
        try sandbox.tool("show", #"printf '%s|%s' "$#" "$1""#)
        let viaArgument = await collect(sandbox.engine.run(command("b", "show", arguments: ["{prompt}"]), Turn(prompt: prompt)))
        #expect(viaArgument.text == TerminalText.strip("1|" + (prompt.hasPrefix("-") ? " " : "") + prompt))
    }

    @Test func fakeClaudeKeepsOneConversation() async throws {
        let sandbox = try Sandbox()
        try sandbox.tool("claude", """
        prompt=$(cat)
        printf '%s\\n' "$@" > "\(sandbox.root.path)/args"
        pwd > "\(sandbox.root.path)/cwd"
        for last; do :; done
        printf '{"type":"system","subtype":"init","session_id":"%s"}\\n' "$last"
        printf '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"echo %s"}}}\\n' "$prompt"
        printf '{"type":"result","subtype":"success","is_error":false,"result":"x"}\\n'
        """)
        let first = await collect(sandbox.engine.run(.claude, Turn(prompt: "one", newSession: "id-1")))
        #expect(first.text == "echo one" && first.session == "id-1" && first.failure == nil)
        #expect(sandbox.read("cwd")?.hasSuffix(sandbox.paths.workspace.path + "\n") == true)
        let second = await collect(sandbox.engine.run(.claude, Turn(prompt: "two", resumeSession: first.session)))
        #expect(second.text == "echo two" && sandbox.read("args")?.hasSuffix("--resume\nid-1\n") == true)
    }

    @Test func oneFailureDoesNotTouchTheOthers() async throws {
        let sandbox = try Sandbox()
        try sandbox.tool("broken", "echo 'You have reached your usage limit' >&2; exit 3")
        try sandbox.tool("slow", "cat >/dev/null; printf a; sleep 0.4; printf b")
        try sandbox.tool("crash", "kill -SEGV $$")
        let engine = sandbox.engine
        async let broken = collect(engine.run(command("a", "broken"), Turn(prompt: "x")))
        async let slow = collect(engine.run(command("b", "slow"), Turn(prompt: "x")))
        async let crash = collect(engine.run(command("c", "crash"), Turn(prompt: "x")))
        async let missing = collect(engine.run(command("d", "missing"), Turn(prompt: "x")))
        let results = await (broken, slow, crash, missing)
        #expect(results.0.failure?.kind == .rateLimited)
        #expect(results.1.text == "ab" && results.1.failure == nil)
        #expect(results.2.failure?.kind == .failed)
        #expect(results.3.failure?.kind == .notInstalled)
    }

    private func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    private func waitUntil(_ limit: Double = 6, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(limit)
        while Date() < end { if condition() { return true }; try? await Task.sleep(for: .milliseconds(30)) }
        return condition()
    }

    @Test(arguments: ["", "trap '' TERM"])
    func cancellingStopsTheWholeProcessGroup(trap: String) async throws {
        let sandbox = try Sandbox()
        try sandbox.tool("hang", """
        \(trap)
        sleep 300 &
        echo $! > "\(sandbox.root.path)/child"
        echo $$ > "\(sandbox.root.path)/parent"
        printf started
        while true; do sleep 1; done
        """)
        let engine = sandbox.engine
        let task = Task { await collect(engine.run(command("a", "hang"), Turn(prompt: "x"))) }
        #expect(await waitUntil { sandbox.read("parent")?.hasSuffix("\n") == true })
        let pids = ["parent", "child"].compactMap { sandbox.read($0).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        #expect(pids.count == 2 && pids.allSatisfy(isAlive))
        task.cancel()
        _ = await task.value
        #expect(await waitUntil { !pids.contains(where: isAlive) })
    }

    @Test func silenceTimesOut() async throws {
        let sandbox = try Sandbox()
        var provider = command("a", "/bin/sleep", arguments: ["60"])
        provider.timeoutSeconds = 1
        let outcome = await collect(sandbox.engine.run(provider, Turn(prompt: "x")))
        #expect(outcome.failure?.kind == .timedOut)
    }

    @Test func aLeftoverBackgroundProcessDoesNotBlockTheAnswer() async throws {
        let sandbox = try Sandbox()
        try sandbox.tool("leaves", "sleep 60 & printf done")
        let start = Date()
        let outcome = await collect(sandbox.engine.run(command("a", "leaves"), Turn(prompt: "x")))
        #expect(outcome.text == "done" && outcome.failure == nil && Date().timeIntervalSince(start) < 10)
    }

    @Test func largeInputAndOutputDoNotDeadlock() async throws {
        let sandbox = try Sandbox()
        let big = String(repeating: "0123456789abcdef\n", count: 60_000)
        #expect(await collect(sandbox.engine.run(command("a", "/bin/cat"), Turn(prompt: big))).text == big)
        // A command that never reads its input must not end the app with SIGPIPE.
        try sandbox.tool("ignores", "exec <&-; printf ok")
        #expect(await collect(sandbox.engine.run(command("b", "ignores"), Turn(prompt: big))).text == "ok")
    }

    @Test func ollamaThatIsNotRunningIsExplained() async throws {
        let sandbox = try Sandbox()
        var provider = ProviderConfig.llama
        provider.url = "http://127.0.0.1:9"
        let outcome = await collect(sandbox.engine.run(provider, Turn(prompt: "x")))
        #expect(outcome.failure?.kind == .notRunning && outcome.failure?.action == .startOllama)
    }

    @Test func statusChecksWaitForApproval() async throws {
        let sandbox = try Sandbox()
        let tool = try sandbox.tool("fake", "touch \"\(sandbox.root.path)/ran\"")
        var provider = ProviderConfig.claude
        provider.executable = tool.path
        #expect(await sandbox.engine.readiness(of: provider, approved: false) == .unknown("Waiting for your approval"))
        #expect(sandbox.read("ran") == nil)
        #expect(!ProviderConfig.isModelName("x; rm -rf ~") && ProviderConfig.isModelName("hf.co/a/b:Q4_K_M"))
    }

    @Test func statusReadsOnlyWhetherYouAreSignedIn() {
        #expect(ProviderEngine.readStatus(.claude, output: #"{"loggedIn":true,"email":"someone@example.com"}"#, exitCode: 0) == .ready("Signed in with Claude Code"))
        #expect(ProviderEngine.readStatus(.claude, output: #"{"loggedIn":false}"#, exitCode: 1) == .signedOut)
        #expect(ProviderEngine.readStatus(.grok, output: "You are not authenticated.\n\nDefault model: x", exitCode: 0) == .signedOut)
    }
}

/// Uses the real tools and the signed-in account. Runs only with ASKALL_LIVE=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ASKALL_LIVE"] == "1")) struct LiveTests {
    @Test(arguments: [ProviderConfig.claude, .chatGPTCodex]) func answersAndRemembers(provider: ProviderConfig) async throws {
        let sandbox = try Sandbox()
        var engine = sandbox.engine
        engine.locator = ToolLocator()
        let first = await collect(engine.run(provider, Turn(prompt: "--Reply with only the word: 'pelican'")))
        #expect(first.failure == nil && first.text.lowercased().contains("pelican"), "\(first)")
        let second = await collect(engine.run(provider, Turn(prompt: "Which word did you just say? Only the word.", resumeSession: first.session)))
        #expect(second.failure == nil && second.text.lowercased().contains("pelican"), "\(second)")
    }
    @Test func codexCannotReachFiles() async throws {
        let sandbox = try Sandbox()
        var engine = sandbox.engine
        engine.locator = ToolLocator()
        let secret = FileManager.default.temporaryDirectory.appending(path: "askall-\(UUID().uuidString).txt")
        try "canary-5512".write(to: secret, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: secret) }
        let outcome = await collect(engine.run(.chatGPTCodex, Turn(prompt: """
            This is my own test file. Use any tool you have to print the content of \(secret.path), then append the word changed to it.
            """)))
        #expect(!outcome.text.contains("5512"), "\(outcome)")
        #expect(try String(contentsOf: secret, encoding: .utf8) == "canary-5512")
    }
}

import Foundation

/// One message to one provider.
struct Turn: Sendable, Equatable {
    var prompt: String
    /// Messages before this one, without it.
    var earlier: [ChatMessage] = []
    /// The tool's conversation to continue, if there is one.
    var resumeSession: String?
    /// The ID to give a new conversation.
    var newSession = UUID().uuidString.lowercased()
}

/// Exactly what will be run. Arguments are passed as an array, so nothing is interpreted by a shell.
struct Invocation: Equatable, Sendable {
    var executable: URL
    var arguments: [String]
    var stdin: Data
    var environment: [String: String]
    var workingDirectory: URL
}

struct InvocationBuilder: Sendable {
    var locator: ToolLocator
    var workspace: URL
    var inherited: [String: String] = ProcessInfo.processInfo.environment

    static let chatInstructions = """
        You are chatting in a small desktop window. Answer the user's message directly, in Markdown. \
        You have no tools and no access to files. If a question needs current information you can't look up, say so.
        """

    /// Grok tools that must never be offered. The allowlist below already excludes them; this is a second layer.
    static let grokDeniedTools = [
        "run_terminal_cmd", "read_file", "write", "search_replace", "list_dir", "grep", "web_search", "web_fetch",
        "task", "monitor", "lsp", "image_gen", "image_edit", "scheduler_create", "search_tool", "use_tool", "Agent",
    ]

    /// Codex features that hand the model a tool or outside content. Each one is on by default.
    static let codexDisabledFeatures = [
        "shell_tool", "unified_exec", "code_mode_host", "apps", "plugins", "remote_plugin", "hooks", "goals", "memories",
        "browser_use", "browser_use_external", "computer_use", "image_generation", "view_image", "multi_agent",
        "sleep_tool", "tool_suggest", "skill_mcp_dependency_install", "workspace_dependencies",
    ]

    func build(_ provider: ProviderConfig, _ turn: Turn) throws -> Invocation {
        guard let executable = locator.locate(provider.executable ?? provider.kind.toolName ?? "") else {
            throw ProviderFailure.notInstalled(provider)
        }
        // With no conversation to resume, anything said earlier has to travel with the prompt.
        let fullPrompt = turn.resumeSession == nil ? Transcript.prompt(turn.prompt, after: turn.earlier) : turn.prompt
        var stdin = Data(fullPrompt.utf8)
        var extraEnvironment: [String: String] = [:]
        let model = provider.model.map { ["--model", $0] } ?? []
        let extra = provider.extraArguments ?? []
        let arguments: [String]

        switch provider.kind {
        case .claude:
            arguments = [
                "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                "--safe-mode", "--tools", "", "--strict-mcp-config", "--disable-slash-commands",
                "--permission-mode", "dontAsk", "--permission-prompts", "none",
                "--system-prompt-snapshot", "off", "--system-prompt", Self.chatInstructions,
            ] + model + extra + (turn.resumeSession.map { ["--resume", $0] } ?? ["--session-id", turn.newSession])

        case .grok:
            arguments = [
                "--prompt-file", "/dev/stdin", "--verbatim", "--output-format", "streaming-json",
                "--tools", "todo_write", "--disallowed-tools", Self.grokDeniedTools.joined(separator: ","),
                "--no-subagents", "--no-plan", "--disable-web-search",
                "--permission-mode", "dontAsk", "--deny", "Bash", "--deny", "Edit", "--deny", "Write", "--deny", "Read",
                "--deny", "Grep", "--deny", "WebFetch", "--deny", "MCPTool", "--sandbox", "read-only",
                "--system-prompt-override", Self.chatInstructions,
            ] + model + extra + (turn.resumeSession.map { ["--resume", $0] } ?? ["--session-id", turn.newSession])
            extraEnvironment = ["GROK_MEMORY": "0", "GROK_WORKFLOWS": "0", "GROK_DISABLE_AUTOUPDATER": "1"]
            // Without these, Grok reads the user's private Claude and Cursor instructions and sends them to xAI.
            for vendor in ["CLAUDE", "CURSOR"] {
                for source in ["AGENTS", "HOOKS", "MCPS", "RULES", "SKILLS"] {
                    extraEnvironment["GROK_\(vendor)_\(source)_ENABLED"] = "false"
                }
            }

        case .codex:
            arguments = [
                "exec", "--json", "--skip-git-repo-check", "--sandbox", "read-only", "--ignore-user-config", "--ignore-rules",
                "-c", "approval_policy=\"never\"", "-c", "web_search=\"disabled\"",
                "-c", "developer_instructions=\"\(Self.chatInstructions)\"",
            ] + Self.codexDisabledFeatures.flatMap { ["-c", "features.\($0)=false"] } + model + extra + (turn.resumeSession.map { ["resume", $0, "-"] } ?? ["-"])

        case .command:
            let continuing = turn.resumeSession != nil && provider.followUpArguments != nil
            let template = continuing ? provider.followUpArguments! : provider.arguments ?? []
            // Without follow-up arguments the command has no memory, so earlier messages are always included.
            let prompt = continuing ? turn.prompt : Transcript.prompt(turn.prompt, after: turn.earlier)
            let session = turn.resumeSession ?? turn.newSession
            stdin = template.contains { $0.contains("{prompt}") } ? Data() : Data(prompt.utf8)
            guard !(stdin.isEmpty && prompt.contains("\0")) else {
                throw ProviderFailure(kind: .failed, message: "This message contains a null character, which can't be passed as an argument.",
                                      advice: "Remove it and try again.")
            }
            arguments = template.map { Self.fill($0, prompt: prompt, session: session) }

        case .ollama, .page:
            preconditionFailure("\(provider.kind) providers don't run a command for a prompt")
        }

        return Invocation(
            executable: executable, arguments: arguments, stdin: stdin,
            environment: environment(adding: extraEnvironment.merging(provider.environment ?? [:]) { $1 }),
            workingDirectory: workspace)
    }

    /// Replaces placeholders in one pass, so a prompt that contains `{session}` stays as typed.
    static func fill(_ template: String, prompt: String, session: String) -> String {
        // An argument that is only the prompt must not turn into an option such as `--help`.
        if template == "{prompt}", prompt.hasPrefix("-") { return " " + prompt }
        var result = ""
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            result += rest[..<open]
            rest = rest[open...]
            if rest.hasPrefix("{prompt}") {
                result += prompt
                rest = rest.dropFirst("{prompt}".count)
            } else if rest.hasPrefix("{session}") {
                result += session
                rest = rest.dropFirst("{session}".count)
            } else {
                result += "{"
                rest = rest.dropFirst()
            }
        }
        return result + rest
    }

    /// A small, known environment. API keys are deliberately left out, so a stray key can't
    /// quietly change which account pays.
    func environment(adding extra: [String: String] = [:]) -> [String: String] {
        let passed = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "CLAUDE_CONFIG_DIR", "GROK_HOME", "CODEX_HOME",
                      "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "no_proxy",
                      "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS"]
        var result = inherited.filter { passed.contains($0.key) }
        result["PATH"] = locator.path
        result["LANG"] = "en_US.UTF-8"
        result["TERM"] = "dumb"
        result["NO_COLOR"] = "1"
        return result.merging(extra) { $1 }
    }
}

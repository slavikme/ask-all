import Foundation

/// What "Continue in app" does for one card. The label and explanation are shown in the interface.
struct Handoff: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        case run(Invocation)
        /// A script for Terminal to open.
        case terminal(String)
        case open(URL)
        case unavailable
    }

    var label: String
    var explanation: String
    var step: Step
    /// Put the conversation on the clipboard first, because the destination starts empty.
    var copiesConversation = false

    static func plan(for provider: ProviderConfig, session: String?, pageURL: URL?, firstPrompt: String?,
                     model: String? = nil, approved: Bool, builder: InvocationBuilder) -> Handoff {
        let tool = builder.locator.locate(provider.executable ?? provider.kind.toolName ?? "")
        // Session IDs come from a tool's output. Only a plain UUID is ever put into a command.
        let id = session.flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
        func unavailable(_ label: String, _ reason: String) -> Handoff {
            Handoff(label: label, explanation: reason, step: .unavailable)
        }

        guard approved || provider.approvalSummary == nil else {
            return unavailable("Continue in app", "Allow this provider in Settings first.")
        }

        switch provider.kind {
        case .claude:
            guard let tool else { return unavailable("Continue in Claude", "Claude Code isn't installed.") }
            guard let id else { return unavailable("Continue in Claude", "Available once Claude has answered.") }
            return Handoff(
                label: "Continue in Claude", explanation: "Opens this same conversation in the Claude app's Code tab.",
                step: .run(Invocation(executable: tool, arguments: ["--desktop", "--resume", id], stdin: Data(),
                                      environment: builder.environment(), workingDirectory: builder.workspace)))
        case .grok, .codex:
            guard let tool else { return unavailable("Continue in Terminal", "The tool isn't installed.") }
            guard let id else { return unavailable("Continue in Terminal", "Available once \(provider.name) has answered.") }
            let command = provider.kind == .grok ? [tool.path, "--resume", id] : [tool.path, "resume", id]
            return Handoff(
                label: "Continue in Terminal",
                explanation: "Opens this same conversation in \(provider.kind == .grok ? "Grok Build" : "Codex"), in Terminal.",
                step: .terminal(script(command, folder: builder.workspace)))
        case .ollama:
            guard let tool, let model = provider.model ?? model else {
                return unavailable("Continue in Terminal", "Needs Ollama and a model.")
            }
            // Continue on the server that answered, not on whichever one the tool uses by default.
            let server = provider.url.map { ["/usr/bin/env", "OLLAMA_HOST=\($0)"] } ?? []
            return Handoff(
                label: "Continue in Terminal",
                explanation: "Starts a new Ollama chat in Terminal. This conversation is copied, ready to paste.",
                step: .terminal(script(server + [tool.path, "run", model], folder: builder.workspace)), copiesConversation: true)
        case .page:
            guard let url = pageURL ?? provider.url.flatMap({ ProviderConfig.fill($0, prompt: "") }), url.scheme == "https" else {
                return unavailable("Open in browser", "The page hasn't loaded.")
            }
            return Handoff(label: "Open in browser",
                           explanation: "Opens this page in your browser. It's the same chat if you're signed in to the same account there.",
                           step: .open(url))
        case .command:
            guard let template = provider.continueURL, let url = ProviderConfig.fill(template, prompt: firstPrompt ?? "") else {
                return unavailable("Continue in app", "This provider has no app link. Add continueURL in Settings.")
            }
            return Handoff(label: "Continue in app", explanation: "Opens a new chat with your first message.", step: .open(url))
        }
    }

    /// The tool's own sign-in, in Terminal, where the user completes it.
    static func signIn(_ provider: ProviderConfig, approved: Bool, builder: InvocationBuilder) -> String? {
        guard approved || provider.approvalSummary == nil else { return nil }
        guard let tool = builder.locator.locate(provider.executable ?? provider.kind.toolName ?? "") else { return nil }
        switch provider.kind {
        case .claude: return script([tool.path, "auth", "login"], folder: builder.workspace)
        case .grok, .codex: return script([tool.path, "login"], folder: builder.workspace)
        default: return nil
        }
    }

    static func script(_ command: [String], folder: URL) -> String {
        """
        #!/bin/zsh
        rm -f -- "$0"
        cd -- \(quote(folder.path)) || exit 1
        clear
        exec \(command.map(quote).joined(separator: " "))

        """
    }

    static func quote(_ word: String) -> String { "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

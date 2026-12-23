import Foundation

/// Something went wrong for one provider. Always says what to do next.
struct ProviderFailure: Error, Equatable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case notInstalled, notSignedIn, rateLimited, offline, notRunning, noModel, needsApproval, timedOut, sessionLost, failed
    }

    enum Action: String, Codable, Sendable { case signIn, startOllama, openSettings, retry }

    var kind: Kind
    var message: String
    var advice: String
    var action: Action?
    /// A command the user may want to copy.
    var command: String?

    static func notInstalled(_ provider: ProviderConfig) -> ProviderFailure {
        let tool = provider.executable ?? provider.kind.toolName ?? provider.name
        let advice = switch provider.kind {
        case .claude: "Install Claude Code from claude.com/code, then try again."
        case .grok: "Install Grok Build from x.ai, then try again."
        case .codex: "Install Codex from OpenAI, or use the ChatGPT page instead."
        case .ollama: "Install Ollama from ollama.com, then try again."
        case .command, .page: "Check the command in Settings."
        }
        return ProviderFailure(kind: .notInstalled, message: "“\(tool)” wasn't found on this Mac.", advice: advice, action: .openSettings)
    }

    static func needsApproval(_ provider: ProviderConfig) -> ProviderFailure {
        ProviderFailure(kind: .needsApproval, message: "\(provider.name) hasn't been allowed to run yet.",
                        advice: "Look at what it does in Settings, then allow it.", action: .openSettings)
    }

    static func timedOut(_ provider: ProviderConfig, seconds: Int) -> ProviderFailure {
        ProviderFailure(kind: .timedOut, message: "\(provider.name) sent nothing for \(seconds) seconds, so it was stopped.",
                        advice: "Try again, or raise timeoutSeconds in the settings file.", action: .retry)
    }

    /// Turns a tool's own error text into something actionable.
    static func classify(_ raw: String, provider: ProviderConfig) -> ProviderFailure {
        let text = clean(raw)
        let lower = text.lowercased()
        func has(_ needles: String...) -> Bool { needles.contains { lower.contains($0) } }

        if has("no conversation found", "session not found", "resume_target_not_found", "no session") {
            return ProviderFailure(kind: .sessionLost, message: "\(provider.name) no longer has this conversation.",
                                   advice: "Try again to carry on in a new one.", action: .retry)
        }
        if provider.kind.toolName != nil, provider.kind != .ollama,
           has("not signed in", "not logged in", "please run /login", "unauthorized", "authentication_failed",
               "authentication_error", "invalid api key", "oauth token has expired", "401") {
            return ProviderFailure(kind: .notSignedIn, message: "\(provider.name) isn't signed in.",
                                   advice: "Sign in with its own tool. \(Branding.name) never sees your password.", action: .signIn)
        }
        if has("rate limit", "rate_limit", "usage limit", "hit your limit", "limit reached", "too many requests", "429", "quota") {
            return ProviderFailure(kind: .rateLimited, message: "\(provider.name) has reached its usage limit.",
                                   advice: text.count <= 200 ? text : "Wait for the limit to reset, then try again.", action: .retry)
        }
        if has("unable to connect", "enotfound", "econnrefused", "econnreset", "network is unreachable", "dns error",
               "could not resolve", "internet connection", "error sending request", "fetch failed") {
            return ProviderFailure(kind: .offline, message: "\(provider.name) couldn't be reached.",
                                   advice: "Check your internet connection, then try again.", action: .retry)
        }
        return ProviderFailure(kind: .failed, message: text.isEmpty ? "\(provider.name) stopped without an answer." : String(text.prefix(400)),
                               advice: "Try again. If it keeps happening, run the tool in Terminal to see more.", action: .retry)
    }

    private static func clean(_ text: String) -> String {
        TerminalText.strip(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum TerminalText {
    /// Removes colour codes and other terminal control sequences.
    static func strip(_ text: String) -> String {
        guard text.contains(where: { $0 == "\u{1B}" || $0 == "\r" || $0 == "\r\n" }) else { return text }
        return text
            .replacing(/\x1B\[[0-?]*[ -\/]*[@-~]/, with: "")
            .replacing(/\x1B\][^\x07\x1B]*(\x07|\x1B\\)/, with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{1B}", with: "")
    }
}

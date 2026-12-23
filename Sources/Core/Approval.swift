import CryptoKit
import Foundation

/// Decides which provider definitions need the user's explicit permission before they do anything.
extension ProviderConfig {
    /// What the user has to see and allow, or nil if this is an unmodified built-in provider.
    var approvalSummary: String? {
        var lines: [String] = []
        switch kind {
        case .command:
            lines.append("Runs: " + Self.display([executable ?? ""] + (arguments ?? [])))
            if let followUpArguments {
                lines.append("Follow-ups run: " + Self.display([executable ?? ""] + followUpArguments))
            }
            if let continueURL { lines.append("Continue opens: " + Self.display([continueURL])) }
        case .page:
            if url != Self.chatGPTURL { lines.append("Sends your prompt to: " + Self.display([url ?? ""])) }
        case .ollama:
            if let url, !Self.isLocal(url) { lines.append("Sends your prompt to: " + Self.display([url])) }
        case .claude, .grok, .codex:
            if let executable { lines.append("Runs: \(Self.display([executable])) instead of the \(kind.toolName ?? "") found on this Mac") }
            if let extraArguments, !extraArguments.isEmpty { lines.append("Adds options: " + Self.display(extraArguments)) }
        }
        if let environment, !environment.isEmpty {
            lines += environment.sorted { $0.key < $1.key }.map { "Sets: " + Self.display(["\($0.key)=\($0.value)"]) }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Changes whenever anything that affects what runs, or where text goes, changes.
    var approvalFingerprint: String {
        struct Subject: Encodable {
            var id: String, kind: ProviderKind
            var executable: String?, arguments: [String]?, followUpArguments: [String]?
            var extraArguments: [String]?, environment: [String: String]?, url: String?, continueURL: String?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let subject = Subject(id: id, kind: kind, executable: executable, arguments: arguments,
                              followUpArguments: followUpArguments, extraArguments: extraArguments,
                              environment: environment, url: url, continueURL: continueURL)
        let data = (try? encoder.encode(subject)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Shows invisible characters, so a command can't hide part of itself.
    private static func display(_ words: [String]) -> String {
        words.map { word in
            let visible = word.unicodeScalars.map { scalar -> String in
                switch scalar.properties.generalCategory {
                case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned:
                    "\\u{\(String(scalar.value, radix: 16))}"
                default: String(scalar)
                }
            }.joined()
            return visible.isEmpty || visible.contains(where: { " \"'\\$`".contains($0) }) ? "“\(visible)”" : visible
        }.joined(separator: " ")
    }

    private static func isLocal(_ url: String) -> Bool {
        ["127.0.0.1", "localhost", "::1", "[::1]"].contains(URL(string: url)?.host()?.lowercased() ?? "")
    }
}

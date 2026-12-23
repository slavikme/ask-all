import Foundation

/// The result of reading `@provider` mentions at the start of a prompt.
struct TargetedPrompt: Equatable, Sendable {
    /// nil means everyone.
    var providerIDs: [String]?
    var text: String
    /// Names after `@` that match no enabled provider. The app warns before sending these.
    var unknown: [String] = []
}

enum Targeting {
    /// Only mentions at the very start count, so an email address or `@decorator` later in
    /// the text is never mistaken for one.
    static func parse(_ input: String, providers: [ProviderConfig]) -> TargetedPrompt {
        var rest = Substring(input).drop(while: \.isWhitespace)
        var ids: [String] = []
        var unknown: [String] = []
        while let first = rest.first, first == "@" || first == "＠" {
            let word = rest.dropFirst().prefix { !$0.isWhitespace && $0 != "@" && $0 != "＠" }
            let name = word.trimmingCharacters(in: CharacterSet(charactersIn: ",:;"))
            guard !name.isEmpty else { break }
            if name.lowercased() == "all" {
                ids = providers.map(\.id)
            } else if let match = find(name, in: providers) {
                if !ids.contains(match.id) { ids.append(match.id) }
            } else {
                unknown.append(name)
                break
            }
            rest = rest[word.endIndex...].drop(while: \.isWhitespace)
        }
        let text = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return TargetedPrompt(providerIDs: ids.isEmpty ? nil : ids, text: text, unknown: unknown)
    }

    static func find(_ name: String, in providers: [ProviderConfig]) -> ProviderConfig? {
        let key = normalized(name)
        return providers.first { $0.id == key }
            ?? providers.first { normalized($0.name) == key }
    }

    /// Completes a half-typed mention at the end of the leading mentions, for the Tab key.
    static func complete(_ input: String, providers: [ProviderConfig]) -> String? {
        guard let at = input.lastIndex(where: { $0 == "@" || $0 == "＠" }) else { return nil }
        let partial = input[input.index(after: at)...]
        let before = input[..<at]
        guard !partial.isEmpty, !partial.contains(where: \.isWhitespace),
              before.split(whereSeparator: \.isWhitespace).allSatisfy({ $0.hasPrefix("@") || $0.hasPrefix("＠") })
        else { return nil }
        let key = normalized(String(partial))
        guard let match = providers.first(where: { $0.id.hasPrefix(key) || normalized($0.name).hasPrefix(key) }) else { return nil }
        return before + "@\(match.id) "
    }

    private static func normalized(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }
}

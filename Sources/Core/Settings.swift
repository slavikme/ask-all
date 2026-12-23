import Foundation

enum ProviderKind: String, Codable, Sendable, CaseIterable {
    case claude, grok, codex, ollama, command, page

    /// Built-in kinds that run an official command-line tool.
    var toolName: String? {
        switch self {
        case .claude: "claude"
        case .grok: "grok"
        case .codex: "codex"
        case .ollama: "ollama"
        case .command, .page: nil
        }
    }
}

struct ProviderConfig: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var kind: ProviderKind
    var enabled: Bool
    /// Accent colour as `#RRGGBB`.
    var color: String?
    /// claude, grok, codex, ollama.
    var model: String?
    /// The command for `command` providers, or a replacement tool for built-in ones.
    var executable: String?
    /// `command` only. `{prompt}` is replaced; without it the prompt goes to standard input.
    var arguments: [String]?
    /// `command` only. Used from the second message on. `{session}` is replaced with a UUID.
    var followUpArguments: [String]?
    /// claude, grok, codex: added before the prompt.
    var extraArguments: [String]?
    var environment: [String: String]?
    /// `page`: the address to show, where `{prompt}` is replaced. `ollama`: the server address.
    var url: String?
    /// `command` only. An https link for "Continue in app"; `{prompt}` is replaced.
    var continueURL: String?
    /// Stop after this many seconds without any output.
    var timeoutSeconds: Int?

    static let ollamaDefaultURL = "http://127.0.0.1:11434"
    static let chatGPTURL = "https://chatgpt.com/?q={prompt}"
}

struct HistorySettings: Codable, Equatable, Sendable {
    var enabled = true
    var maxConversations = 50
}

struct AppSettings: Codable, Equatable, Sendable {
    var version = 1
    /// For example `option+shift+space`. An empty string means no shortcut.
    var shortcut = AppSettings.defaultShortcut
    var newChatAfterMinutes = 10
    var cardWidth = 420
    var history = HistorySettings()
    var providers: [ProviderConfig] = ProviderConfig.defaults

    static let defaultShortcut = "option+shift+space"

    var enabledProviders: [ProviderConfig] { providers.filter(\.enabled) }
}

extension ProviderConfig {
    static let claude = ProviderConfig(id: "claude", name: "Claude", kind: .claude, enabled: true, color: "#D97757")
    static let chatGPTPage = ProviderConfig(
        id: "chatgpt", name: "ChatGPT", kind: .page, enabled: true, color: "#10A37F", url: chatGPTURL)
    static let chatGPTCodex = ProviderConfig(id: "codex", name: "ChatGPT (Codex)", kind: .codex, enabled: false, color: "#0E8F9E")
    static let grok = ProviderConfig(id: "grok", name: "Grok", kind: .grok, enabled: true, color: "#5B6CFF")
    static let llama = ProviderConfig(id: "llama", name: "Llama", kind: .ollama, enabled: true, color: "#B45CD6")

    static let defaults = [claude, chatGPTPage, chatGPTCodex, grok, llama]
}

// MARK: - Reading and checking

struct SettingsError: Error, Equatable, LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension AppSettings {
    /// Reads settings strictly: wrong types, unknown keys and impossible values are all errors,
    /// so a typo is reported instead of being ignored.
    static func parse(_ data: Data) throws -> AppSettings {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            let info = (error as NSError).userInfo
            var place = ""
            if let index = info["NSJSONSerializationErrorIndex"] as? Int {
                let line = data.prefix(index).filter { $0 == UInt8(ascii: "\n") }.count + 1
                place = " near line \(line)"
            }
            throw SettingsError("This is not valid JSON\(place).")
        }
        guard let root = object as? [String: Any] else {
            throw SettingsError("The file must contain one JSON object.")
        }
        try checkKeys(root, allowed: ["$schema", "version", "shortcut", "newChatAfterMinutes", "cardWidth", "history", "providers"], at: "")
        if let history = root["history"] as? [String: Any] {
            try checkKeys(history, allowed: ["enabled", "maxConversations"], at: "history")
        }
        for (index, item) in (root["providers"] as? [[String: Any]] ?? []).enumerated() {
            try ProviderConfig.checkKeys(item, at: "providers[\(index)]")
        }

        let settings: AppSettings
        do {
            settings = try JSONDecoder().decode(AppSettings.self, from: data)
        } catch let error as DecodingError {
            throw SettingsError(describe(error))
        }
        try settings.validate()
        return settings
    }

    /// Missing top-level keys fall back to defaults.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let base = AppSettings()
        version = try box.decodeIfPresent(Int.self, forKey: .version) ?? base.version
        shortcut = try box.decodeIfPresent(String.self, forKey: .shortcut) ?? base.shortcut
        newChatAfterMinutes = try box.decodeIfPresent(Int.self, forKey: .newChatAfterMinutes) ?? base.newChatAfterMinutes
        cardWidth = try box.decodeIfPresent(Int.self, forKey: .cardWidth) ?? base.cardWidth
        history = try box.decodeIfPresent(HistorySettings.self, forKey: .history) ?? base.history
        providers = try box.decodeIfPresent([ProviderConfig].self, forKey: .providers) ?? base.providers
    }

    func validate() throws {
        guard version == 1 else { throw SettingsError("version: only version 1 is supported.") }
        if !shortcut.isEmpty { _ = try Shortcut(parsing: shortcut) }
        guard (0...1440).contains(newChatAfterMinutes) else {
            throw SettingsError("newChatAfterMinutes: use a number from 0 to 1440.")
        }
        guard (320...800).contains(cardWidth) else { throw SettingsError("cardWidth: use a number from 320 to 800.") }
        guard (1...1000).contains(history.maxConversations) else {
            throw SettingsError("history.maxConversations: use a number from 1 to 1000.")
        }
        var seen = Set<String>()
        for (index, provider) in providers.enumerated() {
            try provider.validate(at: "providers[\(index)]")
            guard seen.insert(provider.id).inserted else {
                throw SettingsError("providers[\(index)].id: \"\(provider.id)\" is used twice.")
            }
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var object = try JSONSerialization.jsonObject(with: encoder.encode(self)) as? [String: Any] ?? [:]
        object["$schema"] = "./settings.schema.json"
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(UInt8(ascii: "\n"))
        return data
    }

    fileprivate static func checkKeys(_ object: [String: Any], allowed: Set<String>, at path: String) throws {
        if let unknown = object.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw SettingsError("\(path.isEmpty ? "" : path + ": ")\"\(unknown)\" is not a known setting.")
        }
    }

    fileprivate static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context, _ last: CodingKey? = nil) -> String {
            var text = ""
            for key in context.codingPath + (last.map { [$0] } ?? []) {
                if let index = key.intValue { text += "[\(index)]" } else { text += (text.isEmpty ? "" : ".") + key.stringValue }
            }
            return text.isEmpty ? "settings" : text
        }
        switch error {
        case .keyNotFound(let key, let context): return "\(path(context, key)) is missing."
        case .typeMismatch(let type, let context): return "\(path(context)): expected \(friendlyName(type))."
        case .valueNotFound(let type, let context): return "\(path(context)): expected \(friendlyName(type)), found null."
        case .dataCorrupted(let context):
            if context.codingPath.last?.stringValue == "kind" {
                return "\(path(context)): use one of \(ProviderKind.allCases.map(\.rawValue).joined(separator: ", "))."
            }
            return "\(path(context)): this value can't be used."
        @unknown default: return "The settings can't be read."
        }
    }

    private static func friendlyName(_ type: Any.Type) -> String {
        switch type {
        case is String.Type: "text in quotes"
        case is Bool.Type: "true or false"
        case is Int.Type: "a whole number"
        case is [String: Any].Type: "an object in { }"
        default: "\(type)".hasPrefix("Array") ? "a list in [ ]" : "a different type of value"
        }
    }
}

extension ProviderConfig {
    private static let commonKeys: Set<String> = ["id", "name", "kind", "enabled", "color"]

    static func allowedKeys(for kind: ProviderKind?) -> Set<String> {
        switch kind {
        case .claude, .grok, .codex:
            commonKeys.union(["model", "executable", "extraArguments", "environment", "timeoutSeconds"])
        case .ollama: commonKeys.union(["model", "url", "timeoutSeconds"])
        case .command:
            commonKeys.union(["executable", "arguments", "followUpArguments", "environment", "continueURL", "timeoutSeconds"])
        case .page: commonKeys.union(["url"])
        case nil:
            commonKeys.union(["model", "executable", "extraArguments", "environment", "timeoutSeconds",
                              "url", "arguments", "followUpArguments", "continueURL"])
        }
    }

    static func checkKeys(_ object: [String: Any], at path: String) throws {
        let kind = (object["kind"] as? String).flatMap(ProviderKind.init(rawValue:))
        if let unknown = object.keys.sorted().first(where: { !allowedKeys(for: kind).contains($0) }) {
            let known = allowedKeys(for: nil).contains(unknown)
            throw SettingsError(known
                ? "\(path): \"\(unknown)\" can't be used with kind \"\(kind?.rawValue ?? "")\"."
                : "\(path): \"\(unknown)\" is not a known setting.")
        }
    }

    /// Reads one provider definition, for example an imported file.
    static func parse(_ data: Data) throws -> ProviderConfig {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SettingsError("This is not one JSON object that describes a provider.")
        }
        try checkKeys(object, at: "provider")
        do {
            let provider = try JSONDecoder().decode(ProviderConfig.self, from: data)
            try provider.validate(at: "provider")
            return provider
        } catch let error as DecodingError {
            throw SettingsError(AppSettings.describe(error))
        }
    }

    func validate(at path: String) throws {
        guard id.wholeMatch(of: /[a-z0-9][a-z0-9-]{0,31}/) != nil else {
            throw SettingsError("\(path).id: use up to 32 lowercase letters, digits and hyphens.")
        }
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, name.count <= 40, !name.contains(where: \.isNewline) else {
            throw SettingsError("\(path).name: use 1 to 40 characters.")
        }
        if let color, color.wholeMatch(of: /#[0-9A-Fa-f]{6}/) == nil {
            throw SettingsError("\(path).color: use the form #RRGGBB.")
        }
        if let model, !Self.isModelName(model) {
            throw SettingsError("\(path).model: this is not a model name.")
        }
        if let timeoutSeconds, !(5...3600).contains(timeoutSeconds) {
            throw SettingsError("\(path).timeoutSeconds: use a number from 5 to 3600.")
        }
        let allStrings = [executable].compactMap { $0 } + (arguments ?? []) + (followUpArguments ?? [])
            + (extraArguments ?? []) + (environment.map { Array($0.keys) + Array($0.values) } ?? [])
        guard !allStrings.contains(where: { $0.contains("\0") }) else {
            throw SettingsError("\(path): commands can't contain a null character.")
        }
        if let bad = environment?.keys.first(where: { $0.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) == nil }) {
            throw SettingsError("\(path).environment: \"\(bad)\" is not a variable name.")
        }
        if let executable, executable.trimmingCharacters(in: .whitespaces).isEmpty {
            throw SettingsError("\(path).executable: this is empty.")
        }
        switch kind {
        case .command where executable == nil:
            throw SettingsError("\(path).executable is missing.")
        case .page:
            guard let url else { throw SettingsError("\(path).url is missing.") }
            try Self.checkHTTPS(url, at: "\(path).url")
        case .ollama:
            if let url {
                guard let parsed = URL(string: url), ["http", "https"].contains(parsed.scheme), parsed.host() != nil else {
                    throw SettingsError("\(path).url: use an address such as \(Self.ollamaDefaultURL).")
                }
            }
        default: break
        }
        if let continueURL { try Self.checkHTTPS(continueURL, at: "\(path).continueURL") }
    }

    /// Also applied to names a server reports, because they end up in commands.
    static func isModelName(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._:\/\[\]-]{0,127}/) != nil
    }

    private static func checkHTTPS(_ template: String, at path: String) throws {
        // The prompt may only appear after the host, so it can never choose where it is sent.
        let probe = template.replacingOccurrences(of: "{prompt}", with: "x")
        guard let url = URL(string: probe), url.scheme == "https", let host = url.host(), !host.isEmpty else {
            throw SettingsError("\(path): use an https:// address.")
        }
        if let range = template.range(of: "{prompt}") {
            let prefix = template[..<range.lowerBound].dropFirst("https://".count)
            guard prefix.contains(where: { "/?#".contains($0) }) else {
                throw SettingsError("\(path): {prompt} can't be part of the site's name.")
            }
        }
    }

    /// Fills `{prompt}` in, escaping everything that has a meaning in an address.
    static func fill(_ template: String, prompt: String) -> URL? {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\0"..."\u{7F}"))
        allowed.insert(charactersIn: "-._~")
        let escaped = prompt.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: template.replacingOccurrences(of: "{prompt}", with: escaped))
    }
}

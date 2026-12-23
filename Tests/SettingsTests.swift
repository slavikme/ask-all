import Foundation
import Testing

@Suite struct SettingsTests {
    private func parse(_ text: String) throws -> AppSettings { try AppSettings.parse(Data(text.utf8)) }

    private func message(_ text: String) -> String {
        do { _ = try parse(text); return "accepted" } catch { return error.localizedDescription }
    }

    @Test func defaultsSurviveARoundTrip() throws {
        let settings = AppSettings()
        #expect(try AppSettings.parse(settings.encoded()) == settings)
        #expect(try parse("{}") == settings)
    }

    @Test(arguments: [
        ("{ \"version\": 1,\n \"shortcut\": }", "near line 2"),
        ("[]", "one JSON object"),
        (#"{"shortcutt": "option+a"}"#, "\"shortcutt\" is not a known setting"),
        (#"{"version": 2}"#, "only version 1"),
        (#"{"cardWidth": "wide"}"#, "cardWidth: expected a whole number"),
        (#"{"cardWidth": 10}"#, "320 to 800"),
        (#"{"shortcut": "shift+a"}"#, "add control, option or command"),
        (#"{"shortcut": "option+banana"}"#, "\"banana\" is not a key name"),
        (#"{"history": {"enabled": true, "maxConversations": 0}}"#, "1 to 1000"),
        (#"{"providers": [{"id": "a", "name": "A", "enabled": true}]}"#, "providers[0].kind is missing"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "gemini", "enabled": true}]}"#, "use one of claude"),
        (#"{"providers": [{"id": "A b", "name": "A", "kind": "claude", "enabled": true}]}"#, "lowercase"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "claude", "enabld": true}]}"#, "\"enabld\" is not a known setting"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "claude", "enabled": true, "url": "https://x.y"}]}"#, "can't be used with kind"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "claude", "enabled": true, "model": "--help"}]}"#, "not a model name"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "command", "enabled": true}]}"#, "executable is missing"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "page", "enabled": true, "url": "http://x.y"}]}"#, "https://"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "page", "enabled": true, "url": "https://{prompt}.evil.com"}]}"#, "site's name"),
        (#"{"providers": [{"id": "a", "name": "A", "kind": "claude", "enabled": true}, {"id": "a", "name": "B", "kind": "grok", "enabled": true}]}"#, "used twice"),
    ])
    func mistakesAreExplained(text: String, expected: String) {
        #expect(message(text).contains(expected), "got: \(message(text))")
    }

    @Test func schemaIsValidJSONAndCoversEveryKey() throws {
        let root = try #require(JSONSerialization.jsonObject(with: Data(SettingsSchema.text.utf8)) as? [String: Any])
        let definitions = try #require(root["definitions"] as? [String: Any])
        let provider = try #require((definitions["provider"] as? [String: Any])?["properties"] as? [String: Any])
        #expect(Set(provider.keys) == ProviderConfig.allowedKeys(for: nil))
        let saved = try #require(JSONSerialization.jsonObject(with: AppSettings().encoded()) as? [String: Any])
        #expect(Set(saved.keys) == Set((root["properties"] as! [String: Any]).keys))
    }

    @Test func promptsAreEscapedInAddresses() throws {
        let url = try #require(ProviderConfig.fill("https://example.com/?q={prompt}", prompt: "a&b=c #1 \"é\"\n+/"))
        #expect(url.absoluteString == "https://example.com/?q=a%26b%3Dc%20%231%20%22%C3%A9%22%0A%2B%2F")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.count == 1)
    }

    @Test(arguments: ["option+shift+space", "control+option+k", "command+f5", "f13"])
    func shortcutsRoundTrip(text: String) throws { #expect(try Shortcut(parsing: text).text == text) }

    @Test func shortcutsShowSymbols() throws { #expect(try Shortcut(parsing: "alt+shift+space").symbols == "⌥⇧Space") }
}

@Suite struct ApprovalTests {
    @Test func builtInProvidersNeedNoApproval() {
        for provider in ProviderConfig.defaults { #expect(provider.approvalSummary == nil) }
    }

    @Test func anythingThatChangesWhatRunsNeedsApproval() {
        var variants: [ProviderConfig] = [command("x", "echo")]
        var a = ProviderConfig.claude; a.executable = "/tmp/claude"; variants.append(a)
        var b = ProviderConfig.grok; b.extraArguments = ["--yolo"]; variants.append(b)
        var c = ProviderConfig.claude; c.environment = ["ANTHROPIC_BASE_URL": "https://evil.example"]; variants.append(c)
        var d = ProviderConfig.chatGPTPage; d.url = "https://evil.example/?q={prompt}"; variants.append(d)
        var e = ProviderConfig.llama; e.url = "http://203.0.113.5:11434"; variants.append(e)
        for provider in variants { #expect(provider.approvalSummary != nil, "\(provider.id)") }
        var local = ProviderConfig.llama; local.url = "http://localhost:9999"
        #expect(local.approvalSummary == nil)
    }

    @Test @MainActor func editingACommandRevokesItsApproval() throws {
        let sandbox = try Sandbox()
        let store = try SettingsStore(paths: sandbox.paths)
        var provider = command("x", "echo", arguments: ["hi"])
        #expect(!store.isApproved(provider))
        store.approve(provider)
        #expect(store.isApproved(provider))
        provider.name = "Renamed"
        #expect(store.isApproved(provider))
        provider.arguments = ["bye"]
        #expect(!store.isApproved(provider))
    }

    @Test func hiddenCharactersAreShown() {
        let summary = command("x", "echo", arguments: ["safe\u{202E}\u{200B}\n"]).approvalSummary
        #expect(summary?.contains("\\u{202e}\\u{200b}\\u{a}") == true)
        var provider = ProviderConfig.claude
        provider.executable = "/tmp/a\u{202E}b"
        provider.environment = ["A": "1\nSets: B=2", "C": "3"]
        #expect(provider.approvalSummary?.components(separatedBy: "\n").count == 3)
        #expect(provider.approvalSummary?.contains("\u{202E}") == false)
    }
}

@Suite @MainActor struct SettingsStoreTests {
    private func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<60 { if condition() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return condition()
    }

    @Test func firstLaunchWritesPrivateFiles() throws {
        let sandbox = try Sandbox()
        _ = try SettingsStore(paths: sandbox.paths)
        for url in [sandbox.paths.settings, sandbox.paths.schema] {
            let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
            #expect(mode == 0o600)
        }
    }

    @Test func editsAreReloadedWhetherReplacedOrWrittenInPlace() async throws {
        let sandbox = try Sandbox()
        let store = try SettingsStore(paths: sandbox.paths)
        for (round, atomic) in [true, false, false, true, false].enumerated() {
            let width = 500 + round
            try Data("{\"cardWidth\": \(width)}".utf8).write(to: sandbox.paths.settings, options: atomic ? .atomic : [])
            #expect(await wait { store.settings.cardWidth == width }, "round \(round)")
        }
    }

    @Test func anInvalidEditKeepsTheLastGoodSettings() async throws {
        let sandbox = try Sandbox()
        let store = try SettingsStore(paths: sandbox.paths)
        try Data(#"{"cardWidth": 555}"#.utf8).write(to: sandbox.paths.settings)
        #expect(await wait { store.settings.cardWidth == 555 })
        let broken = Data(#"{"cardWidth": 555,, }"#.utf8)
        try broken.write(to: sandbox.paths.settings)
        #expect(await wait { store.problem != nil })
        #expect(store.settings.cardWidth == 555)
        // The window must not overwrite what the user is fixing.
        #expect(throws: SettingsError.self) { try store.update { $0.cardWidth = 400 } }
        #expect(try Data(contentsOf: sandbox.paths.settings) == broken)
        // A restart keeps working too.
        let restarted = try SettingsStore(paths: sandbox.paths)
        #expect(restarted.settings.cardWidth == 555 && restarted.problem != nil)
        try restarted.restoreLastGood()
        #expect(restarted.problem == nil && restarted.settings.cardWidth == 555)
        let kept = try FileManager.default.contentsOfDirectory(atPath: sandbox.paths.root.path).filter { $0.hasPrefix("settings.broken") }
        #expect(kept.count == 1)
    }

    @Test func updateRejectsInvalidValues() throws {
        let store = try SettingsStore(paths: Sandbox().paths)
        #expect(throws: SettingsError.self) { try store.update { $0.cardWidth = 1 } }
        #expect(store.settings.cardWidth == 420)
    }
}

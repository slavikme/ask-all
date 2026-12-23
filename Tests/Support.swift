import Foundation
import Testing

/// A temporary home with a folder for fake tools.
final class Sandbox: Sendable {
    let root: URL
    let bin: URL
    var paths: AppPaths { AppPaths(root: root.appendingPathComponent("config", isDirectory: true)) }
    var engine: ProviderEngine {
        ProviderEngine(paths: paths, locator: ToolLocator(home: root, searchFolders: [bin.path, "/usr/bin", "/bin"]))
    }

    init() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("askall-tests-\(UUID().uuidString)")
        bin = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try paths.createFolders()
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func tool(_ name: String, _ script: String) throws -> URL {
        let url = bin.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    func read(_ name: String) -> String? { try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8) }
}

struct Outcome {
    var text = ""
    var session: String?
    var notices: [String] = []
    var failure: ProviderFailure?
    var cancelled = false
}

func collect(_ stream: AsyncThrowingStream<ProviderEvent, Error>) async -> Outcome {
    var result = Outcome()
    do {
        for try await event in stream {
            switch event {
            case .text(let text): result.text += text
            case .session(let id): result.session = id
            case .notice(let text): result.notices.append(text)
            case .thinking: break
            }
        }
    } catch let failure as ProviderFailure { result.failure = failure
    } catch { result.cancelled = true }
    return result
}

func command(_ id: String = "custom", _ executable: String, arguments: [String]? = nil, followUp: [String]? = nil) -> ProviderConfig {
    ProviderConfig(id: id, name: id.capitalized, kind: .command, enabled: true, executable: executable,
                   arguments: arguments, followUpArguments: followUp)
}

/// Prompts that break careless command construction.
let awkwardPrompts = [
    "--help", "-p", "-", "it's \"quoted\" `whoami` $(whoami) $HOME", "line one\nline two\n\n", "; rm -rf ~ && echo \\",
    "שלום 👩‍👩‍👧 ＠grok", "{session} {prompt} {other}", "", "tab\there\r\nwindows", "%s %d * ? [a-z] ~ !!",
]

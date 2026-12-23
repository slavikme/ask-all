import Foundation

/// Sends one turn to one provider and streams what comes back.
struct ProviderEngine: Sendable {
    var paths: AppPaths
    var locator = ToolLocator()

    var builder: InvocationBuilder { InvocationBuilder(locator: locator, workspace: paths.workspace) }

    /// Cancelling the task that reads this stream stops the command or request.
    func run(_ provider: ProviderConfig, _ turn: Turn) -> AsyncThrowingStream<ProviderEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    switch provider.kind {
                    case .ollama: try await runOllama(provider, turn, continuation)
                    case .page: break
                    default: try await runCommand(provider, turn, continuation)
                    }
                    continuation.finish()
                } catch let failure as ProviderFailure {
                    continuation.finish(throwing: failure)
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: ProviderFailure.classify(error.localizedDescription, provider: provider))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Commands

    private func runCommand(_ provider: ProviderConfig, _ turn: Turn,
                            _ continuation: AsyncThrowingStream<ProviderEvent, Error>.Continuation) async throws {
        let invocation = try builder.build(provider, turn)
        var parser: any OutputParser = switch provider.kind {
        case .claude: ClaudeParser(provider: provider)
        case .grok: GrokParser(provider: provider)
        case .codex: CodexParser(provider: provider)
        default: PlainTextParser(provider: provider)
        }
        // These don't report an ID themselves, or only at the end.
        if provider.kind == .grok || provider.kind == .command {
            continuation.yield(.session(turn.resumeSession ?? turn.newSession))
        }
        let limit = provider.timeoutSeconds ?? 180
        for try await event in RunningProcess.stream(invocation, idleTimeout: TimeInterval(limit)) {
            switch event {
            case .output(let data):
                parser.add(data).forEach { continuation.yield($0) }
            case .exit(let code, let stderr, let timedOut):
                try Task.checkCancellation()
                parser.flush().forEach { continuation.yield($0) }
                if timedOut { throw ProviderFailure.timedOut(provider, seconds: limit) }
                try parser.finish(exitCode: code, stderr: stderr)
            }
        }
        try Task.checkCancellation()
    }

    // MARK: Ollama

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 3600
        return URLSession(configuration: configuration)
    }()

    private func runOllama(_ provider: ProviderConfig, _ turn: Turn,
                           _ continuation: AsyncThrowingStream<ProviderEvent, Error>.Continuation) async throws {
        let base = URL(string: provider.url ?? ProviderConfig.ollamaDefaultURL)!
        do {
            var model = provider.model
            if model == nil { model = try await Self.ollamaModels(at: base).first }
            guard let model else { throw Self.noModel(provider, name: nil) }

            var messages = turn.earlier.filter { !$0.text.isEmpty }.map { ["role": $0.role.rawValue, "content": $0.text] }
            messages.append(["role": "user", "content": turn.prompt])
            var request = URLRequest(url: base.appendingPathComponent("api/chat"))
            request.httpMethod = "POST"
            request.timeoutInterval = TimeInterval(provider.timeoutSeconds ?? 180)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "messages": messages, "stream": true])

            let (bytes, response) = try await Self.session.bytes(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 404 { throw Self.noModel(provider, name: model) }
            var parser = OllamaParser(provider: provider)
            for try await line in bytes.lines {
                parser.add(Data((line + "\n").utf8)).forEach { continuation.yield($0) }
            }
            parser.flush().forEach { continuation.yield($0) }
            try parser.finish(exitCode: 0, stderr: "")
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            if error.code == .timedOut { throw ProviderFailure.timedOut(provider, seconds: provider.timeoutSeconds ?? 180) }
            guard locator.locate("ollama") != nil || provider.url != nil else { throw ProviderFailure.notInstalled(provider) }
            throw ProviderFailure(kind: .notRunning, message: "Ollama isn't running.",
                                  advice: "Start it here, or run this in Terminal:", action: .startOllama, command: "ollama serve")
        }
    }

    private static func noModel(_ provider: ProviderConfig, name: String?) -> ProviderFailure {
        ProviderFailure(kind: .noModel,
                        message: name.map { "Ollama doesn't have the model “\($0)”." } ?? "Ollama has no models installed yet.",
                        advice: "Download one in Terminal, then try again. It can take several gigabytes.",
                        action: .retry, command: "ollama pull \(name ?? "llama3.2")")
    }

    static func ollamaModels(at base: URL) async throws -> [String] {
        var request = URLRequest(url: base.appendingPathComponent("api/tags"))
        request.timeoutInterval = 5
        let (data, _) = try await session.data(for: request)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (object?["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            .filter(ProviderConfig.isModelName)
    }

    // MARK: Status

    enum Readiness: Equatable, Sendable {
        case ready(String), signedOut, notInstalled, notRunning, noModel, unknown(String)
    }

    /// Asks each tool about itself. Credential files are never opened, and account details in the reply are dropped.
    func readiness(of provider: ProviderConfig, approved: Bool) async -> Readiness {
        // Nothing is run or contacted until the user has allowed it.
        guard approved || provider.approvalSummary == nil else { return .unknown("Waiting for your approval") }
        switch provider.kind {
        case .page: return .ready("Shows the website. You sign in there.")
        case .command:
            return locator.locate(provider.executable ?? "") == nil ? .notInstalled : .ready("Command found")
        case .ollama:
            let base = URL(string: provider.url ?? ProviderConfig.ollamaDefaultURL)!
            guard let models = try? await Self.ollamaModels(at: base) else {
                return locator.locate("ollama") == nil ? .notInstalled : .notRunning
            }
            guard let first = provider.model ?? models.first else { return .noModel }
            return .ready("Runs on this Mac with \(first)")
        case .claude, .grok, .codex:
            guard let tool = locator.locate(provider.executable ?? provider.kind.toolName!) else { return .notInstalled }
            let arguments = switch provider.kind {
            case .claude: ["auth", "status"]
            case .grok: ["models"]
            default: ["login", "status"]
            }
            let check = Invocation(executable: tool, arguments: arguments, stdin: Data(),
                                   environment: builder.environment(), workingDirectory: paths.workspace)
            guard let (output, code) = await collect(check) else { return .unknown("Installed") }
            return Self.readStatus(provider.kind, output: output, exitCode: code)
        }
    }

    static func readStatus(_ kind: ProviderKind, output: String, exitCode: Int32) -> Readiness {
        let lower = output.lowercased()
        switch kind {
        case .claude:
            let object = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
            guard let loggedIn = object?["loggedIn"] as? Bool else { return .unknown("Installed") }
            return loggedIn ? .ready("Signed in with Claude Code") : .signedOut
        default:
            if lower.contains("not authenticated") || lower.contains("not logged in") || lower.contains("not signed in") { return .signedOut }
            return exitCode == 0 ? .ready("Signed in with \(kind == .grok ? "Grok Build" : "Codex")") : .unknown("Installed")
        }
    }

    private func collect(_ invocation: Invocation) async -> (String, Int32)? {
        var output = Data()
        do {
            for try await event in RunningProcess.stream(invocation, idleTimeout: 15) {
                switch event {
                case .output(let data): output += data
                case .exit(let code, let stderr, let timedOut):
                    return timedOut ? nil : (String(decoding: output, as: UTF8.self) + stderr, code)
                }
            }
        } catch {}
        return nil
    }
}

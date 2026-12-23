import Foundation

enum ProviderEvent: Equatable, Sendable {
    /// The tool's own ID for this conversation.
    case session(String)
    case thinking
    case text(String)
    /// Something worth knowing that isn't part of the answer.
    case notice(String)
}

/// Splits bytes into lines without ever cutting a character in half.
struct LineSplitter {
    private var buffer = Data()

    mutating func add(_ data: Data) -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(Data(buffer[buffer.startIndex..<end]))
            buffer = Data(buffer[buffer.index(after: end)...])
        }
        return lines
    }

    mutating func flush() -> Data? {
        defer { buffer = Data() }
        return buffer.isEmpty ? nil : buffer
    }
}

/// Reads one tool's output format.
protocol OutputParser {
    mutating func add(_ data: Data) -> [ProviderEvent]
    /// Called once after the tool exits, for output that didn't end with a line break.
    mutating func flush() -> [ProviderEvent]
    /// Called last. Throws if the turn didn't succeed.
    func finish(exitCode: Int32, stderr: String) throws
}

protocol JSONLinesParser: OutputParser {
    var splitter: LineSplitter { get set }
    mutating func handle(_ object: [String: Any]) -> [ProviderEvent]
}

extension JSONLinesParser {
    mutating func add(_ data: Data) -> [ProviderEvent] {
        var events: [ProviderEvent] = []
        for line in splitter.add(data) { events += read(line) }
        return events
    }

    mutating func flush() -> [ProviderEvent] {
        splitter.flush().map { read($0) } ?? []
    }

    /// Lines that aren't JSON objects are ignored: tools sometimes print warnings between events.
    private mutating func read(_ line: Data) -> [ProviderEvent] {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return [] }
        return handle(object)
    }
}

// MARK: - Claude Code, `--output-format stream-json --include-partial-messages`

struct ClaudeParser: JSONLinesParser {
    let provider: ProviderConfig
    var splitter = LineSplitter()
    private var hasText = false
    private var streamedMessages = Set<String>()
    private var currentMessage = ""
    private var error: String?
    private var finished = false
    private var limitResets: Date?

    init(provider: ProviderConfig) { self.provider = provider }

    mutating func handle(_ object: [String: Any]) -> [ProviderEvent] {
        if let parent = object["parent_tool_use_id"], !(parent is NSNull) { return [] }
        switch object["type"] as? String {
        case "system":
            guard object["subtype"] as? String == "init", let id = object["session_id"] as? String else { return [] }
            return [.session(id)]

        case "stream_event":
            guard let event = object["event"] as? [String: Any] else { return [] }
            switch event["type"] as? String {
            case "message_start":
                currentMessage = (event["message"] as? [String: Any])?["id"] as? String ?? ""
            case "content_block_start":
                let block = event["content_block"] as? [String: Any]
                if block?["type"] as? String == "thinking" { return [.thinking] }
                // Separate blocks of text would otherwise run together.
                if block?["type"] as? String == "text", hasText { return [.text("\n\n")] }
            case "content_block_delta":
                let delta = event["delta"] as? [String: Any]
                if delta?["type"] as? String == "thinking_delta" { return [.thinking] }
                if let text = delta?["text"] as? String, !text.isEmpty {
                    hasText = true
                    streamedMessages.insert(currentMessage)
                    return [.text(text)]
                }
            default: break
            }
            return []

        case "assistant":
            // Repeats what was streamed. Needed only when a message arrived without pieces.
            guard let message = object["message"] as? [String: Any],
                  message["model"] as? String != "<synthetic>",
                  !streamedMessages.contains(message["id"] as? String ?? "") else { return [] }
            let text = (message["content"] as? [[String: Any]] ?? [])
                .filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n\n")
            guard !text.isEmpty else { return [] }
            defer { hasText = true }
            return [.text(hasText ? "\n\n" + text : text)]

        case "rate_limit_event":
            let info = object["rate_limit_info"] as? [String: Any]
            if info?["status"] as? String == "rejected", let time = info?["resetsAt"] as? Double {
                limitResets = Date(timeIntervalSince1970: time)
            }
            return []

        case "result":
            finished = true
            let result = object["result"] as? String ?? ""
            if object["is_error"] as? Bool == true {
                let errors = (object["errors"] as? [String] ?? []).joined(separator: "\n")
                error = [errors, result].first { !$0.isEmpty } ?? (object["subtype"] as? String ?? "Unknown error")
                return []
            }
            if !hasText, !result.isEmpty {
                hasText = true
                return [.text(result)]
            }
            return []

        default: return []
        }
    }

    func finish(exitCode: Int32, stderr: String) throws {
        if let error {
            var failure = ProviderFailure.classify(error, provider: provider)
            if failure.kind == .rateLimited, let limitResets {
                failure.advice = "It resets \(limitResets.formatted(date: .abbreviated, time: .shortened))."
            }
            throw failure
        }
        guard finished, hasText else { throw ProviderFailure.classify(stderr, provider: provider) }
    }
}

// MARK: - Grok Build, `--output-format streaming-json`

struct GrokParser: JSONLinesParser {
    let provider: ProviderConfig
    var splitter = LineSplitter()
    private var hasText = false
    private var ended = false
    private var newResponse = false
    private var declined = false
    private var error: String?

    init(provider: ProviderConfig) { self.provider = provider }

    mutating func handle(_ object: [String: Any]) -> [ProviderEvent] {
        switch object["type"] as? String {
        case "thought": return [.thinking]
        case "text":
            guard let text = object["data"] as? String, !text.isEmpty else { return [] }
            let separator = newResponse && hasText ? "\n\n" : ""
            newResponse = false
            hasText = true
            return [.text(separator + text)]
        case "usage":
            newResponse = true
            return []
        case "error":
            error = object["message"] as? String ?? "Unknown error"
            return []
        case "end":
            ended = true
            var events: [ProviderEvent] = (object["sessionId"] as? String).map { [.session($0)] } ?? []
            switch object["stopReason"] as? String {
            case "max_tokens": events.append(.notice("The answer was cut off at the length limit."))
            case "refusal":
                declined = true
                events.append(.notice("Grok declined to answer this."))
            default: break
            }
            return events
        default: return []
        }
    }

    func finish(exitCode: Int32, stderr: String) throws {
        if let error { throw ProviderFailure.classify(error, provider: provider) }
        guard ended, hasText || declined else { throw ProviderFailure.classify(stderr, provider: provider) }
    }
}

// MARK: - Codex, `exec --json`

struct CodexParser: JSONLinesParser {
    let provider: ProviderConfig
    var splitter = LineSplitter()
    private var hasText = false
    private var completed = false
    private var error: String?

    init(provider: ProviderConfig) { self.provider = provider }

    mutating func handle(_ object: [String: Any]) -> [ProviderEvent] {
        switch object["type"] as? String {
        case "thread.started":
            return (object["thread_id"] as? String).map { [.session($0)] } ?? []
        case "turn.started": return [.thinking]
        case "item.completed":
            guard let item = object["item"] as? [String: Any], item["type"] as? String == "agent_message",
                  let text = item["text"] as? String, !text.isEmpty else { return [] }
            defer { hasText = true }
            return [.text(hasText ? "\n\n" + text : text)]
        case "turn.completed":
            completed = true
            return []
        case "turn.failed":
            error = (object["error"] as? [String: Any])?["message"] as? String ?? "The turn failed."
            return []
        case "error":
            // Codex also reports reconnects this way, so it only counts if the turn never completes.
            error = object["message"] as? String ?? error
            return []
        default: return []
        }
    }

    func finish(exitCode: Int32, stderr: String) throws {
        guard completed, hasText else { throw ProviderFailure.classify(error ?? stderr, provider: provider) }
    }
}

// MARK: - Plain text, for custom commands

struct PlainTextParser: OutputParser {
    let provider: ProviderConfig
    private var pending = Data()
    private var hasText = false

    init(provider: ProviderConfig) { self.provider = provider }

    mutating func add(_ data: Data) -> [ProviderEvent] {
        pending.append(data)
        // Hold back a character or colour code that is still arriving.
        var end = pending.endIndex
        let tail = pending.suffix(3)
        if let lead = tail.lastIndex(where: { $0 & 0xC0 == 0xC0 }) {
            let length = pending[lead] >= 0xF0 ? 4 : pending[lead] >= 0xE0 ? 3 : 2
            if pending.distance(from: lead, to: pending.endIndex) < length { end = lead }
        }
        if let escape = pending[..<end].suffix(32).lastIndex(of: 0x1B),
           !pending[escape..<end].dropFirst(2).contains(where: { (0x40...0x7E).contains($0) }) {
            end = escape
        }
        let ready = pending[..<end]
        pending = Data(pending[end...])
        return emit(Data(ready))
    }

    mutating func flush() -> [ProviderEvent] {
        defer { pending = Data() }
        return emit(pending)
    }

    func finish(exitCode: Int32, stderr: String) throws {
        guard exitCode == 0 else {
            throw ProviderFailure.classify(stderr.isEmpty ? "The command ended with code \(exitCode)." : stderr, provider: provider)
        }
        guard hasText else { throw ProviderFailure.classify(stderr, provider: provider) }
    }

    private mutating func emit(_ data: Data) -> [ProviderEvent] {
        let text = TerminalText.strip(String(decoding: data, as: UTF8.self))
        guard !text.isEmpty else { return [] }
        if text.contains(where: { !$0.isWhitespace }) { hasText = true }
        return [.text(text)]
    }
}

// MARK: - Ollama, `/api/chat`

struct OllamaParser: JSONLinesParser {
    let provider: ProviderConfig
    var splitter = LineSplitter()
    private var hasText = false
    private var done = false
    private var error: String?

    init(provider: ProviderConfig) { self.provider = provider }

    mutating func handle(_ object: [String: Any]) -> [ProviderEvent] {
        if let message = object["error"] as? String {
            error = message
            return []
        }
        var events: [ProviderEvent] = []
        if let message = object["message"] as? [String: Any] {
            if let thinking = message["thinking"] as? String, !thinking.isEmpty { events.append(.thinking) }
            if let text = message["content"] as? String, !text.isEmpty {
                hasText = true
                events.append(.text(text))
            }
        }
        if object["done"] as? Bool == true {
            done = true
            if object["done_reason"] as? String == "length" { events.append(.notice("The answer was cut off at the length limit.")) }
        }
        return events
    }

    func finish(exitCode: Int32, stderr: String) throws {
        if let error { throw ProviderFailure.classify(error, provider: provider) }
        guard done, hasText else { throw ProviderFailure.classify("", provider: provider) }
    }
}

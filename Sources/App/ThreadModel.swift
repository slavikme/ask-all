import Foundation
import Observation

/// One card: a provider and its side of the conversation.
@MainActor @Observable
final class ThreadModel: Identifiable {
    var provider: ProviderConfig
    /// False for cards from history whose provider was removed or switched off.
    var isAvailable = true
    var messages: [ChatMessage] = []
    private(set) var isRunning = false
    private(set) var isThinking = false
    private(set) var startedAt: Date?
    /// Sent while an answer was still arriving. They go out in order once it is done.
    private(set) var queued: [String] = []
    var sessionID: String?
    /// Feedback about a card button, such as a failed hand-off.
    var cardNotice: String?

    /// The first model this card's Ollama server offered, used when none is set.
    var detectedModel: String?

    /// For `page` providers.
    var page: PageController?
    var pageFollowUp: String?

    nonisolated let id: String
    /// Asked each time something is about to run, because the settings can change while a message waits.
    @ObservationIgnored var isApproved: (ProviderConfig) -> Bool = { _ in false }
    @ObservationIgnored var onActivity: () -> Void = {}
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pendingText = ""
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    init(provider: ProviderConfig) {
        self.provider = provider
        id = provider.id
    }

    var lastAnswer: ChatMessage? { messages.last { $0.role == .assistant && !$0.text.isEmpty } }
    var firstPrompt: String? { messages.first { $0.role == .user }?.text }
    var failure: ProviderFailure? { messages.last?.failure }

    func send(_ prompt: String, engine: ProviderEngine) {
        if isRunning {
            queued.append(prompt)
            return
        }
        cardNotice = nil
        let earlier = messages
        messages.append(ChatMessage(role: .user, text: prompt))
        guard isApproved(provider) else {
            messages.append(ChatMessage(role: .assistant, text: "", failure: .needsApproval(provider)))
            onActivity()
            return
        }
        messages.append(ChatMessage(role: .assistant, text: ""))
        let turn = Turn(prompt: prompt, earlier: earlier, resumeSession: sessionID)
        let started = Date()
        isRunning = true
        isThinking = true
        startedAt = started
        onActivity()

        task = Task { [weak self, provider] in
            var session: String?
            var failure: ProviderFailure?
            var stopped = false
            do {
                for try await event in engine.run(provider, turn) {
                    guard let self else { return }
                    switch event {
                    case .session(let id): session = id
                    case .thinking: isThinking = true
                    case .text(let text): append(text)
                    case .notice(let text): editLast { $0.notice = text }
                    }
                }
                stopped = Task.isCancelled
            } catch let error as ProviderFailure { failure = error
            } catch { stopped = true }
            self?.finish(session: session, failure: failure, stopped: stopped || Task.isCancelled, started: started, engine: engine)
        }
    }

    private func finish(session: String?, failure: ProviderFailure?, stopped: Bool, started: Date, engine: ProviderEngine) {
        flush()
        editLast {
            $0.seconds = Date().timeIntervalSince(started)
            $0.stopped = stopped
            $0.failure = stopped ? nil : failure
        }
        // Only a finished turn proves the tool has the conversation.
        if failure == nil, !stopped, let session { sessionID = session }
        if failure?.kind == .sessionLost { sessionID = nil }
        isRunning = false
        isThinking = false
        startedAt = nil
        task = nil
        onActivity()
        if failure == nil, !stopped, isAvailable, !queued.isEmpty {
            send(queued.removeFirst(), engine: engine)
        } else {
            queued = []
        }
    }

    func stop() {
        queued = []
        task?.cancel()
    }

    func retry(engine: ProviderEngine) {
        guard !isRunning, isAvailable, let index = messages.lastIndex(where: { $0.role == .user }) else { return }
        let prompt = messages[index].text
        messages.removeSubrange(index...)
        send(prompt, engine: engine)
    }

    // MARK: Streaming

    /// Tools can send hundreds of small pieces a second. Showing them in batches keeps scrolling smooth.
    private func append(_ text: String) {
        isThinking = false
        pendingText += text
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            self?.flush()
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        guard !pendingText.isEmpty else { return }
        let text = pendingText
        pendingText = ""
        editLast { $0.text += text }
    }

    private func editLast(_ change: (inout ChatMessage) -> Void) {
        guard let index = messages.indices.last, messages[index].role == .assistant else { return }
        change(&messages[index])
    }

    #if DEBUG
    /// For screenshots: looks busy without running anything.
    func pretendToRun(thinking: Bool) {
        isRunning = true
        isThinking = thinking
        startedAt = Date(timeIntervalSinceNow: -3)
    }
    #endif
}

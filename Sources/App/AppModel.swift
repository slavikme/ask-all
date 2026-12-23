import AppKit
import Observation

/// Everything the interface shows, and what its buttons do.
@MainActor @Observable
final class AppModel {
    enum Screen { case chat, history }

    @ObservationIgnored let store: SettingsStore
    @ObservationIgnored var engine: ProviderEngine
    @ObservationIgnored let history: HistoryStore

    private(set) var settings: AppSettings
    private(set) var settingsProblem: String?
    private(set) var state: AppState

    var draft = "" { didSet { if draft != oldValue { warning = nil } } }
    private(set) var warning: String?
    private(set) var threads: [ThreadModel] = []
    var screen = Screen.chat
    /// Whether the panel is on screen. Drives its entrance.
    var isPresented = false
    var isPinned = false
    private(set) var savedConversations: [ConversationRecord] = []
    private(set) var readiness: [String: ProviderEngine.Readiness] = [:]
    var shortcutProblem: String?

    /// Changing these moves the keyboard focus.
    private(set) var focusMain = 0
    private(set) var focusedCard: String?
    private(set) var focusCard = 0

    @ObservationIgnored private var conversationID = UUID()
    @ObservationIgnored private var createdAt = Date()
    @ObservationIgnored private(set) var lastActivity = Date()
    @ObservationIgnored private var sentPrompts: [String] = []
    @ObservationIgnored private var recallIndex: Int?
    @ObservationIgnored private var ollama: Task<Void, Never>?

    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var hidePanel: () -> Void = {}
    @ObservationIgnored var settingsChanged: () -> Void = {}
    /// Lets the shortcut recorder receive the current shortcut's keys.
    @ObservationIgnored var pauseShortcut: (Bool) -> Void = { _ in }

    init(store: SettingsStore, engine: ProviderEngine? = nil) {
        self.store = store
        self.engine = engine ?? ProviderEngine(paths: store.paths)
        history = HistoryStore(folder: store.paths.history)
        settings = store.settings
        settingsProblem = store.problem
        state = store.state
        sentPrompts = history.load().reversed().compactMap { $0.threads.first?.messages.first?.text }
        store.onChange = { [weak self] in self?.storeChanged() }
    }

    /// Reading `state` lets a view that shows this notice when it changes. The store itself isn't observed.
    func isApproved(_ provider: ProviderConfig) -> Bool {
        _ = state
        return store.isApproved(provider)
    }

    private func storeChanged() {
        let before = settings.providers.map(\.approvalFingerprint)
        settings = store.settings
        settingsProblem = store.problem
        state = store.state
        for thread in threads { refresh(thread) }
        // A provider may have been added or changed in the file while its status is on screen.
        if !readiness.isEmpty, settings.providers.map(\.approvalFingerprint) != before { checkReadiness() }
        settingsChanged()
    }

    private func refresh(_ thread: ThreadModel) {
        let current = settings.providers.first { $0.id == thread.id && $0.kind == thread.provider.kind }
        thread.isAvailable = current?.enabled == true
        if let current {
            if current.url != thread.provider.url { thread.detectedModel = nil }
            thread.provider = current
        }
    }

    var providers: [ProviderConfig] { settings.enabledProviders }
    var isExpanded: Bool { !threads.isEmpty || screen == .history }
    var isBusy: Bool { threads.contains(where: \.isRunning) }

    var target: TargetedPrompt { Targeting.parse(draft, providers: providers) }

    /// Adds or removes a provider from the mentions at the start of the draft.
    func toggleMention(_ provider: ProviderConfig) {
        var ids = target.providerIDs ?? []
        if let index = ids.firstIndex(of: provider.id) { ids.remove(at: index) } else { ids.append(provider.id) }
        let text = target.text
        draft = ids.map { "@\($0) " }.joined() + text
        focusMain += 1
    }

    // MARK: Sending

    func submit() {
        let target = self.target
        guard !target.text.isEmpty else { return }
        guard !providers.isEmpty else {
            warning = "No provider is switched on. Turn one on in Settings."
            return
        }
        // A mistyped name must not quietly send a private question to everyone.
        if let name = target.unknown.first, warning == nil {
            let everyone = target.providerIDs == nil ? "everyone" : "the providers named before it"
            warning = "There's no provider called “\(name)”. Press Return again to send this to \(everyone)."
            return
        }
        if threads.isEmpty {
            conversationID = UUID()
            createdAt = Date()
        }
        let receivers = target.providerIDs.map { ids in providers.filter { ids.contains($0.id) } } ?? providers
        for provider in receivers { send(target.text, to: thread(for: provider)) }
        sentPrompts.removeAll { $0 == draft }
        sentPrompts.append(draft)
        recallIndex = nil
        draft = ""
        screen = .chat
    }

    func send(_ text: String, to thread: ThreadModel) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, thread.isAvailable else { return }
        if thread.provider.kind == .page {
            sendToPage(text, thread)
        } else {
            thread.send(text, engine: engine)
            if thread.provider.kind == .ollama, thread.provider.model == nil { findOllamaModel(for: thread) }
        }
    }

    private func findOllamaModel(for thread: ThreadModel) {
        let provider = thread.provider
        guard store.isApproved(provider) else { return }
        let base = URL(string: provider.url ?? ProviderConfig.ollamaDefaultURL)!
        Task {
            let model = try? await ProviderEngine.ollamaModels(at: base).first
            if thread.provider.url == provider.url { thread.detectedModel = model }
        }
    }

    /// The first message is part of the page's address. After that the user operates the page,
    /// and the app offers the text to paste. It never types into the page or reads from it.
    private func sendToPage(_ text: String, _ thread: ThreadModel) {
        thread.cardNotice = nil
        thread.messages.append(ChatMessage(role: .user, text: text))
        defer { touched() }
        guard store.isApproved(thread.provider) else {
            thread.messages.append(ChatMessage(role: .assistant, text: "", failure: .needsApproval(thread.provider)))
            return
        }
        thread.messages.removeAll { $0.failure != nil }
        guard thread.page == nil else {
            thread.pageFollowUp = text
            return
        }
        let template = thread.provider.url ?? ""
        let fits = template.contains("{prompt}") && text.utf8.count <= 4000
        thread.page = PageController(url: ProviderConfig.fill(template, prompt: fits ? text : ""))
        thread.pageFollowUp = fits ? nil : text
    }

    private func thread(for provider: ProviderConfig) -> ThreadModel {
        if let existing = threads.first(where: { $0.id == provider.id }) { return existing }
        let thread = ThreadModel(provider: provider)
        thread.onActivity = { [weak self] in self?.touched() }
        thread.isApproved = { [weak self] in self?.store.isApproved($0) ?? false }
        let order = settings.providers.map(\.id)
        let position = order.firstIndex(of: provider.id) ?? order.count
        let index = threads.firstIndex { (order.firstIndex(of: $0.id) ?? order.count) > position } ?? threads.count
        threads.insert(thread, at: index)
        return thread
    }

    func retry(_ thread: ThreadModel) {
        guard thread.isAvailable else { return }
        if thread.provider.kind == .page {
            guard let prompt = thread.messages.last(where: { $0.role == .user })?.text else { return }
            thread.messages.removeAll()
            thread.page = nil
            sendToPage(prompt, thread)
        } else {
            thread.retry(engine: engine)
        }
    }

    func stopAll() { threads.forEach { $0.stop() } }

    func newChat() {
        stopAll()
        threads = []
        screen = .chat
        draft = ""
        focusMain += 1
    }

    /// Called just before the panel appears.
    func prepareToShow() {
        let quiet = Date().timeIntervalSince(lastActivity) >= Double(settings.newChatAfterMinutes) * 60
        if !threads.isEmpty, !isBusy, quiet { newChat() }
        screen = .chat
        focusMain += 1
    }

    func recall(_ step: Int) -> Bool {
        guard !sentPrompts.isEmpty else { return false }
        guard draft.isEmpty || recallIndex.map({ sentPrompts.indices.contains($0) && sentPrompts[$0] == draft }) == true else { return false }
        let next = (recallIndex ?? sentPrompts.count) + step
        if next >= sentPrompts.count {
            guard recallIndex != nil else { return false }
            recallIndex = nil
            draft = ""
        } else {
            recallIndex = max(0, next)
            draft = sentPrompts[recallIndex!]
        }
        return true
    }

    func prepareFocusMain() { focusMain += 1 }

    func focus(card index: Int) {
        guard threads.indices.contains(index) else { return }
        focusedCard = threads[index].id
        focusCard += 1
    }

    // MARK: History

    private func touched() {
        lastActivity = Date()
        guard settings.history.enabled, !threads.isEmpty else { return }
        let title = threads.compactMap(\.firstPrompt).first ?? ""
        let record = ConversationRecord(
            id: conversationID, createdAt: createdAt, updatedAt: lastActivity, title: String(title.prefix(120)),
            threads: threads.map {
                ThreadRecord(providerID: $0.id, providerName: $0.provider.name, kind: $0.provider.kind, sessionID: $0.sessionID,
                             messages: $0.messages, pageURL: $0.page?.currentURL?.absoluteString)
            })
        do { try history.save(record, keeping: settings.history.maxConversations) } catch {
            warning = "This chat couldn't be saved to history: \(error.localizedDescription)"
        }
    }

    func showHistory() {
        savedConversations = history.load()
        screen = .history
    }

    func open(_ record: ConversationRecord) {
        stopAll()
        conversationID = record.id
        createdAt = record.createdAt
        threads = record.threads.map { saved in
            let provider = settings.providers.first { $0.id == saved.providerID && $0.kind == saved.kind }
                ?? ProviderConfig(id: saved.providerID, name: saved.providerName, kind: saved.kind, enabled: false)
            let thread = ThreadModel(provider: provider)
            thread.onActivity = { [weak self] in self?.touched() }
            thread.isApproved = { [weak self] in self?.store.isApproved($0) ?? false }
            thread.messages = saved.messages
            // An answer that was cut off by quitting is shown as stopped.
            if let last = thread.messages.indices.last, thread.messages[last].role == .assistant,
               thread.messages[last].seconds == nil, thread.messages[last].failure == nil {
                thread.messages[last].stopped = true
            }
            thread.sessionID = saved.sessionID
            thread.isAvailable = provider.enabled
            if saved.kind == .page, provider.enabled, store.isApproved(provider) {
                // Loading the original address again would send the first message a second time.
                let template = provider.url.flatMap { ProviderConfig.fill($0, prompt: "") }
                let savedURL = saved.pageURL.flatMap(URL.init(string:))
                let isSafe = savedURL?.scheme == "https" && savedURL?.query() == nil && savedURL?.host() == template?.host()
                thread.page = PageController(url: isSafe ? savedURL : template)
            }
            return thread
        }
        lastActivity = Date()
        screen = .chat
        focusMain += 1
    }

    func delete(_ record: ConversationRecord) {
        try? history.delete(record.id)
        savedConversations = history.load()
        if record.id == conversationID { conversationID = UUID() }
    }

    func clearHistory() throws {
        try history.clear()
        savedConversations = history.load()
        sentPrompts = []
        conversationID = UUID()
    }

    var historyCount: Int { history.load().count }

    // MARK: Card actions

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func copyAll() {
        let parts = threads.compactMap { thread in thread.lastAnswer.map { "## \(thread.provider.name)\n\n\($0.text)" } }
        guard !parts.isEmpty else { return }
        let question = threads.compactMap { $0.messages.last { $0.role == .user }?.text }.first ?? ""
        copy("# \(question)\n\n" + parts.joined(separator: "\n\n"))
    }

    func handoff(for thread: ThreadModel) -> Handoff {
        Handoff.plan(for: thread.provider, session: thread.sessionID, pageURL: thread.page?.currentURL,
                     firstPrompt: thread.firstPrompt, model: thread.provider.model ?? thread.detectedModel,
                     approved: store.isApproved(thread.provider), builder: engine.builder)
    }

    func continueInApp(_ thread: ThreadModel) {
        let plan = handoff(for: thread)
        if plan.copiesConversation { copy(Transcript.markdown(thread.messages, provider: thread.provider.name)) }
        switch plan.step {
        case .unavailable: thread.cardNotice = plan.explanation
        case .open(let url):
            NSWorkspace.shared.open(url)
            hidePanel()
        case .terminal(let script):
            openInTerminal(script, thread)
        case .run(let invocation):
            thread.cardNotice = "Opening…"
            Task {
                var problem: String?
                do {
                    for try await event in RunningProcess.stream(invocation, idleTimeout: 60) {
                        if case .exit(let code, let stderr, _) = event, code != 0 {
                            problem = TerminalText.strip(stderr).trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                } catch { problem = error.localizedDescription }
                thread.cardNotice = problem.map { "It couldn't be opened. \($0.prefix(200))" }
                if problem == nil { hidePanel() }
            }
        }
    }

    private func openInTerminal(_ script: String, _ thread: ThreadModel?) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(Branding.name)-\(UUID().uuidString.prefix(8)).command")
        do {
            try Data(script.utf8).write(to: file, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            guard NSWorkspace.shared.open(file) else { throw SettingsError("Terminal didn't open.") }
            hidePanel()
        } catch { thread?.cardNotice = error.localizedDescription }
    }

    func perform(_ action: ProviderFailure.Action, for thread: ThreadModel) {
        switch action {
        case .retry: retry(thread)
        case .openSettings: openSettings()
        case .signIn: signIn(thread.provider, thread)
        case .startOllama: startOllama(thenRetry: thread)
        }
    }

    func signIn(_ provider: ProviderConfig, _ thread: ThreadModel? = nil) {
        guard let script = Handoff.signIn(provider, approved: store.isApproved(provider), builder: engine.builder) else { return }
        openInTerminal(script, thread)
    }

    /// Runs `ollama serve` until the app quits.
    func startOllama(thenRetry thread: ThreadModel? = nil) {
        guard let tool = engine.locator.locate("ollama") else { return }
        let server = Invocation(executable: tool, arguments: ["serve"], stdin: Data(),
                                environment: engine.builder.environment(), workingDirectory: store.paths.workspace)
        ollama?.cancel()
        ollama = Task {
            do { for try await _ in RunningProcess.stream(server, idleTimeout: .greatestFiniteMagnitude) {} } catch {}
        }
        thread?.cardNotice = "Starting Ollama…"
        Task {
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(250))
                if (try? await ProviderEngine.ollamaModels(at: URL(string: ProviderConfig.ollamaDefaultURL)!)) != nil {
                    thread?.cardNotice = nil
                    if let thread { retry(thread) }
                    checkReadiness()
                    return
                }
            }
            thread?.cardNotice = "Ollama didn't start. Try running “ollama serve” in Terminal."
        }
    }

    // MARK: Settings

    func checkReadiness() {
        for provider in settings.providers {
            Task {
                readiness[provider.id] = await engine.readiness(of: provider, approved: store.isApproved(provider))
            }
        }
    }

    /// Returns an explanation if the change couldn't be saved.
    @discardableResult
    func change(_ edit: (inout AppSettings) -> Void) -> String? {
        do { try store.update(edit); return nil } catch { return error.localizedDescription }
    }

    @discardableResult
    func edit(_ id: String, _ change: (inout ProviderConfig) -> Void) -> String? {
        self.change { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == id }) else { return }
            change(&settings.providers[index])
        }
    }

    #if DEBUG
    /// Fills in finished cards for screenshots.
    func stage(_ staged: [ThreadModel], saved: [ConversationRecord] = [], readiness: [String: ProviderEngine.Readiness] = [:]) {
        threads = staged
        savedConversations = saved
        self.readiness = readiness
    }
    #endif
}

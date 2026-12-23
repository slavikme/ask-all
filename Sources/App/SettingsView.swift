import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var model: AppModel
    @State var tab = "providers"

    var body: some View {
        VStack(spacing: 0) {
            if let problem = model.settingsProblem { BrokenFileBanner(problem: problem, model: model) }
            TabView(selection: $tab) {
                Tab("Providers", systemImage: "square.stack.3d.up", value: "providers") { ProvidersPane(model: model) }
                Tab("General", systemImage: "gearshape", value: "general") { GeneralPane(model: model) }
                Tab("History", systemImage: "clock", value: "history") { HistoryPane(model: model) }
            }
            .padding(.top, 8)
        }
        .frame(minWidth: 760, minHeight: 560)
    }
}

private struct BrokenFileBanner: View {
    var problem: String
    var model: AppModel
    @State private var failure: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("The settings file can't be used, so your last good settings are active.").fontWeight(.medium)
                Text(failure ?? problem).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open File") { NSWorkspace.shared.open(model.store.paths.settings) }
            Button("Restore Last Good") { do { try model.store.restoreLastGood() } catch { failure = error.localizedDescription } }
        }
        .font(.system(size: 12)).padding(12).background(Color.orange.opacity(0.12))
    }
}

// MARK: - Providers

private struct ProvidersPane: View {
    var model: AppModel
    @State private var selection: String?
    @State private var draft: ProviderDraft?
    @State private var problem: String?
    @State private var isImporting = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.settings.providers) { provider in
                        HStack(spacing: 9) {
                            ProviderBadge(provider: provider)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(provider.name).lineLimit(1)
                                ReadinessLabel(provider: provider, model: model)
                            }
                            Spacer()
                            Toggle("Use \(provider.name)", isOn: Binding(
                                get: { provider.enabled }, set: { value in problem = model.edit(provider.id) { $0.enabled = value } }))
                                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                        }
                        .padding(.vertical, 3).tag(provider.id)
                    }
                    .onMove { from, to in problem = model.change { $0.providers.move(fromOffsets: from, toOffset: to) } }
                }
                Divider()
                HStack {
                    Menu("Add") {
                        Button("Command…") { draft = ProviderDraft(kind: .command) }
                        Button("Website…") { draft = ProviderDraft(kind: .page) }
                        Button("Import from File…") { isImporting = true }
                    }
                    .fixedSize()
                    Spacer()
                    Text("Drag to reorder").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(9)
            }
            .frame(width: 285)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    if let provider = model.settings.providers.first(where: { $0.id == selection }) {
                        ProviderDetail(provider: provider, model: model, problem: $problem) { draft = ProviderDraft(provider) }.id(provider)
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear {
            model.checkReadiness()
            if selection == nil {
                selection = (model.settings.enabledProviders.first { !model.store.isApproved($0) } ?? model.settings.providers.first)?.id
            }
        }
        .sheet(item: $draft) { ProviderEditor(draft: $0, model: model) { selection = $0 } }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                var provider = try ProviderConfig.parse(Data(contentsOf: url))
                guard !model.settings.providers.contains(where: { $0.id == provider.id }) else {
                    throw SettingsError("There is already a provider with the ID “\(provider.id)”.")
                }
                // Imported providers start switched off and unapproved.
                provider.enabled = false
                problem = model.change { $0.providers.append(provider) }
                selection = provider.id
            } catch { problem = error.localizedDescription }
        }
    }
}

struct ReadinessLabel: View {
    var provider: ProviderConfig
    var model: AppModel

    private var status: (String, Color) {
        if !model.store.isApproved(provider) { return ("Needs your approval", .orange) }
        return switch model.readiness[provider.id] {
        case .ready(let text): (text, .green)
        case .signedOut: ("Not signed in", .orange)
        case .notInstalled: ("Not installed", .secondary)
        case .notRunning: ("Installed, not running", .orange)
        case .noModel: ("No models installed", .orange)
        case .unknown(let text): (text, .secondary)
        case nil: ("Checking…", .secondary)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(status.1).frame(width: 6, height: 6)
            Text(status.0).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

extension ProviderConfig {
    /// How this provider is reached, in words.
    var routeExplanation: String {
        switch kind {
        case .claude: "Uses Claude Code, Anthropic's command-line tool, with the account you signed in to there. Tools, file access and your personal instructions are off."
        case .grok: "Uses Grok Build, xAI's command-line tool, with the account you signed in to there. Tools, file access and your personal instructions are off."
        case .codex: "Uses Codex, OpenAI's command-line tool, with your ChatGPT sign-in. Its sandbox is read-only."
        case .ollama: "Talks to Ollama on this Mac. With a local model, nothing leaves your Mac."
        case .command: "Runs a command you added and shows what it prints."
        case .page where url == Self.chatGPTURL:
            "Shows chatgpt.com in the card and passes your first message in the address. OpenAI's terms don't allow apps to read answers from its site, so you type follow-ups in the page yourself. For full cards, install Codex and turn on “ChatGPT (Codex)”."
        case .page: "Shows this website in the card for you to use."
        }
    }

    var continueExplanation: String {
        switch kind {
        case .claude: "Opens the same conversation in the Claude app's Code tab."
        case .grok: "Opens the same conversation in Grok Build, in Terminal."
        case .codex: "Opens the same conversation in Codex, in Terminal."
        case .ollama: "Starts a new Ollama chat in Terminal, with the conversation copied so you can paste it."
        case .page: "Opens the page in your browser. It's the same chat if you're signed in to the same account there."
        case .command: continueURL == nil ? "Not available. Add a link to turn it on." : "Opens your link with your first message."
        }
    }
}

private struct ProviderDetail: View {
    var provider: ProviderConfig
    var model: AppModel
    @Binding var problem: String?
    var onEdit: () -> Void
    @State private var name = ""
    @State private var modelName = ""
    @State private var isConfirmingRemoval = false

    private var isBuiltIn: Bool { ProviderConfig.defaults.contains { $0.id == provider.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ProviderBadge(provider: provider, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.name).font(.title3.weight(.semibold))
                    Text("Ask only this one with @\(provider.id)").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            if let summary = provider.approvalSummary { approval(summary) }
            section("How it works", provider.routeExplanation)
            section("Continue in app", provider.continueExplanation)
            nextStep
            Form {
                TextField("Name", text: $name).onSubmit(save)
                if [.claude, .grok, .codex, .ollama].contains(provider.kind) {
                    TextField("Model", text: $modelName, prompt: Text(provider.kind == .ollama ? "First installed model" : "The tool's default")).onSubmit(save)
                }
            }
            .frame(maxWidth: 380)
            HStack {
                Button("Save", action: save).disabled(name == provider.name && modelName == provider.model ?? "")
                if provider.kind == .command || provider.kind == .page { Button("Edit…", action: onEdit) }
                Spacer()
                Button("Remove…", role: .destructive) { isConfirmingRemoval = true }
            }
        }
        .onAppear {
            name = provider.name
            modelName = provider.model ?? ""
        }
        .confirmationDialog("Remove \(provider.name)?", isPresented: $isConfirmingRemoval) {
            Button("Remove", role: .destructive) { problem = model.change { $0.providers.removeAll { $0.id == provider.id } } }
        } message: {
            Text(isBuiltIn ? "To hide it, switch it off instead. A removed built-in provider has to be added back in the settings file." : "Its settings are deleted. Past chats stay in history.")
        }
    }

    private func save() {
        problem = model.edit(provider.id) {
            $0.name = name.trimmingCharacters(in: .whitespaces)
            let trimmed = modelName.trimmingCharacters(in: .whitespaces)
            $0.model = trimmed.isEmpty ? nil : trimmed
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).fontWeight(.medium)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
    }

    @ViewBuilder private func approval(_ summary: String) -> some View {
        let isApproved = model.store.isApproved(provider)
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(isApproved ? "You allowed this" : "Check this before you allow it").fontWeight(.medium)
            } icon: {
                Image(systemName: isApproved ? "checkmark.shield" : "exclamationmark.shield.fill").foregroundStyle(isApproved ? .green : .orange)
            }
            Text(verbatim: summary).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if !isApproved {
                Text("It runs as you, with access to your files. Allow it only if you know what it does.").font(.system(size: 12)).foregroundStyle(.secondary)
                Button("Allow") {
                    model.store.approve(provider)
                    model.checkReadiness()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(isApproved ? Theme.well : Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder private var nextStep: some View {
        switch model.readiness[provider.id] {
        case .signedOut:
            HStack {
                Button("Sign In in Terminal") { model.signIn(provider) }
                Button("Check Again") { model.checkReadiness() }
            }
        case .notRunning: Button("Start Ollama") { model.startOllama() }
        case .noModel:
            HStack {
                Text(verbatim: "ollama pull llama3.2").font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                Button("Copy") { model.copy("ollama pull llama3.2") }
                Button("Check Again") { model.checkReadiness() }
            }
        case .notInstalled: Button("Check Again") { model.checkReadiness() }
        default: EmptyView()
        }
    }
}

/// Form values for a custom provider.
struct ProviderDraft: Identifiable {
    let id = UUID()
    var original: ProviderConfig?
    var kind: ProviderKind
    var name = ""
    var executable = ""
    var arguments = ""
    var followUp = ""
    var url = "https://"
    var continueURL = ""

    init(kind: ProviderKind) { self.kind = kind }

    init(_ provider: ProviderConfig) {
        original = provider
        kind = provider.kind
        name = provider.name
        executable = provider.executable ?? ""
        arguments = (provider.arguments ?? []).joined(separator: "\n")
        followUp = (provider.followUpArguments ?? []).joined(separator: "\n")
        url = provider.url ?? "https://"
        continueURL = provider.continueURL ?? ""
    }

    func provider(existing: [String]) -> ProviderConfig {
        var result = original ?? ProviderConfig(id: Self.identifier(name, existing: existing), name: "", kind: kind, enabled: true, color: "#3E8E7E")
        func lines(_ text: String) -> [String]? { text.isEmpty ? nil : text.components(separatedBy: "\n") }
        result.name = name.trimmingCharacters(in: .whitespaces)
        if kind == .command {
            result.executable = executable.trimmingCharacters(in: .whitespaces)
            result.arguments = lines(arguments)
            result.followUpArguments = lines(followUp)
            result.continueURL = continueURL.isEmpty ? nil : continueURL
        } else {
            result.url = url.trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    static func identifier(_ name: String, existing: [String]) -> String {
        let plain = name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        let base = String(String(plain).split(separator: "-").joined(separator: "-").prefix(28))
        let start = base.isEmpty ? "custom" : base
        return ([start] + (2...99).map { "\(start)-\($0)" }).first { !existing.contains($0) } ?? start
    }
}

struct ProviderEditor: View {
    @State var draft: ProviderDraft
    var model: AppModel
    var onSaved: (String) -> Void
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let provider = draft.provider(existing: model.settings.providers.map(\.id))
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.original == nil ? (draft.kind == .command ? "Add a Command" : "Add a Website") : "Edit \(draft.original!.name)").font(.headline)
            Form {
                TextField("Name", text: $draft.name)
                if draft.kind == .command {
                    TextField("Command", text: $draft.executable, prompt: Text("A name, or a full path"))
                    lines("Arguments, one per line", $draft.arguments, "Use {prompt} where your message goes. Without it, the message goes to standard input.")
                    lines("Follow-up arguments (optional)", $draft.followUp, "For tools that remember a conversation. Use {session} for its ID. Without these, earlier messages are sent along each time.")
                    TextField("Continue link (optional)", text: $draft.continueURL, prompt: Text(verbatim: "https://example.com/?q={prompt}"))
                } else {
                    TextField("Address", text: $draft.url, prompt: Text(verbatim: "https://example.com/?q={prompt}"))
                    Text("Use {prompt} where your message goes, if the site supports it.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            if let summary = provider.approvalSummary {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Saving allows this:").fontWeight(.medium)
                    Text(verbatim: summary).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12)).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            if let problem { Text(problem).foregroundStyle(.red).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save and Allow") { save(provider) }.keyboardShortcut(.defaultAction).disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20).frame(width: 520)
    }

    private func lines(_ title: String, _ text: Binding<String>, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            TextEditor(text: text).font(.system(size: 12, design: .monospaced)).frame(height: 58)
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.line) }
            Text(help).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 6)
    }

    private func save(_ provider: ProviderConfig) {
        problem = model.change { settings in
            if let index = settings.providers.firstIndex(where: { $0.id == provider.id }) { settings.providers[index] = provider } else { settings.providers.append(provider) }
        }
        guard problem == nil else { return }
        model.store.approve(provider)
        model.checkReadiness()
        onSaved(provider.id)
        dismiss()
    }
}

// MARK: - General and history

private struct GeneralPane: View {
    var model: AppModel
    @State private var problem: String?
    @State private var startsAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            if let problem { Text(problem).foregroundStyle(.red) }
            Section {
                LabeledContent("Shortcut") { ShortcutRecorder(model: model) }
                if let conflict = model.shortcutProblem { Label(conflict, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                LabeledContent("Link for a keyboard key") {
                    HStack {
                        Text(verbatim: "\(Branding.urlScheme)://toggle").font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        Button("Copy") { model.copy("\(Branding.urlScheme)://toggle") }.controlSize(.small)
                    }
                }
                // Passing `setLogin` itself crashes the compiler in Xcode 26.
                Toggle("Start at login", isOn: Binding(get: { startsAtLogin }, set: { setLogin($0) }))
            }
            Section {
                Stepper("Start a new chat after \(model.settings.newChatAfterMinutes) quiet minutes", value: Binding(
                    get: { model.settings.newChatAfterMinutes }, set: { value in problem = model.change { $0.newChatAfterMinutes = value } }), in: 0...1440, step: 5)
                Stepper("Card width: \(model.settings.cardWidth) points", value: Binding(
                    get: { model.settings.cardWidth }, set: { value in problem = model.change { $0.cardWidth = value } }), in: 320...800, step: 20)
            }
            Section {
                LabeledContent("Settings file") {
                    HStack {
                        Button("Open") { NSWorkspace.shared.open(model.store.paths.settings) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.store.paths.settings]) }
                    }
                }
            } footer: {
                Text("You can edit this file directly. Changes apply as soon as you save.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func setLogin(_ value: Bool) {
        do {
            if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch { problem = "Start at login couldn't be changed: \(error.localizedDescription)" }
        startsAtLogin = SMAppService.mainApp.status == .enabled
        if value, SMAppService.mainApp.status == .requiresApproval {
            problem = "Allow \(Branding.name) under Login Items in System Settings to finish."
        }
    }
}

private struct HistoryPane: View {
    var model: AppModel
    @State private var count = 0
    @State private var isConfirming = false
    @State private var problem: String?

    var body: some View {
        Form {
            if let problem { Text(problem).foregroundStyle(.red) }
            Section {
                Toggle("Save chats on this Mac", isOn: Binding(
                    get: { model.settings.history.enabled }, set: { value in problem = model.change { $0.history.enabled = value } }))
                Stepper("Keep the last \(model.settings.history.maxConversations) chats", value: Binding(
                    get: { model.settings.history.maxConversations }, set: { value in problem = model.change { $0.history.maxConversations = value } }), in: 10...1000, step: 10)
                    .disabled(!model.settings.history.enabled)
                LabeledContent("Saved now: \(count)") {
                    HStack {
                        Button("Show in Finder") { NSWorkspace.shared.open(model.store.paths.history) }
                        Button("Delete All…", role: .destructive) { isConfirming = true }.disabled(count == 0)
                    }
                }
            } footer: {
                Text("Turning this off keeps chats that are already saved until you delete them. Claude Code, Grok Build and Codex also keep their own history, which is what makes follow-ups and “Continue in app” work. Websites keep theirs in your account.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .onAppear { count = model.historyCount }
        .confirmationDialog("Delete all \(count) saved chats?", isPresented: $isConfirming) {
            Button("Delete All", role: .destructive) {
                do { try model.clearHistory() } catch { problem = error.localizedDescription }
                count = model.historyCount
            }
        }
    }
}

/// Click, then press the new shortcut.
struct ShortcutRecorder: View {
    var model: AppModel
    @State private var isRecording = false
    @State private var hint: String?
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            if let hint { Text(hint).font(.system(size: 11)).foregroundStyle(.secondary) }
            Button { isRecording ? finish() : start() } label: {
                Text(isRecording ? "Press a shortcut" : label).monospaced(!isRecording).frame(minWidth: 110)
            }
            if !model.settings.shortcut.isEmpty, !isRecording {
                Button("Clear") { hint = model.change { $0.shortcut = "" } }.controlSize(.small)
            }
        }
        .onDisappear { if isRecording { finish() } }
    }

    private var label: String { (try? Shortcut(parsing: model.settings.shortcut).symbols) ?? "None" }

    private func start() {
        hint = "Esc cancels"
        isRecording = true
        // The current shortcut would otherwise open the prompt instead of being recorded.
        model.pauseShortcut(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { record(event) }
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        if event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control]).isEmpty { return finish() }
        var modifiers: Shortcut.Modifiers = []
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        guard shortcut.isUsable, let text = shortcut.text else {
            hint = "Add ⌃, ⌥ or ⌘"
            return
        }
        finish()
        hint = model.change { $0.shortcut = text }
    }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        hint = nil
        model.pauseShortcut(false)
    }
}

// MARK: - First launch

struct SetupView: View {
    var model: AppModel
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                PrismMark().frame(width: 60, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("One question, every AI").font(.system(size: 22, weight: .semibold))
                    Text("Choose who to ask. It uses the tools and accounts you already have, so there are no keys to paste.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(model.settings.providers.enumerated()), id: \.element.id) { index, provider in
                    if index > 0 { Divider() }
                    HStack(spacing: 11) {
                        ProviderBadge(provider: provider, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(provider.name).fontWeight(.medium)
                            ReadinessLabel(provider: provider, model: model)
                        }
                        Spacer()
                        switch model.readiness[provider.id] {
                        case .signedOut: Button("Sign In") { model.signIn(provider) }.controlSize(.small)
                        case .notRunning: Button("Start") { model.startOllama() }.controlSize(.small)
                        default: EmptyView()
                        }
                        Toggle("Use \(provider.name)", isOn: Binding(
                            get: { provider.enabled }, set: { value in model.edit(provider.id) { $0.enabled = value } }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .padding(.vertical, 9).padding(.horizontal, 13)
                }
            }
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Open the prompt with").fontWeight(.medium)
                    Spacer()
                    ShortcutRecorder(model: model)
                }
                if let conflict = model.shortcutProblem { Label(conflict, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            HStack {
                Button("Check Again") { model.checkReadiness() }
                Spacer()
                Button("Start Asking", action: onDone).buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                    .disabled(model.providers.isEmpty)
            }
        }
        .font(.system(size: 13))
        .padding(26).frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.checkReadiness() }
    }
}

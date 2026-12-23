import Foundation

/// Things the app remembers that aren't preferences. Kept apart from the settings file, so
/// that a shared or imported settings file can't approve its own commands.
struct AppState: Codable, Equatable, Sendable {
    var setupFinished = false
    /// Provider ID to the fingerprint the user allowed.
    var approvals: [String: String] = [:]
}

/// Loads the settings file, watches it, and keeps the last version that worked.
@MainActor
final class SettingsStore {
    let paths: AppPaths
    private(set) var settings = AppSettings()
    private(set) var state = AppState()
    /// Set while the file on disk can't be used. `settings` then holds the last good version.
    private(set) var problem: String?
    var onChange: (() -> Void)?

    private var lastRead: Data?
    private var watchers: [any DispatchSourceFileSystemObject] = []

    init(paths: AppPaths) throws {
        self.paths = paths
        try paths.createFolders()
        if let data = try? Data(contentsOf: paths.state), let saved = try? JSONDecoder().decode(AppState.self, from: data) {
            state = saved
        }
        if let data = try? Data(contentsOf: paths.lastGood), let saved = try? AppSettings.parse(data) { settings = saved }
        try writePrivately(Data(SettingsSchema.text.utf8), to: paths.schema)
        if !FileManager.default.fileExists(atPath: paths.settings.path) {
            try writePrivately(settings.encoded(), to: paths.settings)
        }
        reload()
        watch()
    }

    /// Reads the file again. Does nothing if the content hasn't changed.
    func reload() {
        guard let data = try? Data(contentsOf: paths.settings) else {
            // Editors briefly remove a file while saving. A watcher event follows when it is back.
            return
        }
        guard data != lastRead else { return }
        lastRead = data
        do {
            settings = try AppSettings.parse(data)
            problem = nil
            try? writePrivately(data, to: paths.lastGood)
        } catch {
            problem = error.localizedDescription
        }
        onChange?()
    }

    /// Saves a change made in the settings window. Refuses to overwrite a file the user is still fixing.
    func update(_ change: (inout AppSettings) -> Void) throws {
        reload()
        if let problem { throw SettingsError("Fix the settings file first. \(problem)") }
        var next = settings
        change(&next)
        try next.validate()
        guard next != settings else { return }
        let data = try next.encoded()
        try writePrivately(data, to: paths.settings)
        reload()
    }

    /// Puts the last good settings back, keeping the broken file beside them.
    func restoreLastGood() throws {
        let backup = paths.root.appendingPathComponent("settings.broken-\(Int(Date().timeIntervalSince1970)).json")
        if FileManager.default.fileExists(atPath: paths.settings.path) {
            try FileManager.default.moveItem(at: paths.settings, to: backup)
        }
        try writePrivately(settings.encoded(), to: paths.settings)
        reload()
    }

    func updateState(_ change: (inout AppState) -> Void) {
        change(&state)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) { try? writePrivately(data, to: paths.state) }
        onChange?()
    }

    func isApproved(_ provider: ProviderConfig) -> Bool {
        provider.approvalSummary == nil || state.approvals[provider.id] == provider.approvalFingerprint
    }

    func approve(_ provider: ProviderConfig) {
        updateState { $0.approvals[provider.id] = provider.approvalFingerprint }
    }

    // MARK: Watching

    /// The folder reports files being replaced; the file itself reports being written in place.
    private func watch() {
        watchers.forEach { $0.cancel() }
        watchers = [paths.root, paths.settings].compactMap { url in
            let fd = open(url.path, O_EVTONLY)
            guard fd >= 0 else { return nil }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.scheduleReload() }
            }
            source.setCancelHandler { close(fd) }
            source.resume()
            return source
        }
    }

    private var pendingReload: Task<Void, Never>?

    /// Waits a moment, so a file that is still being written isn't reported as broken.
    private func scheduleReload() {
        pendingReload?.cancel()
        pendingReload = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.watch()
            self?.reload()
        }
    }
}

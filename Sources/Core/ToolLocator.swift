import Foundation

/// Finds command-line tools. Apps opened from Finder don't get the shell's PATH, so the
/// usual install folders are searched directly instead of starting a login shell.
struct ToolLocator: Sendable {
    var home: URL
    var searchFolders: [String]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, searchFolders: [String]? = nil) {
        self.home = home
        self.searchFolders = searchFolders ?? Self.defaultFolders(home: home.path)
    }

    private static func defaultFolders(home: String) -> [String] {
        var folders = [".local/bin", ".grok/bin", ".bun/bin", ".npm-global/bin", ".volta/bin", ".cargo/bin", ".local/share/mise/shims", ".asdf/shims", "Library/pnpm", "bin"]
            .map { "\(home)/\($0)" }
        folders += ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
        let nodeVersions = "\(home)/.nvm/versions/node"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: nodeVersions)) ?? []
        folders += versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(nodeVersions)/\($0)/bin" }
        let extra = (try? FileManager.default.contentsOfDirectory(atPath: "/etc/paths.d")) ?? []
        for file in ["/etc/paths"] + extra.sorted().map({ "/etc/paths.d/\($0)" }) {
            folders += ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        folders += ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        return folders.filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    var path: String { searchFolders.joined(separator: ":") }

    /// Accepts a bare name, an absolute path, or a path starting with `~/`.
    func locate(_ tool: String) -> URL? {
        if tool.hasPrefix("~/") { return executable(home.path + tool.dropFirst(1)) }
        if tool.hasPrefix("/") { return executable(tool) }
        guard !tool.contains("/") else { return nil }
        for folder in searchFolders {
            if let found = executable("\(folder)/\(tool)") { return found }
        }
        return nil
    }

    private func executable(_ path: String) -> URL? {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue,
              FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
}

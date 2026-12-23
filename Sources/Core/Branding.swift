import Foundation

/// Everything that carries the product name in code. The bundle name, bundle ID
/// and URL scheme come from the build settings in `project.yml`.
enum Branding {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "AskAll"
    static let urlScheme = Bundle.main.object(forInfoDictionaryKey: "AppURLScheme") as? String ?? "askall"
    static let configFolderName = "ask-all"
    /// Setting this variable moves all of the app's files, which keeps test runs away from real settings.
    static let homeOverrideVariable = "ASKALL_HOME"
}

/// Where the app keeps its files. Nothing is stored in UserDefaults.
struct AppPaths: Sendable, Equatable {
    var root: URL

    static var standard: AppPaths {
        if let override = ProcessInfo.processInfo.environment[Branding.homeOverrideVariable], !override.isEmpty {
            return AppPaths(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        return AppPaths(root: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/\(Branding.configFolderName)", isDirectory: true))
    }

    var settings: URL { root.appendingPathComponent("settings.json") }
    var schema: URL { root.appendingPathComponent("settings.schema.json") }
    var lastGood: URL { root.appendingPathComponent("last-good-settings.json") }
    var state: URL { root.appendingPathComponent("state.json") }
    var history: URL { root.appendingPathComponent("history", isDirectory: true) }
    var workspace: URL { root.appendingPathComponent("workspace", isDirectory: true) }

    func createFolders() throws {
        for folder in [root, history, workspace] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }
}

/// Writes atomically and leaves the file readable by its owner only.
func writePrivately(_ data: Data, to url: URL) throws {
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
}

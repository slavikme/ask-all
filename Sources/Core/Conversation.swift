import Foundation

struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
    var date = Date()
    /// Seconds from sending to the finished answer.
    var seconds: Double?
    var stopped = false
    var failure: ProviderFailure?
    var notice: String?
}

/// One provider's side of a conversation, as it is saved.
struct ThreadRecord: Codable, Equatable, Sendable {
    var providerID: String
    var providerName: String
    var kind: ProviderKind
    /// The tool's own conversation ID. Set only once a turn has succeeded.
    var sessionID: String?
    var messages: [ChatMessage]
    var pageURL: String?
}

struct ConversationRecord: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var createdAt = Date()
    var updatedAt = Date()
    var title: String
    var threads: [ThreadRecord]
}

enum Transcript {
    /// The conversation as Markdown, for copying.
    static func markdown(_ messages: [ChatMessage], provider: String) -> String {
        messages.filter { !$0.text.isEmpty }.map { message in
            "**\(message.role == .user ? "You" : provider):**\n\n\(message.text)"
        }.joined(separator: "\n\n")
    }

    /// Carries earlier messages along for a tool that has no memory of them.
    static func prompt(_ prompt: String, after earlier: [ChatMessage]) -> String {
        let usable = earlier.filter { !$0.text.isEmpty }
        guard !usable.isEmpty else { return prompt }
        let lines = usable.map { "\($0.role == .user ? "User" : "Assistant"): \($0.text)" }.joined(separator: "\n\n")
        return "Earlier in this conversation:\n\n\(lines)\n\nUser's new message:\n\n\(prompt)"
    }
}

/// Saves conversations as separate JSON files that only the owner can read.
struct HistoryStore: Sendable {
    var folder: URL

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    func save(_ record: ConversationRecord, keeping limit: Int) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try writePrivately(Self.encoder.encode(record), to: file(record.id))
        for old in load().dropFirst(limit) { try delete(old.id) }
    }

    /// Newest first. Files that can't be read are left alone and skipped.
    func load() -> [ConversationRecord] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? Self.decoder.decode(ConversationRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func delete(_ id: UUID) throws {
        let url = file(id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    /// Removes only files this app names, never anything else in the folder.
    func clear() throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for url in files where url.pathExtension == "json" && UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil {
            try FileManager.default.removeItem(at: url)
        }
    }
}

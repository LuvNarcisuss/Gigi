import Foundation

struct OutgoingMessage: Codable, Identifiable {
    let id: String
    let peer: String
    let kind: String
    let text: String
    var reference: String?
}

struct ChatArchive {
    struct Contents: Codable {
        var drafts: [String: String] = [:]
        var messages: [OutgoingMessage] = []
    }

    private let directory: URL
    private var manifest: URL { directory.appendingPathComponent("conversations.json") }

    init(owner: String, root: URL? = nil) throws {
        guard let member = UUID(uuidString: owner) else { throw CocoaError(.fileReadInvalidFileName) }
        let support = try root ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
        directory = support.appendingPathComponent("GigiChat", isDirectory: true)
            .appendingPathComponent(member.uuidString.lowercased(), isDirectory: true)
    }

    func load() throws -> Contents {
        do {
            return try JSONDecoder().decode(Contents.self, from: Data(contentsOf: manifest))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Contents()
        }
    }

    func save(_ state: Contents) throws {
        try ensureDirectory()
        try JSONEncoder().encode(state).write(to: manifest, options: [.atomic, .completeFileProtection])
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
    }

    func attachment(for message: OutgoingMessage) -> URL? {
        guard let id = UUID(uuidString: message.id), ["image", "voice"].contains(message.kind) else { return nil }
        return directory.appendingPathComponent(id.uuidString.lowercased())
            .appendingPathExtension(message.kind == "image" ? "jpg" : "m4a")
    }

    func stage(_ file: URL, for message: OutgoingMessage) throws {
        guard let target = attachment(for: message) else { throw CocoaError(.fileWriteInvalidFileName) }
        try ensureDirectory()
        try Data(contentsOf: file, options: .mappedIfSafe).write(to: target, options: [.atomic, .completeFileProtection])
    }

    func cleanAttachments(keeping messages: [OutgoingMessage]) {
        let keep = Set(messages.compactMap { attachment(for: $0)?.lastPathComponent })
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for file in files ?? [] where ["jpg", "m4a"].contains(file.pathExtension)
            && UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil && !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func removeAll(for owner: String, root: URL? = nil) throws {
        let folder = try ChatArchive(owner: owner, root: root).directory
        do { try FileManager.default.removeItem(at: folder) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { return }
    }
}

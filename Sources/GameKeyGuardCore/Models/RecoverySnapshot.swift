import Foundation

public struct RecoverySnapshot: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var disabledHotKeyIDs: [Int]
    public var savedTISRomanSwitchState: Int?
    public var savedInputSourceID: String?
    public var updatedAt: Date

    public init(
        schemaVersion: Int = 1,
        disabledHotKeyIDs: [Int],
        savedTISRomanSwitchState: Int? = nil,
        savedInputSourceID: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.disabledHotKeyIDs = disabledHotKeyIDs
        self.savedTISRomanSwitchState = savedTISRomanSwitchState
        self.savedInputSourceID = savedInputSourceID
        self.updatedAt = updatedAt
    }
}

public struct RecoverySnapshotStore: Sendable {
    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GameKeyGuard", isDirectory: true)
            .appendingPathComponent("recovery-snapshot.json")
    }

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func saveAtomically(_ snapshot: RecoverySnapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    public func load() -> RecoverySnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? JSONDecoder().decode(RecoverySnapshot.self, from: data)
    }

    public func deleteIfExists() throws {
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }
}

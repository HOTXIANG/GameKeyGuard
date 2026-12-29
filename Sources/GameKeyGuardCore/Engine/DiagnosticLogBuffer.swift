import Foundation

public struct DiagnosticEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let category: String
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        category: String,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.message = message
    }
}

public struct DiagnosticLogBuffer: Sendable {
    private let capacity: Int
    private var storage: [DiagnosticEntry] = []
    private var startIndex: Int = 0

    public init(capacity: Int = 200) {
        self.capacity = max(0, capacity)
        self.storage.reserveCapacity(self.capacity)
    }

    public mutating func append(category: String, message: String) {
        guard capacity > 0 else {
            return
        }
        let entry = DiagnosticEntry(category: category, message: message)
        if storage.count < capacity {
            storage.append(entry)
        } else {
            storage[startIndex] = entry
            startIndex = (startIndex + 1) % capacity
        }
    }

    public func entries() -> [DiagnosticEntry] {
        guard !storage.isEmpty else {
            return []
        }
        if startIndex == 0 {
            return storage
        }
        return Array(storage[startIndex...]) + Array(storage[..<startIndex])
    }

    public mutating func clear() {
        storage.removeAll(keepingCapacity: true)
        startIndex = 0
    }
}

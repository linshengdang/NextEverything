import Foundation

public enum SearchHistoryState: String, Equatable, Sendable {
    case completed
    case cancelled
    case failed
}

public struct SearchHistoryEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let queryText: String
    public let normalizedQuery: String
    public let createdAt: Date
    public let results: [IndexedItem]
    public let durationSeconds: Double
    public let state: SearchHistoryState

    public init(
        id: UUID = UUID(),
        queryText: String,
        normalizedQuery: String,
        createdAt: Date = Date(),
        results: [IndexedItem],
        durationSeconds: Double,
        state: SearchHistoryState
    ) {
        self.id = id
        self.queryText = queryText
        self.normalizedQuery = normalizedQuery
        self.createdAt = createdAt
        self.results = results
        self.durationSeconds = max(0, durationSeconds)
        self.state = state
    }
}

public struct SearchHistoryBuffer: Equatable, Sendable {
    public let maximumEntries: Int
    public let maximumResultsPerEntry: Int
    public private(set) var entries: [SearchHistoryEntry] = []

    public init(maximumEntries: Int = 8, maximumResultsPerEntry: Int = 500) {
        self.maximumEntries = max(1, maximumEntries)
        self.maximumResultsPerEntry = max(1, maximumResultsPerEntry)
    }

    public var totalStoredResultCount: Int {
        entries.reduce(0) { $0 + $1.results.count }
    }

    @discardableResult
    public mutating func record(
        queryText: String,
        results: [IndexedItem],
        durationSeconds: Double,
        state: SearchHistoryState,
        createdAt: Date = Date()
    ) -> SearchHistoryEntry? {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = SearchQuery.normalize(trimmed)
        let existingID = entries.first { $0.normalizedQuery == normalized }?.id
        entries.removeAll { $0.normalizedQuery == normalized }
        let entry = SearchHistoryEntry(
            id: existingID ?? UUID(),
            queryText: trimmed,
            normalizedQuery: normalized,
            createdAt: createdAt,
            results: Array(results.prefix(maximumResultsPerEntry)),
            durationSeconds: durationSeconds,
            state: state
        )
        entries.insert(entry, at: 0)
        if entries.count > maximumEntries {
            entries.removeLast(entries.count - maximumEntries)
        }
        return entry
    }

    public mutating func remove(id: SearchHistoryEntry.ID) {
        entries.removeAll { $0.id == id }
    }

    public mutating func removeAll() {
        entries.removeAll(keepingCapacity: true)
    }

    public func entry(id: SearchHistoryEntry.ID?) -> SearchHistoryEntry? {
        guard let id else { return nil }
        return entries.first { $0.id == id }
    }
}

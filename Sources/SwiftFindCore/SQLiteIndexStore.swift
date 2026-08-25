import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class RegularExpressionCache: @unchecked Sendable {
    static let shared = RegularExpressionCache()

    private let lock = NSLock()
    private var expressions: [String: NSRegularExpression] = [:]

    func expression(for pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = expressions[pattern] { return cached }
        guard let expression = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive]
        ) else { return nil }
        if expressions.count >= 64 {
            expressions.removeAll(keepingCapacity: true)
        }
        expressions[pattern] = expression
        return expression
    }
}

private let sqliteRegularExpression: @convention(c) (
    OpaquePointer?,
    Int32,
    UnsafeMutablePointer<OpaquePointer?>?
) -> Void = { context, argumentCount, arguments in
    guard let context, argumentCount == 2, let arguments,
          let patternValue = sqlite3_value_text(arguments[0]),
          let candidateValue = sqlite3_value_text(arguments[1]) else {
        sqlite3_result_int(context, 0)
        return
    }
    let pattern = String(cString: patternValue)
    let candidate = String(cString: candidateValue)
    guard let expression = RegularExpressionCache.shared.expression(for: pattern) else {
        sqlite3_result_int(context, 0)
        return
    }
    let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
    sqlite3_result_int(context, expression.firstMatch(in: candidate, range: range) == nil ? 0 : 1)
}

private final class SQLiteInterruptHandle: @unchecked Sendable {
    private let database: OpaquePointer
    private let lock = NSLock()
    private var nextOperationID: UInt64 = 0
    private var activeOperationID: UInt64?

    init(database: OpaquePointer) {
        self.database = database
    }

    func beginOperation() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        nextOperationID &+= 1
        activeOperationID = nextOperationID
        return nextOperationID
    }

    func finishOperation(_ operationID: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        if activeOperationID == operationID {
            activeOperationID = nil
        }
    }

    func interrupt(operationID: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        guard activeOperationID == operationID else { return }
        sqlite3_interrupt(database)
    }
}

public enum SQLiteIndexError: LocalizedError {
    case open(path: String, message: String)
    case statement(sql: String, message: String)
    case bind(message: String)
    case unsupportedSchema(Int)

    public var errorDescription: String? {
        switch self {
        case .open(let path, let message):
            return "无法打开索引数据库 \(path)：\(message)"
        case .statement(_, let message):
            return "索引数据库操作失败：\(message)"
        case .bind(let message):
            return "索引数据库参数绑定失败：\(message)"
        case .unsupportedSchema(let version):
            return "索引数据库版本 \(version) 不受当前应用支持"
        }
    }
}

public struct SearchPage: Equatable, Sendable {
    public let items: [IndexedItem]
    public let nextRowID: Int64?
    public let hasMore: Bool

    public init(items: [IndexedItem], nextRowID: Int64?, hasMore: Bool) {
        self.items = items
        self.nextRowID = nextRowID
        self.hasMore = hasMore
    }
}

public struct SQLiteConnectionBudget: Equatable, Sendable {
    public let isReadOnly: Bool
    public let pageCacheBytes: Int
    public let mmapLimitBytes: Int

    public init(isReadOnly: Bool, pageCacheBytes: Int, mmapLimitBytes: Int) {
        self.isReadOnly = isReadOnly
        self.pageCacheBytes = pageCacheBytes
        self.mmapLimitBytes = mmapLimitBytes
    }
}

public enum ScanDirectoryClaim: Equatable, Sendable {
    case directory(String)
    case waiting
    case finished
}

public actor SQLiteIndexStore {
    private enum BindValue {
        case text(String)
        case double(Double)
        case int64(Int64)
    }

    private static let currentSchemaVersion = 4
    private static let currentSearchIndexVersion = "2"

    private var database: OpaquePointer?
    private var interruptHandle: SQLiteInterruptHandle?
    private var trigramIndexReady = false
    private var ftsHighWaterRowID: Int64 = 0
    private var claimedDirectoryCache: [String: [String]] = [:]
    private let readOnly: Bool
    public let path: String

    public init(path: String, readOnly: Bool = false) throws {
        self.path = path
        self.readOnly = readOnly

        if path != ":memory:" && !readOnly {
            let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }

        var opened: OpaquePointer?
        let flags = readOnly
            ? SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
            : SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &opened, flags, nil) == SQLITE_OK, let opened else {
            let message = opened.flatMap { sqlite3_errmsg($0) }.map(String.init(cString:)) ?? "unknown error"
            if let opened { sqlite3_close(opened) }
            throw SQLiteIndexError.open(path: path, message: message)
        }
        database = opened
        interruptHandle = SQLiteInterruptHandle(database: opened)

        do {
            if readOnly {
                try Self.configureReadOnly(opened)
            } else {
                try Self.configure(opened)
                try Self.initializeSchema(opened)
            }
            try Self.verifySupportedSchema(opened)
            trigramIndexReady = try Self.searchIndexIsReady(in: opened)
            if trigramIndexReady {
                ftsHighWaterRowID = try Self.maximumItemRowID(in: opened)
            }
        } catch {
            interruptHandle = nil
            sqlite3_close(opened)
            database = nil
            throw error
        }
    }

    deinit {
        interruptHandle = nil
        if let database {
            sqlite3_close(database)
        }
    }

    public func schemaVersion() throws -> Int {
        Int(try metadataValue("schema_version") ?? "") ?? 0
    }

    public func connectionBudget() -> SQLiteConnectionBudget {
        SQLiteConnectionBudget(
            isReadOnly: readOnly,
            pageCacheBytes: readOnly ? 8 * 1_024 * 1_024 : 64 * 1_024 * 1_024,
            mmapLimitBytes: readOnly ? 64 * 1_024 * 1_024 : 256 * 1_024 * 1_024
        )
    }

    public func searchIndexNeedsPreparation() -> Bool {
        !trigramIndexReady
    }

    public func reloadSearchIndexState() throws {
        guard let database else { return }
        trigramIndexReady = try Self.searchIndexIsReady(in: database)
    }

    @discardableResult
    public func prepareSearchIndex() throws -> Bool {
        let updatesEnabled = try metadataValue("fts_updates_enabled") == "1"
        guard !trigramIndexReady || !updatesEnabled else { return false }

        try execute("INSERT INTO items_fts(items_fts) VALUES ('rebuild')")
        try setMetadata("search_index_version", value: Self.currentSearchIndexVersion)
        try setMetadata("fts_updates_enabled", value: "1")
        trigramIndexReady = true
        ftsHighWaterRowID = try maximumItemRowID()
        return true
    }

    @discardableResult
    public func prepareSearchIndexIfNeeded(minimumItemCount: Int = 100_000) throws -> Bool {
        guard !trigramIndexReady, try count() >= max(0, minimumItemCount) else { return false }
        return try prepareSearchIndex()
    }

    public func usesTrigramIndex(for query: SearchQuery) -> Bool {
        guard trigramIndexReady else { return false }
        switch query.mode {
        case .wildcard:
            return query.fts5Expression != nil
        case .regularExpression:
            return query.regularExpressionFTS5Expression != nil
        }
    }

    public func upsert(_ items: [IndexedItem]) throws {
        try upsert(items, scanGeneration: nil, bulkSearchIndexUpdates: false)
    }

    public func upsert(_ items: [IndexedItem], scanGeneration: Int64) throws {
        try upsert(
            items,
            scanGeneration: Optional(scanGeneration),
            bulkSearchIndexUpdates: false
        )
    }

    /// Replacement scans mostly touch unchanged rows and append new rowids.
    /// Updating FTS with one set-based statement per batch avoids invoking an
    /// FTS trigger for every newly discovered path.
    public func upsertReplacementBatch(
        _ items: [IndexedItem],
        scanGeneration: Int64
    ) throws {
        try upsert(
            items,
            scanGeneration: Optional(scanGeneration),
            bulkSearchIndexUpdates: true
        )
    }

    private func upsert(
        _ items: [IndexedItem],
        scanGeneration: Int64?,
        bulkSearchIndexUpdates: Bool
    ) throws {
        guard !items.isEmpty else { return }

        let sql = """
        INSERT INTO items(
            path, root_path, name, parent_path, normalized_name, normalized_path,
            is_directory, size, modified_at, scan_generation
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(path) DO UPDATE SET
            root_path = excluded.root_path,
            name = excluded.name,
            parent_path = excluded.parent_path,
            normalized_name = excluded.normalized_name,
            normalized_path = excluded.normalized_path,
            is_directory = excluded.is_directory,
            size = excluded.size,
            modified_at = excluded.modified_at,
            scan_generation = excluded.scan_generation
        WHERE items.root_path IS NOT excluded.root_path
           OR items.name IS NOT excluded.name
           OR items.parent_path IS NOT excluded.parent_path
           OR items.normalized_name IS NOT excluded.normalized_name
           OR items.normalized_path IS NOT excluded.normalized_path
           OR items.is_directory IS NOT excluded.is_directory
           OR items.size IS NOT excluded.size
           OR items.modified_at IS NOT excluded.modified_at
           OR items.scan_generation IS NOT excluded.scan_generation
        """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }

        var rootGenerations: [String: Int64] = [:]
        if scanGeneration == nil {
            for root in Set(items.map(\.rootPath)) {
                rootGenerations[root] = try currentGeneration(for: root) ?? 0
            }
        }

        let useSetBasedFTS: Bool
        if bulkSearchIndexUpdates && trigramIndexReady {
            useSetBasedFTS = try metadataValue("fts_updates_enabled") == "1"
        } else {
            useSetBasedFTS = false
        }
        let previousHighWater = min(ftsHighWaterRowID, try maximumItemRowID())
        var updatedHighWater = previousHighWater
        try transaction {
            if useSetBasedFTS {
                try setMetadata("fts_updates_enabled", value: "0")
            }
            for item in items {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                try bind(item.path, at: 1, to: statement)
                try bind(item.rootPath, at: 2, to: statement)
                try bind(item.name, at: 3, to: statement)
                try bind(item.parentPath, at: 4, to: statement)
                try bind(item.normalizedName, at: 5, to: statement)
                try bind(item.normalizedPath, at: 6, to: statement)
                sqlite3_bind_int(statement, 7, item.isDirectory ? 1 : 0)
                if let size = item.size {
                    sqlite3_bind_int64(statement, 8, size)
                } else {
                    sqlite3_bind_null(statement, 8)
                }
                if let modifiedAt = item.modifiedAt {
                    sqlite3_bind_double(statement, 9, modifiedAt.timeIntervalSince1970)
                } else {
                    sqlite3_bind_null(statement, 9)
                }
                sqlite3_bind_int64(
                    statement,
                    10,
                    scanGeneration ?? rootGenerations[item.rootPath] ?? 0
                )
                try expectDone(statement, sql: sql)
            }
            if useSetBasedFTS {
                try executeBound(
                    """
                    INSERT INTO items_fts(rowid, normalized_path)
                    SELECT rowid, normalized_path FROM items WHERE rowid > ? ORDER BY rowid
                    """,
                    values: [.int64(previousHighWater)]
                )
                updatedHighWater = try maximumItemRowID()
                try setMetadata("fts_updates_enabled", value: "1")
            }
        }
        if trigramIndexReady {
            ftsHighWaterRowID = useSetBasedFTS ? updatedHighWater : try maximumItemRowID()
        }
    }

    @discardableResult
    public func beginReplacement(
        for rootPath: String,
        deferSearchIndexBuild: Bool = true,
        resumeIfIncomplete: Bool = false
    ) throws -> Int64 {
        let root = PathUtilities.normalizeRoot(rootPath)
        if resumeIfIncomplete, let generation = try scanningGeneration(for: root) {
            return generation
        }
        return try transaction {
            if deferSearchIndexBuild, try count() == 0 {
                try setMetadata("fts_updates_enabled", value: "0")
                try executeBound(
                    "DELETE FROM metadata WHERE key = ?",
                    values: [.text("search_index_version")]
                )
                trigramIndexReady = false
            }
            let generation = (try currentGeneration(for: root) ?? 0) + 1
            try executeBound(
                """
                INSERT INTO root_state(root_path, status, updated_at, scan_generation)
                VALUES (?, 'scanning', ?, ?)
                ON CONFLICT(root_path) DO UPDATE SET
                    status = excluded.status,
                    updated_at = excluded.updated_at,
                    scan_generation = excluded.scan_generation
                """,
                values: [
                    .text(root),
                    .double(Date().timeIntervalSince1970),
                    .int64(generation)
                ]
            )
            return generation
        }
    }

    @discardableResult
    public func finishReplacement(
        for rootPath: String,
        generation: Int64,
        prepareSearchIndex: Bool = true
    ) throws -> Bool {
        let root = PathUtilities.normalizeRoot(rootPath)
        let finished = try transaction {
            guard try currentGeneration(for: root) == generation else { return false }

            try executeBound(
                "DELETE FROM items WHERE root_path = ? AND scan_generation != ?",
                values: [.text(root), .int64(generation)]
            )
            try executeBound(
                """
                UPDATE root_state
                SET status = 'ready', updated_at = ?
                WHERE root_path = ? AND scan_generation = ?
                """,
                values: [
                    .double(Date().timeIntervalSince1970),
                    .text(root),
                    .int64(generation)
                ]
            )
            try executeBound(
                "DELETE FROM scan_queue WHERE root_path = ? AND scan_generation = ?",
                values: [.text(root), .int64(generation)]
            )
            return true
        }
        if finished,
           prepareSearchIndex,
           try metadataValue("fts_updates_enabled") == "0" {
            try self.prepareSearchIndex()
        }
        if finished {
            claimedDirectoryCache.removeValue(
                forKey: scanQueueCacheKey(root: root, generation: generation)
            )
            if trigramIndexReady { ftsHighWaterRowID = try maximumItemRowID() }
            try execute("PRAGMA optimize")
            try execute("PRAGMA wal_checkpoint(PASSIVE)")
        }
        return finished
    }

    public func incompleteRoots() throws -> [String] {
        let statement = try prepare("SELECT root_path FROM root_state WHERE status != 'ready' ORDER BY root_path")
        defer { sqlite3_finalize(statement) }

        var roots: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            roots.append(columnText(statement, index: 0))
        }
        return roots
    }

    @discardableResult
    public func prepareScanQueue(for rootPath: String, generation: Int64) throws -> Bool {
        let root = PathUtilities.normalizeRoot(rootPath)
        claimedDirectoryCache = claimedDirectoryCache.filter {
            !$0.key.hasPrefix(root + "\u{0}")
        }
        return try transaction {
            guard try currentGeneration(for: root) == generation else { return false }
            try executeBound(
                "DELETE FROM scan_queue WHERE root_path = ? AND scan_generation != ?",
                values: [.text(root), .int64(generation)]
            )
            try executeBound(
                """
                UPDATE scan_queue SET state = 'pending'
                WHERE root_path = ? AND scan_generation = ? AND state = 'processing'
                """,
                values: [.text(root), .int64(generation)]
            )
            let statement = try prepare(
                "SELECT COUNT(*) FROM scan_queue WHERE root_path = ? AND scan_generation = ?"
            )
            defer { sqlite3_finalize(statement) }
            try bind(root, at: 1, to: statement)
            sqlite3_bind_int64(statement, 2, generation)
            let hasRows = sqlite3_step(statement) == SQLITE_ROW
                && sqlite3_column_int64(statement, 0) > 0
            if !hasRows {
                try executeBound(
                    """
                    INSERT INTO scan_queue(root_path, scan_generation, directory_path, state)
                    VALUES (?, ?, ?, 'pending')
                    """,
                    values: [.text(root), .int64(generation), .text(root)]
                )
            }
            return true
        }
    }

    public func claimNextScanDirectory(
        for rootPath: String,
        generation: Int64
    ) throws -> ScanDirectoryClaim {
        let root = PathUtilities.normalizeRoot(rootPath)
        let cacheKey = scanQueueCacheKey(root: root, generation: generation)
        guard try currentGeneration(for: root) == generation else {
            claimedDirectoryCache.removeValue(forKey: cacheKey)
            return .finished
        }
        if var cached = claimedDirectoryCache[cacheKey], let directory = cached.popLast() {
            claimedDirectoryCache[cacheKey] = cached.isEmpty ? nil : cached
            return .directory(directory)
        }
        return try transaction {
            let select = try prepare(
                """
                SELECT directory_path FROM scan_queue
                WHERE root_path = ? AND scan_generation = ? AND state = 'pending'
                ORDER BY directory_path LIMIT 512
                """
            )
            try bind(root, at: 1, to: select)
            sqlite3_bind_int64(select, 2, generation)
            var directories: [String] = []
            while sqlite3_step(select) == SQLITE_ROW {
                directories.append(columnText(select, index: 0))
            }
            sqlite3_finalize(select)

            if !directories.isEmpty {
                let updateSQL = """
                UPDATE scan_queue SET state = 'processing'
                WHERE root_path = ? AND scan_generation = ?
                  AND directory_path = ? AND state = 'pending'
                """
                let update = try prepare(updateSQL)
                defer { sqlite3_finalize(update) }
                for directory in directories {
                    sqlite3_reset(update)
                    sqlite3_clear_bindings(update)
                    try bind(root, at: 1, to: update)
                    sqlite3_bind_int64(update, 2, generation)
                    try bind(directory, at: 3, to: update)
                    try expectDone(update, sql: updateSQL)
                }
                var cached = Array(directories.reversed())
                let directory = cached.removeLast()
                if !cached.isEmpty { claimedDirectoryCache[cacheKey] = cached }
                return .directory(directory)
            }

            let processing = try scanQueueCount(
                root: root,
                generation: generation,
                state: "processing"
            )
            return processing > 0 ? .waiting : .finished
        }
    }

    @discardableResult
    public func completeScanDirectory(
        for rootPath: String,
        generation: Int64,
        directoryPath: String,
        childDirectories: [String]
    ) throws -> Bool {
        try completeScanDirectories(
            for: rootPath,
            generation: generation,
            directories: [ScanDirectoryCompletion(
                directoryPath: directoryPath,
                childDirectories: childDirectories
            )]
        )
    }

    @discardableResult
    public func completeScanDirectories(
        for rootPath: String,
        generation: Int64,
        directories: [ScanDirectoryCompletion]
    ) throws -> Bool {
        guard !directories.isEmpty else { return true }
        let root = PathUtilities.normalizeRoot(rootPath)
        let normalized = directories.map {
            ScanDirectoryCompletion(
                directoryPath: PathUtilities.normalizeRoot($0.directoryPath),
                childDirectories: $0.childDirectories.map(PathUtilities.normalizeRoot)
            )
        }
        return try transaction {
            guard try currentGeneration(for: root) == generation else { return false }
            for completion in normalized {
                let state = try scanQueueState(
                    root: root,
                    generation: generation,
                    directory: completion.directoryPath
                )
                guard state == "processing" else { return false }
            }

            let insertSQL = """
            INSERT INTO scan_queue(root_path, scan_generation, directory_path, state)
            VALUES (?, ?, ?, 'pending')
            ON CONFLICT(root_path, scan_generation, directory_path) DO NOTHING
            """
            let insert = try prepare(insertSQL)
            defer { sqlite3_finalize(insert) }
            for completion in normalized {
                for child in Set(completion.childDirectories).sorted()
                    where child != completion.directoryPath
                        && PathUtilities.isSameOrDescendant(child, of: root) {
                    sqlite3_reset(insert)
                    sqlite3_clear_bindings(insert)
                    try bind(root, at: 1, to: insert)
                    sqlite3_bind_int64(insert, 2, generation)
                    try bind(child, at: 3, to: insert)
                    try expectDone(insert, sql: insertSQL)
                }
                try executeBound(
                    """
                    UPDATE scan_queue SET state = 'done'
                    WHERE root_path = ? AND scan_generation = ?
                      AND directory_path = ? AND state = 'processing'
                    """,
                    values: [
                        .text(root),
                        .int64(generation),
                        .text(completion.directoryPath)
                    ]
                )
            }
            return true
        }
    }

    public func scanQueueStateCounts(
        for rootPath: String,
        generation: Int64
    ) throws -> [String: Int] {
        let root = PathUtilities.normalizeRoot(rootPath)
        let statement = try prepare(
            """
            SELECT state, COUNT(*) FROM scan_queue
            WHERE root_path = ? AND scan_generation = ? GROUP BY state
            """
        )
        defer { sqlite3_finalize(statement) }
        try bind(root, at: 1, to: statement)
        sqlite3_bind_int64(statement, 2, generation)
        var result: [String: Int] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            result[columnText(statement, index: 0)] = Int(sqlite3_column_int64(statement, 1))
        }
        return result
    }

    public func rootsNeedingReplacement(_ rootPaths: [String]) throws -> [String] {
        let configured = RootSet.minimal(rootPaths)
        guard !configured.isEmpty else { return [] }

        let statement = try prepare("SELECT root_path FROM root_state WHERE status = 'ready'")
        defer { sqlite3_finalize(statement) }
        var ready = Set<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            ready.insert(columnText(statement, index: 0))
        }
        var replacements: [String] = []
        for root in configured {
            if !ready.contains(root) {
                replacements.append(root)
                continue
            }
            if try !hasIndexedRootMarker(root) {
                replacements.append(root)
            }
        }
        return replacements
    }

    private func hasIndexedRootMarker(_ root: String) throws -> Bool {
        let statement = try prepare(
            "SELECT 1 FROM items WHERE path = ? AND root_path = ? AND is_directory = 1 LIMIT 1"
        )
        defer { sqlite3_finalize(statement) }
        try bind(root, at: 1, to: statement)
        try bind(root, at: 2, to: statement)
        return sqlite3_step(statement) == SQLITE_ROW
    }

    public func removeRoot(_ rootPath: String) throws {
        let root = PathUtilities.normalizeRoot(rootPath)
        claimedDirectoryCache = claimedDirectoryCache.filter {
            !$0.key.hasPrefix(root + "\u{0}")
        }
        try transaction {
            try executeBound("DELETE FROM items WHERE root_path = ?", values: [.text(root)])
            try executeBound("DELETE FROM scan_queue WHERE root_path = ?", values: [.text(root)])
            try executeBound("DELETE FROM root_state WHERE root_path = ?", values: [.text(root)])
        }
    }

    public func pruneRoots(
        keeping rootPaths: [String],
        preserveCoveredDescendants: Bool = false
    ) throws {
        let keep = Set(rootPaths.map(PathUtilities.normalizeRoot))
        let statement = try prepare(
            "SELECT root_path FROM root_state UNION SELECT DISTINCT root_path FROM items"
        )
        var indexedRoots: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            indexedRoots.append(columnText(statement, index: 0))
        }
        sqlite3_finalize(statement)

        for root in indexedRoots where !keep.contains(root)
            && !(preserveCoveredDescendants && keep.contains(where: {
                PathUtilities.isSameOrDescendant(root, of: $0)
            })) {
            try removeRoot(root)
        }
    }

    public func removePathAndDescendants(_ path: String) throws {
        let normalized = PathUtilities.normalize(path)
        let lowerBound = normalized == "/" ? "/" : normalized + "/"
        let upperBound = normalized == "/" ? "0" : normalized + "0"
        try executeBound(
            "DELETE FROM items WHERE path = ? OR (path >= ? AND path < ?)",
            values: [.text(normalized), .text(lowerBound), .text(upperBound)]
        )
    }

    public func count() throws -> Int {
        let statement = try prepare("SELECT COUNT(*) FROM items")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    public func totalChangeCount() -> Int64 {
        Int64(sqlite3_total_changes(database))
    }

    public func item(atPath path: String) throws -> IndexedItem? {
        let sql = """
        SELECT path, root_path, name, parent_path, normalized_name, normalized_path,
               is_directory, size, modified_at
        FROM items WHERE path = ?
        """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(PathUtilities.normalize(path), at: 1, to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return readItem(from: statement)
    }

    public func lastProcessedEventID() throws -> UInt64? {
        guard let value = try metadataValue("last_fsevent_id") else { return nil }
        return UInt64(value)
    }

    public func saveProcessedEventID(_ eventID: UInt64) throws {
        let current = try lastProcessedEventID() ?? 0
        guard eventID > current else { return }
        try setMetadata("last_fsevent_id", value: String(eventID))
    }

    public func search(
        _ query: SearchQuery,
        rootPath: String? = nil,
        limit: Int = 500
    ) async throws -> [IndexedItem] {
        guard !query.isEmpty else { return [] }
        if let validationError = query.validationError {
            throw SearchQueryError.invalidRegularExpression(validationError)
        }
        try Task.checkCancellation()

        let interruptHandle = self.interruptHandle
        let operationID = interruptHandle?.beginOperation()
        defer {
            if let operationID { interruptHandle?.finishOperation(operationID) }
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try searchRows(query, rootPath: rootPath, limit: limit)
        } onCancel: {
            if let operationID { interruptHandle?.interrupt(operationID: operationID) }
        }
    }

    public func searchPage(
        _ query: SearchQuery,
        rootPath: String? = nil,
        afterRowID: Int64? = nil,
        limit: Int = 40
    ) async throws -> SearchPage {
        guard !query.isEmpty else {
            return SearchPage(items: [], nextRowID: nil, hasMore: false)
        }
        if let validationError = query.validationError {
            throw SearchQueryError.invalidRegularExpression(validationError)
        }
        try Task.checkCancellation()

        let interruptHandle = self.interruptHandle
        let operationID = interruptHandle?.beginOperation()
        defer {
            if let operationID { interruptHandle?.finishOperation(operationID) }
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try searchPageRows(
                query,
                rootPath: rootPath,
                afterRowID: afterRowID ?? 0,
                limit: max(1, min(limit, 500))
            )
        } onCancel: {
            if let operationID { interruptHandle?.interrupt(operationID: operationID) }
        }
    }

    private func searchPageRows(
        _ query: SearchQuery,
        rootPath: String?,
        afterRowID: Int64,
        limit: Int
    ) throws -> SearchPage {
        if query.mode == .regularExpression {
            return try searchRegularExpressionPage(
                query,
                rootPath: rootPath,
                afterRowID: afterRowID,
                limit: limit
            )
        }

        let ftsExpression = trigramIndexReady ? query.fts5Expression : nil
        let normalizedRoot = rootPath.map(PathUtilities.normalizeRoot)
        let match = "(i.normalized_name LIKE ? ESCAPE '\\' OR i.normalized_path LIKE ? ESCAPE '\\')"
        var whereParts = Array(repeating: match, count: query.terms.count)
        if ftsExpression != nil {
            whereParts.insert("items_fts MATCH ?", at: 0)
        }
        if normalizedRoot != nil {
            whereParts.insert("i.root_path = ?", at: ftsExpression == nil ? 0 : 1)
        }
        let rowIDColumn = ftsExpression == nil ? "i.rowid" : "items_fts.rowid"
        whereParts.append("\(rowIDColumn) > ?")
        let fromClause = ftsExpression == nil
            ? "FROM items AS i"
            : "FROM items AS i JOIN items_fts ON items_fts.rowid = i.rowid"
        let sql = """
        SELECT \(rowIDColumn), i.path, i.root_path, i.name, i.parent_path, i.normalized_name,
               i.normalized_path, i.is_directory, i.size, i.modified_at
        \(fromClause)
        WHERE \(whereParts.joined(separator: " AND "))
        ORDER BY \(rowIDColumn)
        LIMIT ?
        """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        if let ftsExpression {
            try bind(ftsExpression, at: index, to: statement)
            index += 1
        }
        if let normalizedRoot {
            try bind(normalizedRoot, at: index, to: statement)
            index += 1
        }
        for pattern in query.likePatterns {
            try bind(pattern, at: index, to: statement)
            index += 1
            try bind(pattern, at: index, to: statement)
            index += 1
        }
        sqlite3_bind_int64(statement, index, afterRowID)
        index += 1
        sqlite3_bind_int(statement, index, Int32(limit + 1))
        return try collectPage(statement, sql: sql, limit: limit)
    }

    private func searchRegularExpressionPage(
        _ query: SearchQuery,
        rootPath: String?,
        afterRowID: Int64,
        limit: Int
    ) throws -> SearchPage {
        guard let pattern = query.regularExpression else {
            return SearchPage(items: [], nextRowID: nil, hasMore: false)
        }
        let ftsExpression = trigramIndexReady ? query.regularExpressionFTS5Expression : nil
        let rowIDColumn = ftsExpression == nil ? "i.rowid" : "items_fts.rowid"
        let fromClause = ftsExpression == nil
            ? "FROM items AS i"
            : "FROM items AS i JOIN items_fts ON items_fts.rowid = i.rowid"
        let candidateClause = ftsExpression == nil ? "" : "items_fts MATCH ? AND "
        let normalizedRoot = rootPath.map(PathUtilities.normalizeRoot)
        let rootClause = normalizedRoot == nil ? "" : "i.root_path = ? AND "
        let sql = """
        SELECT \(rowIDColumn), i.path, i.root_path, i.name, i.parent_path, i.normalized_name,
               i.normalized_path, i.is_directory, i.size, i.modified_at
        \(fromClause)
        WHERE \(candidateClause)\(rootClause)\(rowIDColumn) > ?
          AND (regexp_ci(?, i.name) OR regexp_ci(?, i.path))
        ORDER BY \(rowIDColumn)
        LIMIT ?
        """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        var index: Int32 = 1
        if let ftsExpression {
            try bind(ftsExpression, at: index, to: statement)
            index += 1
        }
        if let normalizedRoot {
            try bind(normalizedRoot, at: index, to: statement)
            index += 1
        }
        sqlite3_bind_int64(statement, index, afterRowID)
        index += 1
        try bind(pattern, at: index, to: statement)
        index += 1
        try bind(pattern, at: index, to: statement)
        index += 1
        sqlite3_bind_int(statement, index, Int32(limit + 1))
        return try collectPage(statement, sql: sql, limit: limit)
    }

    private func collectPage(
        _ statement: OpaquePointer,
        sql: String,
        limit: Int
    ) throws -> SearchPage {
        var rows: [(rowID: Int64, item: IndexedItem)] = []
        rows.reserveCapacity(limit + 1)
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                rows.append((
                    rowID: sqlite3_column_int64(statement, 0),
                    item: readItem(from: statement, columnOffset: 1)
                ))
            } else if result == SQLITE_DONE {
                break
            } else if result == SQLITE_INTERRUPT && Task.isCancelled {
                throw CancellationError()
            } else {
                throw statementError(sql)
            }
        }
        try Task.checkCancellation()
        let hasMore = rows.count > limit
        if hasMore { rows.removeLast(rows.count - limit) }
        return SearchPage(
            items: rows.map(\.item),
            nextRowID: rows.last?.rowID,
            hasMore: hasMore
        )
    }

    private func searchRows(
        _ query: SearchQuery,
        rootPath: String?,
        limit: Int
    ) throws -> [IndexedItem] {
        if query.mode == .regularExpression {
            return try searchRegularExpression(query, rootPath: rootPath, limit: limit)
        }
        let ftsExpression = trigramIndexReady ? query.fts5Expression : nil
        let normalizedRoot = rootPath.map(PathUtilities.normalizeRoot)
        let match = "(i.normalized_name LIKE ? ESCAPE '\\' OR i.normalized_path LIKE ? ESCAPE '\\')"
        var whereParts = Array(repeating: match, count: query.terms.count)
        if ftsExpression != nil {
            whereParts.insert("items_fts MATCH ?", at: 0)
        }
        if normalizedRoot != nil {
            whereParts.insert("i.root_path = ?", at: ftsExpression == nil ? 0 : 1)
        }
        let nameMatch = Array(
            repeating: "i.normalized_name LIKE ? ESCAPE '\\'",
            count: query.terms.count
        ).joined(separator: " AND ")
        let fromClause = ftsExpression == nil
            ? "FROM items AS i"
            : "FROM items AS i JOIN items_fts ON items_fts.rowid = i.rowid"
        let sql = """
        SELECT i.path, i.root_path, i.name, i.parent_path, i.normalized_name, i.normalized_path,
               i.is_directory, i.size, i.modified_at
        \(fromClause)
        WHERE \(whereParts.joined(separator: " AND "))
        ORDER BY
            CASE
                WHEN i.normalized_name = ? THEN 0
                WHEN i.normalized_name LIKE ? ESCAPE '\\' THEN 1
                WHEN \(nameMatch) THEN 2
                ELSE 3
            END,
            length(i.name), i.normalized_name, i.normalized_path
        LIMIT ?
        """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        if let ftsExpression {
            try bind(ftsExpression, at: index, to: statement)
            index += 1
        }
        if let normalizedRoot {
            try bind(normalizedRoot, at: index, to: statement)
            index += 1
        }
        for pattern in query.likePatterns {
            try bind(pattern, at: index, to: statement)
            index += 1
            try bind(pattern, at: index, to: statement)
            index += 1
        }
        try bind(query.normalizedText, at: index, to: statement)
        index += 1
        try bind(SearchQuery.escapeLikeLiteral(query.normalizedText) + "%", at: index, to: statement)
        index += 1
        for pattern in query.likePatterns {
            try bind(pattern, at: index, to: statement)
            index += 1
        }
        sqlite3_bind_int(statement, index, Int32(max(1, min(limit, 500))))

        var results: [IndexedItem] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                results.append(readItem(from: statement))
            } else if result == SQLITE_DONE {
                break
            } else if result == SQLITE_INTERRUPT && Task.isCancelled {
                throw CancellationError()
            } else {
                throw statementError(sql)
            }
        }
        try Task.checkCancellation()
        return results
    }

    private func searchRegularExpression(
        _ query: SearchQuery,
        rootPath: String?,
        limit: Int
    ) throws -> [IndexedItem] {
        guard let pattern = query.regularExpression else { return [] }
        let ftsExpression = trigramIndexReady ? query.regularExpressionFTS5Expression : nil
        let fromClause = ftsExpression == nil
            ? "FROM items AS i"
            : "FROM items AS i JOIN items_fts ON items_fts.rowid = i.rowid"
        let candidateClause = ftsExpression == nil ? "" : "items_fts MATCH ? AND "
        let normalizedRoot = rootPath.map(PathUtilities.normalizeRoot)
        let rootClause = normalizedRoot == nil ? "" : "i.root_path = ? AND "
        let sql = """
        SELECT i.path, i.root_path, i.name, i.parent_path, i.normalized_name, i.normalized_path,
               i.is_directory, i.size, i.modified_at
        \(fromClause)
        WHERE \(candidateClause)\(rootClause)(regexp_ci(?, i.name) OR regexp_ci(?, i.path))
        ORDER BY length(i.name), i.normalized_name, i.normalized_path
        LIMIT ?
        """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        var index: Int32 = 1
        if let ftsExpression {
            try bind(ftsExpression, at: index, to: statement)
            index += 1
        }
        if let normalizedRoot {
            try bind(normalizedRoot, at: index, to: statement)
            index += 1
        }
        try bind(pattern, at: index, to: statement)
        index += 1
        try bind(pattern, at: index, to: statement)
        index += 1
        sqlite3_bind_int(statement, index, Int32(max(1, min(limit, 500))))

        var results: [IndexedItem] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                results.append(readItem(from: statement))
            } else if result == SQLITE_DONE {
                break
            } else if result == SQLITE_INTERRUPT && Task.isCancelled {
                throw CancellationError()
            } else {
                throw statementError(sql)
            }
        }
        try Task.checkCancellation()
        return results
    }

    private func currentGeneration(for rootPath: String) throws -> Int64? {
        let statement = try prepare("SELECT scan_generation FROM root_state WHERE root_path = ?")
        defer { sqlite3_finalize(statement) }
        try bind(PathUtilities.normalizeRoot(rootPath), at: 1, to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(statement, 0)
    }

    private func scanningGeneration(for rootPath: String) throws -> Int64? {
        let statement = try prepare(
            "SELECT scan_generation FROM root_state WHERE root_path = ? AND status = 'scanning'"
        )
        defer { sqlite3_finalize(statement) }
        try bind(PathUtilities.normalizeRoot(rootPath), at: 1, to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(statement, 0)
    }

    private func scanQueueCount(root: String, generation: Int64, state: String) throws -> Int {
        let statement = try prepare(
            """
            SELECT COUNT(*) FROM scan_queue
            WHERE root_path = ? AND scan_generation = ? AND state = ?
            """
        )
        defer { sqlite3_finalize(statement) }
        try bind(root, at: 1, to: statement)
        sqlite3_bind_int64(statement, 2, generation)
        try bind(state, at: 3, to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func scanQueueState(
        root: String,
        generation: Int64,
        directory: String
    ) throws -> String? {
        let statement = try prepare(
            """
            SELECT state FROM scan_queue
            WHERE root_path = ? AND scan_generation = ? AND directory_path = ?
            """
        )
        defer { sqlite3_finalize(statement) }
        try bind(root, at: 1, to: statement)
        sqlite3_bind_int64(statement, 2, generation)
        try bind(directory, at: 3, to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return columnText(statement, index: 0)
    }

    private func scanQueueCacheKey(root: String, generation: Int64) -> String {
        root + "\u{0}" + String(generation)
    }

    private func metadataValue(_ key: String) throws -> String? {
        let statement = try prepare("SELECT value FROM metadata WHERE key = ?")
        defer { sqlite3_finalize(statement) }
        try bind(key, at: 1, to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return columnText(statement, index: 0)
    }

    private func setMetadata(_ key: String, value: String) throws {
        try executeBound(
            """
            INSERT INTO metadata(key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """,
            values: [.text(key), .text(value)]
        )
    }

    private static func configure(_ database: OpaquePointer) throws {
        try executeDuringInitialization(database, sql: "PRAGMA journal_mode = WAL")
        try executeDuringInitialization(database, sql: "PRAGMA synchronous = NORMAL")
        try executeDuringInitialization(database, sql: "PRAGMA busy_timeout = 5000")
        try executeDuringInitialization(database, sql: "PRAGMA foreign_keys = ON")
        try executeDuringInitialization(database, sql: "PRAGMA cache_size = -65536")
        try executeDuringInitialization(database, sql: "PRAGMA mmap_size = 268435456")
        try executeDuringInitialization(database, sql: "PRAGMA temp_store = MEMORY")
        try executeDuringInitialization(database, sql: "PRAGMA wal_autocheckpoint = 65536")
        try registerRegularExpression(in: database)
    }

    private static func configureReadOnly(_ database: OpaquePointer) throws {
        try executeDuringInitialization(database, sql: "PRAGMA busy_timeout = 5000")
        try executeDuringInitialization(database, sql: "PRAGMA query_only = ON")
        try executeDuringInitialization(database, sql: "PRAGMA cache_size = -8192")
        try executeDuringInitialization(database, sql: "PRAGMA mmap_size = 67108864")
        try executeDuringInitialization(database, sql: "PRAGMA temp_store = MEMORY")
        try registerRegularExpression(in: database)
    }

    private static func registerRegularExpression(in database: OpaquePointer) throws {
        guard sqlite3_create_function_v2(
            database,
            "regexp_ci",
            2,
            SQLITE_UTF8 | SQLITE_DETERMINISTIC,
            nil,
            sqliteRegularExpression,
            nil,
            nil,
            nil
        ) == SQLITE_OK else {
            let message = sqlite3_errmsg(database).map { String(cString: $0) } ?? "unknown error"
            throw SQLiteIndexError.statement(sql: "register regexp_ci", message: message)
        }
    }

    private static func verifySupportedSchema(_ database: OpaquePointer) throws {
        guard let version = try metadataValue(in: database, key: "schema_version").flatMap(Int.init)
        else { return }
        if version < 1 || version > currentSchemaVersion {
            throw SQLiteIndexError.unsupportedSchema(version)
        }
    }

    private static func searchIndexIsReady(in database: OpaquePointer) throws -> Bool {
        try metadataValue(in: database, key: "search_index_version") == currentSearchIndexVersion
            && metadataValue(in: database, key: "fts_updates_enabled") == "1"
    }

    private static func initializeSchema(_ database: OpaquePointer) throws {
        try executeDuringInitialization(database, sql: """
        CREATE TABLE IF NOT EXISTS metadata(
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        )
        """)

        let originalVersion = try metadataValue(in: database, key: "schema_version").flatMap(Int.init)
        if let originalVersion,
           originalVersion < 1 || originalVersion > currentSchemaVersion {
            throw SQLiteIndexError.unsupportedSchema(originalVersion)
        }

        try executeDuringInitialization(database, sql: """
        CREATE TABLE IF NOT EXISTS items(
            path TEXT PRIMARY KEY,
            root_path TEXT NOT NULL,
            name TEXT NOT NULL,
            parent_path TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            normalized_path TEXT NOT NULL,
            is_directory INTEGER NOT NULL,
            size INTEGER,
            modified_at REAL,
            scan_generation INTEGER NOT NULL DEFAULT 0
        )
        """)
        if try !tableHasColumn(database, table: "items", column: "scan_generation") {
            try executeDuringInitialization(
                database,
                sql: "ALTER TABLE items ADD COLUMN scan_generation INTEGER NOT NULL DEFAULT 0"
            )
        }

        try executeDuringInitialization(database, sql: """
        CREATE TABLE IF NOT EXISTS root_state(
            root_path TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            updated_at REAL NOT NULL,
            scan_generation INTEGER NOT NULL DEFAULT 0
        )
        """)
        if try !tableHasColumn(database, table: "root_state", column: "scan_generation") {
            try executeDuringInitialization(
                database,
                sql: "ALTER TABLE root_state ADD COLUMN scan_generation INTEGER NOT NULL DEFAULT 0"
            )
        }

        try executeDuringInitialization(
            database,
            sql: "CREATE INDEX IF NOT EXISTS idx_items_root_generation ON items(root_path, scan_generation)"
        )
        // SQLite appends rowid to ordinary indexes. Keeping this narrower index
        // lets root-scoped keyset pages satisfy root_path + rowid + ORDER BY
        // without building a temporary B-tree for every short/fallback query.
        try executeDuringInitialization(
            database,
            sql: "CREATE INDEX IF NOT EXISTS idx_items_root ON items(root_path)"
        )
        try executeDuringInitialization(database, sql: "DROP INDEX IF EXISTS idx_items_name")

        try executeDuringInitialization(database, sql: """
        CREATE TABLE IF NOT EXISTS scan_queue(
            root_path TEXT NOT NULL,
            scan_generation INTEGER NOT NULL,
            directory_path TEXT NOT NULL,
            state TEXT NOT NULL,
            PRIMARY KEY(root_path, scan_generation, directory_path)
        )
        """)
        try executeDuringInitialization(database, sql: """
        CREATE INDEX IF NOT EXISTS idx_scan_queue_claim
        ON scan_queue(root_path, scan_generation, state, directory_path)
        """)

        if let originalVersion, originalVersion < 3 {
            try executeDuringInitialization(database, sql: "DROP TRIGGER IF EXISTS items_ai")
            try executeDuringInitialization(database, sql: "DROP TRIGGER IF EXISTS items_ad")
            try executeDuringInitialization(database, sql: "DROP TRIGGER IF EXISTS items_au")
            try executeDuringInitialization(database, sql: "DROP TABLE IF EXISTS items_fts")
            try executeDuringInitialization(
                database,
                sql: "DELETE FROM metadata WHERE key = 'search_index_version'"
            )
        }

        try executeDuringInitialization(database, sql: """
        CREATE VIRTUAL TABLE IF NOT EXISTS items_fts USING fts5(
            normalized_path,
            content = 'items',
            content_rowid = 'rowid',
            tokenize = 'trigram',
            detail = none,
            columnsize = 0
        )
        """)
        try executeDuringInitialization(database, sql: """
        INSERT INTO metadata(key, value) VALUES ('fts_updates_enabled', '1')
        ON CONFLICT(key) DO NOTHING
        """)
        try executeDuringInitialization(database, sql: "DROP TRIGGER IF EXISTS items_ai")
        try executeDuringInitialization(database, sql: "DROP TRIGGER IF EXISTS items_ad")
        try executeDuringInitialization(database, sql: "DROP TRIGGER IF EXISTS items_au")
        try executeDuringInitialization(database, sql: """
        CREATE TRIGGER items_ai AFTER INSERT ON items
        WHEN (SELECT value FROM metadata WHERE key = 'fts_updates_enabled') = '1' BEGIN
            INSERT INTO items_fts(rowid, normalized_path) VALUES (new.rowid, new.normalized_path);
        END
        """)
        try executeDuringInitialization(database, sql: """
        CREATE TRIGGER items_ad AFTER DELETE ON items
        WHEN (SELECT value FROM metadata WHERE key = 'fts_updates_enabled') = '1' BEGIN
            INSERT INTO items_fts(items_fts, rowid, normalized_path)
            VALUES ('delete', old.rowid, old.normalized_path);
        END
        """)
        try executeDuringInitialization(database, sql: """
        CREATE TRIGGER items_au AFTER UPDATE OF normalized_path ON items
        WHEN old.normalized_path != new.normalized_path
          AND (SELECT value FROM metadata WHERE key = 'fts_updates_enabled') = '1' BEGIN
            INSERT INTO items_fts(items_fts, rowid, normalized_path)
            VALUES ('delete', old.rowid, old.normalized_path);
            INSERT INTO items_fts(rowid, normalized_path) VALUES (new.rowid, new.normalized_path);
        END
        """)

        try setMetadata(
            in: database,
            key: "schema_version",
            value: String(currentSchemaVersion)
        )
        if originalVersion == nil, try itemCount(in: database) == 0 {
            try setMetadata(
                in: database,
                key: "search_index_version",
                value: currentSearchIndexVersion
            )
        }
    }

    private static func itemCount(in database: OpaquePointer) throws -> Int64 {
        let statement = try prepareDuringInitialization(database, sql: "SELECT COUNT(*) FROM items")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int64(statement, 0)
    }

    private static func maximumItemRowID(in database: OpaquePointer) throws -> Int64 {
        let statement = try prepareDuringInitialization(database, sql: "SELECT IFNULL(MAX(rowid), 0) FROM items")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int64(statement, 0)
    }

    private func maximumItemRowID() throws -> Int64 {
        let statement = try prepare("SELECT IFNULL(MAX(rowid), 0) FROM items")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int64(statement, 0)
    }

    private static func tableHasColumn(
        _ database: OpaquePointer,
        table: String,
        column: String
    ) throws -> Bool {
        let statement = try prepareDuringInitialization(database, sql: "PRAGMA table_info(\(table))")
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let pointer = sqlite3_column_text(statement, 1) else { continue }
            if String(cString: pointer) == column { return true }
        }
        return false
    }

    private static func metadataValue(in database: OpaquePointer, key: String) throws -> String? {
        let statement = try prepareDuringInitialization(
            database,
            sql: "SELECT value FROM metadata WHERE key = ?"
        )
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, key, -1, sqliteTransient) == SQLITE_OK else {
            let message = sqlite3_errmsg(database).map { String(cString: $0) } ?? "unknown error"
            throw SQLiteIndexError.bind(message: message)
        }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let pointer = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: pointer)
    }

    private static func setMetadata(
        in database: OpaquePointer,
        key: String,
        value: String
    ) throws {
        let sql = """
        INSERT INTO metadata(key, value) VALUES (?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
        """
        let statement = try prepareDuringInitialization(database, sql: sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, key, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, value, -1, sqliteTransient) == SQLITE_OK else {
            let message = sqlite3_errmsg(database).map { String(cString: $0) } ?? "unknown error"
            throw SQLiteIndexError.bind(message: message)
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
            let message = sqlite3_errmsg(database).map { String(cString: $0) } ?? "unknown error"
            throw SQLiteIndexError.statement(sql: sql, message: message)
        }
    }

    private static func executeDuringInitialization(_ database: OpaquePointer, sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorPointer) == SQLITE_OK else {
            let message: String
            if let errorPointer {
                message = String(cString: errorPointer)
                sqlite3_free(errorPointer)
            } else if let pointer = sqlite3_errmsg(database) {
                message = String(cString: pointer)
            } else {
                message = "unknown error"
            }
            throw SQLiteIndexError.statement(sql: sql, message: message)
        }
    }

    private static func prepareDuringInitialization(
        _ database: OpaquePointer,
        sql: String
    ) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            let message = sqlite3_errmsg(database).map { String(cString: $0) } ?? "unknown error"
            throw SQLiteIndexError.statement(sql: sql, message: message)
        }
        return statement
    }

    private func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func execute(_ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorPointer) == SQLITE_OK else {
            let message = errorPointer.map { String(cString: $0) } ?? currentErrorMessage
            sqlite3_free(errorPointer)
            throw SQLiteIndexError.statement(sql: sql, message: message)
        }
    }

    private func executeBound(_ sql: String, values: [BindValue]) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .text(let text):
                try bind(text, at: index, to: statement)
            case .double(let double):
                guard sqlite3_bind_double(statement, index, double) == SQLITE_OK else {
                    throw SQLiteIndexError.bind(message: currentErrorMessage)
                }
            case .int64(let integer):
                guard sqlite3_bind_int64(statement, index, integer) == SQLITE_OK else {
                    throw SQLiteIndexError.bind(message: currentErrorMessage)
                }
            }
        }
        try expectDone(statement, sql: sql)
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw statementError(sql)
        }
        return statement
    }

    private func bind(_ value: String, at index: Int32, to statement: OpaquePointer) throws {
        guard sqlite3_bind_text(statement, index, value, -1, sqliteTransient) == SQLITE_OK else {
            throw SQLiteIndexError.bind(message: currentErrorMessage)
        }
    }

    private func expectDone(_ statement: OpaquePointer, sql: String) throws {
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw statementError(sql)
        }
    }

    private func readItem(from statement: OpaquePointer, columnOffset: Int32 = 0) -> IndexedItem {
        let size: Int64? = sqlite3_column_type(statement, columnOffset + 7) == SQLITE_NULL
            ? nil
            : sqlite3_column_int64(statement, columnOffset + 7)
        let modifiedAt: Date? = sqlite3_column_type(statement, columnOffset + 8) == SQLITE_NULL
            ? nil
            : Date(timeIntervalSince1970: sqlite3_column_double(statement, columnOffset + 8))

        return IndexedItem(
            storedPath: columnText(statement, index: columnOffset),
            rootPath: columnText(statement, index: columnOffset + 1),
            name: columnText(statement, index: columnOffset + 2),
            parentPath: columnText(statement, index: columnOffset + 3),
            normalizedName: columnText(statement, index: columnOffset + 4),
            normalizedPath: columnText(statement, index: columnOffset + 5),
            isDirectory: sqlite3_column_int(statement, columnOffset + 6) != 0,
            size: size,
            modifiedAt: modifiedAt
        )
    }

    private func columnText(_ statement: OpaquePointer, index: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: pointer)
    }

    private var currentErrorMessage: String {
        database.flatMap { sqlite3_errmsg($0) }.map(String.init(cString:)) ?? "unknown error"
    }

    private func statementError(_ sql: String) -> SQLiteIndexError {
        .statement(sql: sql, message: currentErrorMessage)
    }
}

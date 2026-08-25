import Foundation

public struct ScanReport: Equatable, Sendable {
    public let indexedCount: Int
    public let skippedCount: Int

    public init(indexedCount: Int, skippedCount: Int) {
        self.indexedCount = indexedCount
        self.skippedCount = skippedCount
    }
}

public enum FileScannerError: LocalizedError {
    case rootUnavailable(String)
    case rootIsNotDirectory(String)
    case cannotCreateEnumerator(String)

    public var errorDescription: String? {
        switch self {
        case .rootUnavailable(let path):
            return "索引目录不可访问：\(path)"
        case .rootIsNotDirectory(let path):
            return "索引根不是目录：\(path)"
        case .cannotCreateEnumerator(let path):
            return "无法枚举索引目录：\(path)"
        }
    }
}

public struct ScanDirectoryCompletion: Equatable, Sendable {
    public let directoryPath: String
    public let childDirectories: [String]

    public init(directoryPath: String, childDirectories: [String]) {
        self.directoryPath = directoryPath
        self.childDirectories = childDirectories
    }
}

public struct FileScanner: Sendable {
    public init() {}

    public func scanQueued(
        rootPath: String,
        indexedRootPath: String? = nil,
        excludedPaths: [String] = [],
        workerCount: Int = 4,
        batchSize: Int = 32_768,
        claimDirectory: @escaping @Sendable () async throws -> ScanDirectoryClaim,
        onBatch: @escaping @Sendable ([IndexedItem]) async throws -> Void,
        completeDirectories: @escaping @Sendable ([ScanDirectoryCompletion]) async throws -> Bool,
        onMissingDirectory: @escaping @Sendable (String) async throws -> Void,
        onProgress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) async throws -> ScanReport {
        let normalizedRoot = PathUtilities.normalizeRoot(rootPath)
        let normalizedIndexedRoot = PathUtilities.normalizeRoot(indexedRootPath ?? rootPath)
        let normalizedExclusions = RootSet.minimal(excludedPaths)
        let safeWorkerCount = max(1, min(workerCount, 4))
        let safeBatchSize = max(1, batchSize)
        let progress = ScanProgressAccumulator()

        func isExcluded(_ path: String) -> Bool {
            normalizedExclusions.contains { exclusion in
                path == exclusion || exclusion == "/" || path.hasPrefix(exclusion + "/")
            }
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<safeWorkerCount {
                group.addTask(priority: .utility) {
                    let fileManager = FileManager()
                    let keys: [URLResourceKey] = [
                        .isDirectoryKey,
                        .isPackageKey,
                        .isSymbolicLinkKey
                    ]
                    var items: [IndexedItem] = []
                    items.reserveCapacity(safeBatchSize)
                    var completions: [ScanDirectoryCompletion] = []
                    completions.reserveCapacity(512)

                    func flushItems() async throws {
                        guard !items.isEmpty else { return }
                        let batch = items
                        items.removeAll(keepingCapacity: true)
                        try await onBatch(batch)
                        let count = await progress.addIndexed(batch.count)
                        await onProgress(count)
                    }

                    func commitStagedDirectories() async throws -> Bool {
                        guard !completions.isEmpty else { return true }
                        try await flushItems()
                        let ready = completions
                        completions.removeAll(keepingCapacity: true)
                        return try await completeDirectories(ready)
                    }

                    func stageCompletion(_ directory: String, children: [String]) async throws -> Bool {
                        completions.append(ScanDirectoryCompletion(
                            directoryPath: directory,
                            childDirectories: children
                        ))
                        if completions.count >= 512 {
                            return try await commitStagedDirectories()
                        }
                        return true
                    }

                    while true {
                        try Task.checkCancellation()
                        switch try await claimDirectory() {
                        case .finished:
                            guard try await commitStagedDirectories() else { return }
                            return
                        case .waiting:
                            if completions.isEmpty {
                                try await Task.sleep(nanoseconds: 5_000_000)
                            } else {
                                guard try await commitStagedDirectories() else { return }
                            }
                        case .directory(let claimedPath):
                            let directory = PathUtilities.normalizeRoot(claimedPath)
                            if isExcluded(directory) {
                                guard try await stageCompletion(directory, children: []) else { return }
                                continue
                            }

                            var isDirectory: ObjCBool = false
                            guard fileManager.fileExists(atPath: directory, isDirectory: &isDirectory),
                                  isDirectory.boolValue else {
                                try await onMissingDirectory(directory)
                                guard try await stageCompletion(directory, children: []) else { return }
                                continue
                            }

                            let directoryURL = URL(fileURLWithPath: directory, isDirectory: true)
                            let children: [URL]
                            do {
                                children = try fileManager.contentsOfDirectory(
                                    at: directoryURL,
                                    includingPropertiesForKeys: keys,
                                    options: []
                                )
                            } catch {
                                await progress.addSkipped()
                                guard try await stageCompletion(directory, children: []) else { return }
                                continue
                            }

                            var childDirectories: [String] = []
                            if directory == normalizedRoot {
                                items.append(IndexedItem.makeFast(
                                    from: directoryURL,
                                    rootPath: normalizedIndexedRoot,
                                    isDirectory: true
                                ))
                            }

                            for child in children {
                                try Task.checkCancellation()
                                let path = PathUtilities.normalize(child.path)
                                if isExcluded(path) { continue }
                                guard let values = try? child.resourceValues(forKeys: Set(keys)) else {
                                    await progress.addSkipped()
                                    continue
                                }
                                let childIsDirectory = values.isDirectory == true || child.hasDirectoryPath
                                items.append(IndexedItem.makeFast(
                                    from: child,
                                    rootPath: normalizedIndexedRoot,
                                    isDirectory: childIsDirectory
                                ))
                                if childIsDirectory,
                                   values.isPackage != true,
                                   values.isSymbolicLink != true {
                                    childDirectories.append(path)
                                }
                                if items.count >= safeBatchSize { try await flushItems() }
                            }
                            guard try await stageCompletion(
                                directory,
                                children: childDirectories
                            ) else { return }
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
        return await progress.report()
    }

    public func scan(
        rootPath: String,
        indexedRootPath: String? = nil,
        excludedPaths: [String] = [],
        batchSize: Int = 32_768,
        onBatch: @escaping @Sendable ([IndexedItem]) async throws -> Void,
        onProgress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) async throws -> ScanReport {
        let normalizedRoot = PathUtilities.normalizeRoot(rootPath)
        let normalizedIndexedRoot = PathUtilities.normalizeRoot(indexedRootPath ?? rootPath)
        let normalizedExclusions = RootSet.minimal(excludedPaths)
        let safeBatchSize = max(1, batchSize)

        return try await Task.detached(priority: .utility) {
            let fileManager = FileManager.default
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: normalizedRoot, isDirectory: &isDirectory) else {
                throw FileScannerError.rootUnavailable(normalizedRoot)
            }
            guard isDirectory.boolValue else {
                throw FileScannerError.rootIsNotDirectory(normalizedRoot)
            }

            func isExcluded(_ path: String) -> Bool {
                return normalizedExclusions.contains { exclusion in
                    path == exclusion
                        || exclusion == "/"
                        || path.hasPrefix(exclusion + "/")
                }
            }

            if isExcluded(normalizedRoot) {
                return ScanReport(indexedCount: 0, skippedCount: 0)
            }

            var skipped = 0
            var indexed = 0
            var batch: [IndexedItem] = []
            batch.reserveCapacity(safeBatchSize)
            var pendingWrites: [Task<Void, Error>] = []
            pendingWrites.reserveCapacity(3)
            defer { pendingWrites.forEach { $0.cancel() } }

            func enqueueBatch() async throws {
                guard !batch.isEmpty else { return }
                let ready = batch
                batch.removeAll(keepingCapacity: true)
                let write = Task(priority: .utility) {
                    try Task.checkCancellation()
                    try await onBatch(ready)
                }
                pendingWrites.append(write)
                await onProgress(indexed)
                if pendingWrites.count >= 3 {
                    let oldest = pendingWrites.removeFirst()
                    try await oldest.value
                }
            }

            func append(_ item: IndexedItem) async throws {
                batch.append(item)
                indexed += 1
                if batch.count >= safeBatchSize {
                    try await enqueueBatch()
                }
            }

            let rootURL = URL(fileURLWithPath: normalizedRoot, isDirectory: true)
            try await append(IndexedItem.makeFast(
                from: rootURL,
                rootPath: normalizedIndexedRoot,
                isDirectory: true
            ))

            guard let enumerator = fileManager.enumerator(
                at: rootURL,
                includingPropertiesForKeys: nil,
                options: [.skipsPackageDescendants],
                errorHandler: { _, _ in
                    skipped += 1
                    return true
                }
            ) else {
                throw FileScannerError.cannotCreateEnumerator(normalizedRoot)
            }

            while let value = enumerator.nextObject() {
                guard let url = value as? URL else { continue }
                try Task.checkCancellation()
                if isExcluded(url.path) {
                    enumerator.skipDescendants()
                    continue
                }
                try await append(IndexedItem.makeFast(
                    from: url,
                    rootPath: normalizedIndexedRoot,
                    isDirectory: url.hasDirectoryPath
                ))
            }

            try await enqueueBatch()
            for write in pendingWrites {
                try await write.value
            }
            pendingWrites.removeAll(keepingCapacity: false)
            return ScanReport(indexedCount: indexed, skippedCount: skipped)
        }.value
    }
}

private actor ScanProgressAccumulator {
    private var indexed = 0
    private var skipped = 0

    func addIndexed(_ count: Int) -> Int {
        indexed += count
        return indexed
    }

    func addSkipped() {
        skipped += 1
    }

    func report() -> ScanReport {
        ScanReport(indexedCount: indexed, skippedCount: skipped)
    }
}

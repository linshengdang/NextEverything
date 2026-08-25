import Foundation
import XCTest
@testable import SwiftFindCore

final class FileScannerTests: XCTestCase {
    func testRecursivelyScansMetadataAndHiddenItems() async throws {
        let root = try temporaryDirectory(named: "scan-root")
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: nested.appendingPathComponent("Report.txt"))
        try Data().write(to: root.appendingPathComponent(".hidden"))
        let collector = ItemCollector()

        let report = try await FileScanner().scan(rootPath: root.path, batchSize: 2) { batch in
            await collector.append(batch)
        }
        let items = await collector.items

        XCTAssertEqual(report.indexedCount, 4)
        XCTAssertEqual(Set(items.map(\.name)), Set([root.lastPathComponent, "nested", "Report.txt", ".hidden"]))
        XCTAssertNil(items.first(where: { $0.name == "Report.txt" })?.size)
        XCTAssertTrue(items.first(where: { $0.name == "nested" })?.isDirectory == true)
        XCTAssertTrue(items.allSatisfy { $0.rootPath == PathUtilities.normalizeRoot(root.path) })
    }

    func testDoesNotTraverseSymbolicLinkDirectory() async throws {
        let root = try temporaryDirectory(named: "symlink-root")
        let outside = try temporaryDirectory(named: "outside")
        try Data("secret".utf8).write(to: outside.appendingPathComponent("outside.txt"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked-folder"),
            withDestinationURL: outside
        )
        let collector = ItemCollector()

        _ = try await FileScanner().scan(rootPath: root.path) { batch in
            await collector.append(batch)
        }
        let items = await collector.items

        XCTAssertTrue(items.contains { $0.name == "linked-folder" })
        XCTAssertFalse(items.contains { $0.name == "outside.txt" })
        XCTAssertTrue(items.allSatisfy { PathUtilities.isSameOrDescendant($0.path, of: root.path) })
    }

    func testSubtreeScanStoresOriginalIndexedRoot() async throws {
        let root = try temporaryDirectory(named: "indexed-root")
        let subtree = root.appendingPathComponent("subtree", isDirectory: true)
        try FileManager.default.createDirectory(at: subtree, withIntermediateDirectories: true)
        let collector = ItemCollector()

        _ = try await FileScanner().scan(rootPath: subtree.path, indexedRootPath: root.path) { batch in
            await collector.append(batch)
        }
        let items = await collector.items

        XCTAssertFalse(items.isEmpty)
        XCTAssertTrue(items.allSatisfy { $0.rootPath == PathUtilities.normalizeRoot(root.path) })
    }

    func testSkipsPackageDescendants() async throws {
        let root = try temporaryDirectory(named: "package-root")
        let package = root.appendingPathComponent("Example.app", isDirectory: true)
        let contents = package.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try Data().write(to: contents.appendingPathComponent("inside.bin"))
        let collector = ItemCollector()

        _ = try await FileScanner().scan(rootPath: root.path) { batch in
            await collector.append(batch)
        }
        let items = await collector.items
        let names = Set(items.map(\.name))

        XCTAssertTrue(names.contains("Example.app"))
        XCTAssertFalse(names.contains("Contents"))
        XCTAssertFalse(names.contains("inside.bin"))
    }

    func testSkipsExcludedDirectoryAndContinuesWithSiblings() async throws {
        let root = try temporaryDirectory(named: "excluded-root")
        let excluded = root.appendingPathComponent("index-data", isDirectory: true)
        let included = root.appendingPathComponent("documents", isDirectory: true)
        try FileManager.default.createDirectory(at: excluded, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: included, withIntermediateDirectories: true)
        try Data().write(to: excluded.appendingPathComponent("index.sqlite3-wal"))
        try Data().write(to: included.appendingPathComponent("keep.pdf"))
        let collector = ItemCollector()

        _ = try await FileScanner().scan(
            rootPath: root.path,
            excludedPaths: [excluded.path],
            batchSize: 2
        ) { batch in
            await collector.append(batch)
        }
        let items = await collector.items
        let paths = Set(items.map(\.path))

        XCTAssertFalse(
            paths.contains(PathUtilities.normalize(excluded.path)),
            "Excluded directory was indexed: \(paths.sorted())"
        )
        XCTAssertFalse(
            paths.contains { PathUtilities.isSameOrDescendant($0, of: excluded.path) },
            "Excluded descendant was indexed: \(paths.sorted())"
        )
        XCTAssertTrue(
            paths.contains(PathUtilities.normalizeRoot(included.appendingPathComponent("keep.pdf").path)),
            "Included sibling was missing: \(paths.sorted())"
        )
    }

    func testQueuedParallelScanHandlesPackagesSymlinksAndExclusions() async throws {
        let root = try temporaryDirectory(named: "queued-root")
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        let package = root.appendingPathComponent("Example.app", isDirectory: true)
        let excluded = root.appendingPathComponent("index-data", isDirectory: true)
        let outside = try temporaryDirectory(named: "queued-outside")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: package.appendingPathComponent("Contents", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: excluded, withIntermediateDirectories: true)
        try Data().write(to: nested.appendingPathComponent("keep.pdf"))
        try Data().write(to: package.appendingPathComponent("Contents/inside.bin"))
        try Data().write(to: excluded.appendingPathComponent("index.sqlite3-wal"))
        try Data().write(to: outside.appendingPathComponent("outside.txt"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked-folder"),
            withDestinationURL: outside
        )

        let store = try SQLiteIndexStore(path: ":memory:")
        let generation = try await store.beginReplacement(for: root.path)
        let prepared = try await store.prepareScanQueue(for: root.path, generation: generation)
        XCTAssertTrue(prepared)
        let report = try await FileScanner().scanQueued(
            rootPath: root.path,
            excludedPaths: [excluded.path],
            workerCount: 4,
            batchSize: 2,
            claimDirectory: {
                try await store.claimNextScanDirectory(for: root.path, generation: generation)
            },
            onBatch: { batch in
                try await store.upsert(batch, scanGeneration: generation)
            },
            completeDirectories: { completions in
                try await store.completeScanDirectories(
                    for: root.path,
                    generation: generation,
                    directories: completions
                )
            },
            onMissingDirectory: { directory in
                try await store.removePathAndDescendants(directory)
            }
        )
        let finished = try await store.finishReplacement(for: root.path, generation: generation)
        let result = try await store.search(SearchQuery("*"))
        let paths = Set(result.map(\.path))
        let canonicalRoot = PathUtilities.normalizeRoot(root.path)
        XCTAssertTrue(finished)
        XCTAssertTrue(report.indexedCount >= 5)
        XCTAssertTrue(paths.contains(canonicalRoot + "/nested/keep.pdf"))
        XCTAssertTrue(paths.contains(canonicalRoot + "/Example.app"))
        XCTAssertTrue(paths.contains(canonicalRoot + "/linked-folder"))
        XCTAssertFalse(paths.contains(canonicalRoot + "/Example.app/Contents/inside.bin"))
        XCTAssertFalse(paths.contains(canonicalRoot + "/index-data"))
        XCTAssertFalse(paths.contains(PathUtilities.normalizeRoot(outside.path) + "/outside.txt"))
    }

    func testQueuedScanCancellationReturnsProcessingDirectoryToPendingOnResume() async throws {
        let root = try temporaryDirectory(named: "queued-cancel")
        try Data().write(to: root.appendingPathComponent("resume.pdf"))
        let store = try SQLiteIndexStore(path: ":memory:")
        let generation = try await store.beginReplacement(for: root.path)
        _ = try await store.prepareScanQueue(for: root.path, generation: generation)

        do {
            _ = try await FileScanner().scanQueued(
                rootPath: root.path,
                workerCount: 1,
                batchSize: 1,
                claimDirectory: {
                    try await store.claimNextScanDirectory(for: root.path, generation: generation)
                },
                onBatch: { _ in throw CancellationError() },
                completeDirectories: { completions in
                    try await store.completeScanDirectories(
                        for: root.path,
                        generation: generation,
                        directories: completions
                    )
                },
                onMissingDirectory: { _ in }
            )
            XCTFail("Expected queued scan cancellation")
        } catch is CancellationError {
            // Expected.
        }
        let interruptedCounts = try await store.scanQueueStateCounts(
            for: root.path,
            generation: generation
        )
        XCTAssertEqual(interruptedCounts["processing"], 1)

        let resumed = try await store.prepareScanQueue(for: root.path, generation: generation)
        XCTAssertTrue(resumed)
        _ = try await FileScanner().scanQueued(
            rootPath: root.path,
            workerCount: 1,
            claimDirectory: {
                try await store.claimNextScanDirectory(for: root.path, generation: generation)
            },
            onBatch: { batch in
                try await store.upsert(batch, scanGeneration: generation)
            },
            completeDirectories: { completions in
                try await store.completeScanDirectories(
                    for: root.path,
                    generation: generation,
                    directories: completions
                )
            },
            onMissingDirectory: { _ in }
        )
        let finished = try await store.finishReplacement(for: root.path, generation: generation)
        let stored = try await store.item(
            atPath: PathUtilities.normalizeRoot(root.path) + "/resume.pdf"
        )
        XCTAssertTrue(finished)
        XCTAssertNotNil(stored)
    }

    private func temporaryDirectory(named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NextEveryThingTests-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }
}

private actor ItemCollector {
    private(set) var items: [IndexedItem] = []

    func append(_ batch: [IndexedItem]) {
        items.append(contentsOf: batch)
    }
}

import CoreServices
import Foundation

private enum SmokeError: Error {
    case failed(String)
}

private actor SmokeCollector {
    private(set) var items: [IndexedItem] = []

    func append(_ batch: [IndexedItem]) {
        items.append(contentsOf: batch)
    }
}

@main
struct CoreSmoke {
    static func main() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let generation = try await store.beginReplacement(for: "/benchmark")
        let partial = IndexedItem(
            path: "/benchmark/existing.pdf",
            rootPath: "/benchmark",
            isDirectory: false
        )
        try await store.upsert([partial], scanGeneration: generation)
        let resumed = try await store.beginReplacement(
            for: "/benchmark",
            resumeIfIncomplete: true
        )
        try require(resumed == generation, "incomplete generation did not resume")

        let before = await store.totalChangeCount()
        try await store.upsert([partial], scanGeneration: generation)
        let after = await store.totalChangeCount()
        try require(after == before, "identical upsert changed a row")

        for batchStart in stride(from: 0, to: 100_000, by: 10_000) {
            let items = (batchStart..<(batchStart + 10_000)).map { index in
                let name = index == 73_421 ? "needle-report.pdf" : "ordinary-\(index).pdf"
                return IndexedItem(
                    path: "/benchmark/folder-\(index % 1_000)/\(name)",
                    rootPath: "/benchmark",
                    isDirectory: false
                )
            }
            try await store.upsert(items, scanGeneration: generation)
        }
        let finished = try await store.finishReplacement(
            for: "/benchmark",
            generation: generation
        )
        try require(finished, "replacement did not finish")

        let broadStart = ContinuousClock.now
        let first = try await store.searchPage(SearchQuery("ordinary"), limit: 40)
        let broadMS = milliseconds(ContinuousClock.now - broadStart)
        let second = try await store.searchPage(
            SearchQuery("ordinary"),
            afterRowID: first.nextRowID,
            limit: 100
        )
        try require(first.items.count == 40 && first.hasMore, "first page is incomplete")
        try require(second.items.count == 100, "continuation page is incomplete")
        try require(
            Set(first.items.map(\.id)).isDisjoint(with: Set(second.items.map(\.id))),
            "pages overlap"
        )

        let selectiveStart = ContinuousClock.now
        let selective = try await store.searchPage(SearchQuery("needle report"), limit: 40)
        let selectiveMS = milliseconds(ContinuousClock.now - selectiveStart)
        try require(selective.items.count == 1, "selective page returned the wrong result")
        let glob = try await store.searchPage(SearchQuery(#"\*.pdf"#), limit: 40)
        let regex = try await store.searchPage(
            SearchQuery(#"regex:^needle-report\.pdf$"#),
            limit: 40
        )
        try require(glob.items.count == 40 && glob.hasMore, "glob page did not stream")
        try require(regex.items.map(\.name) == ["needle-report.pdf"], "regex page did not match")

        let excluded = EventCoalescer.coalesce(
            [
                FileSystemEvent(
                    path: "/benchmark/index/index.sqlite3-wal",
                    flags: FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped)
                ),
                FileSystemEvent(path: "/benchmark/new.pdf", flags: 0)
            ],
            roots: ["/benchmark"],
            excludedPaths: ["/benchmark/index"]
        )
        try require(excluded.fullScanRoots.isEmpty, "excluded event requested a full scan")
        try require(excluded.changedPaths == ["/benchmark/new.pdf"], "valid event was lost")

        let scanRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("NextEveryThing-CoreSmoke-\(UUID().uuidString)", isDirectory: true)
        let excludedDirectory = scanRoot.appendingPathComponent("index", isDirectory: true)
        let includedDirectory = scanRoot.appendingPathComponent("documents", isDirectory: true)
        try FileManager.default.createDirectory(at: excludedDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: includedDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scanRoot) }
        try Data().write(to: excludedDirectory.appendingPathComponent("index.sqlite3-wal"))
        try Data().write(to: includedDirectory.appendingPathComponent("visible.pdf"))
        let collector = SmokeCollector()
        _ = try await FileScanner().scan(
            rootPath: scanRoot.path,
            excludedPaths: [excludedDirectory.path],
            batchSize: 2
        ) { batch in
            await collector.append(batch)
        }
        let scannedItems = await collector.items
        try require(
            !scannedItems.contains { PathUtilities.isSameOrDescendant($0.path, of: excludedDirectory.path) },
            "scanner entered the excluded database directory"
        )
        try require(scannedItems.contains { $0.name == "visible.pdf" }, "scanner lost a valid sibling")

        print(String(format: "Core smoke passed: broad page %.3f ms, selective page %.3f ms", broadMS, selectiveMS))
    }

    private static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw SmokeError.failed(message) }
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let seconds = Double(duration.components.seconds)
        let fractional = Double(duration.components.attoseconds) / 1_000_000_000_000_000_000
        return (seconds + fractional) * 1_000
    }
}

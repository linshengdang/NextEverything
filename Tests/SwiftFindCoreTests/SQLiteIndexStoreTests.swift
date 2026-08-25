import Foundation
import SQLite3
import XCTest
@testable import SwiftFindCore

final class SQLiteIndexStoreTests: XCTestCase {
    func testCreatesSchemaUpsertsAndReopens() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("index.sqlite3").path
        let store = try SQLiteIndexStore(path: databasePath)
        let original = item("/tmp/root/report.txt", root: "/tmp/root", size: 10)
        let updated = item("/tmp/root/report.txt", root: "/tmp/root", size: 99)

        try await store.upsert([original, updated])
        let firstCount = try await store.count()
        let storedUpdated = try await store.item(atPath: original.path)
        XCTAssertEqual(firstCount, 1)
        XCTAssertEqual(storedUpdated?.size, 99)

        let reopened = try SQLiteIndexStore(path: databasePath)
        let reopenedCount = try await reopened.count()
        let reopenedItem = try await reopened.item(atPath: original.path)
        XCTAssertEqual(reopenedCount, 1)
        XCTAssertEqual(reopenedItem?.name, "report.txt")
    }

    func testSearchUsesAndSemanticsAndFolding() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/docs/Résumé Final.pdf", root: "/docs"),
            item("/docs/resume-draft.pdf", root: "/docs"),
            item("/docs/final-notes.txt", root: "/docs")
        ])

        let result = try await store.search(SearchQuery("RESUME final"))
        let emptyResult = try await store.search(SearchQuery("   "))

        XCTAssertEqual(result.map(\.name), ["Résumé Final.pdf"])
        XCTAssertTrue(emptyResult.isEmpty)
    }

    func testLikeCharactersRemainLiteral() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item(#"/docs/100%_done\draft.txt"#, root: "/docs"),
            item("/docs/100XXdone-other.txt", root: "/docs")
        ])

        let result = try await store.search(SearchQuery(#"%_done\draft"#))

        XCTAssertEqual(result.map(\.name), [#"100%_done\draft.txt"#])
    }

    func testWildcardAndRegularExpressionSearch() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/docs/Report Final.pdf", root: "/docs"),
            item("/docs/report-draft.txt", root: "/docs"),
            item("/docs/notes.pdf", root: "/docs")
        ])

        let pdf = try await store.search(SearchQuery(#"\*.pdf"#))
        let contains = try await store.search(SearchQuery(#"\*draft\*"#))
        let regex = try await store.search(SearchQuery(#"regex:^report.*\.pdf$"#))

        XCTAssertEqual(Set(pdf.map(\.name)), Set(["Report Final.pdf", "notes.pdf"]))
        XCTAssertEqual(contains.map(\.name), ["report-draft.txt"])
        XCTAssertEqual(regex.map(\.name), ["Report Final.pdf"])
    }

    func testFTSQuotedPhraseRemainsLiteral() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item(#"/docs/a"bc-report.txt"#, root: "/docs"),
            item("/docs/abc-report.txt", root: "/docs")
        ])

        let result = try await store.search(SearchQuery(#"a"bc"#))

        XCTAssertEqual(result.map(\.name), [#"a"bc-report.txt"#])
    }

    func testRankingAndLimit() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/docs/report", root: "/docs"),
            item("/docs/report-final.pdf", root: "/docs"),
            item("/docs/annual-report.pdf", root: "/docs"),
            item("/docs/report-folder/notes.txt", root: "/docs")
        ])

        let result = try await store.search(SearchQuery("report"), limit: 3)

        XCTAssertEqual(result.map(\.name), ["report", "report-final.pdf", "annual-report.pdf"])
    }

    func testRootAndSubtreeDeletionAreBoundarySafe() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/root/a/file.txt", root: "/root"),
            item("/root/a/child/file.txt", root: "/root"),
            item("/root/ab/keep.txt", root: "/root"),
            item("/other/keep.txt", root: "/other")
        ])

        try await store.removePathAndDescendants("/root/a")
        let removedItem = try await store.item(atPath: "/root/a/file.txt")
        let boundaryItem = try await store.item(atPath: "/root/ab/keep.txt")
        XCTAssertNil(removedItem)
        XCTAssertNotNil(boundaryItem)

        try await store.removeRoot("/root")
        let remainingCount = try await store.count()
        let otherItem = try await store.item(atPath: "/other/keep.txt")
        XCTAssertEqual(remainingCount, 1)
        XCTAssertNotNil(otherItem)
    }

    func testRootReplacementState() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([item("/root/old.txt", root: "/root")])

        let generation = try await store.beginReplacement(for: "/root")
        let replacingCount = try await store.count()
        let incomplete = try await store.incompleteRoots()
        XCTAssertEqual(replacingCount, 1)
        XCTAssertEqual(incomplete, ["/root"])

        try await store.upsert(
            [item("/root/current.txt", root: "/root")],
            scanGeneration: generation
        )
        let finished = try await store.finishReplacement(for: "/root", generation: generation)
        let completed = try await store.incompleteRoots()
        let old = try await store.item(atPath: "/root/old.txt")
        let current = try await store.item(atPath: "/root/current.txt")
        XCTAssertTrue(finished)
        XCTAssertTrue(completed.isEmpty)
        XCTAssertNil(old)
        XCTAssertNotNil(current)
    }

    func testIncompleteReplacementResumesGenerationButFreshReplacementAdvances() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let first = try await store.beginReplacement(for: "/root")
        try await store.upsert(
            [item("/root/already-indexed.txt", root: "/root")],
            scanGeneration: first
        )

        let resumed = try await store.beginReplacement(
            for: "/root",
            resumeIfIncomplete: true
        )
        let fresh = try await store.beginReplacement(
            for: "/root",
            resumeIfIncomplete: false
        )

        XCTAssertEqual(resumed, first)
        XCTAssertEqual(fresh, first + 1)
        let retained = try await store.item(atPath: "/root/already-indexed.txt")
        XCTAssertNotNil(retained)
    }

    func testIdenticalSameGenerationUpsertDoesNotWriteAgain() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let generation = try await store.beginReplacement(for: "/root")
        let unchanged = item("/root/unchanged.pdf", root: "/root", size: 42)
        try await store.upsert([unchanged], scanGeneration: generation)
        let changesBefore = await store.totalChangeCount()

        try await store.upsert([unchanged], scanGeneration: generation)
        let changesAfter = await store.totalChangeCount()

        XCTAssertEqual(changesAfter, changesBefore)
    }

    func testSearchPagesAreStableNonOverlappingAndPreserveModes() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert((0..<12).map {
            item("/docs/report-\($0).pdf", root: "/docs")
        } + [item("/docs/report-notes.txt", root: "/docs")])

        var cursor: Int64?
        var names: [String] = []
        repeat {
            let page = try await store.searchPage(
                SearchQuery(#"\*.pdf"#),
                afterRowID: cursor,
                limit: 5
            )
            names.append(contentsOf: page.items.map(\.name))
            cursor = page.nextRowID
            if !page.hasMore { break }
        } while true

        let contains = try await store.searchPage(SearchQuery(#"\*report-1\*"#), limit: 40)
        let regex = try await store.searchPage(
            SearchQuery(#"regex:^report-(3|7)\.pdf$"#),
            limit: 40
        )

        XCTAssertEqual(names.count, 12)
        XCTAssertEqual(Set(names).count, 12)
        XCTAssertTrue(names.allSatisfy { $0.hasSuffix(".pdf") })
        XCTAssertEqual(Set(contains.items.map(\.name)), Set(["report-1.pdf", "report-10.pdf", "report-11.pdf"]))
        XCTAssertEqual(Set(regex.items.map(\.name)), Set(["report-3.pdf", "report-7.pdf"]))
    }

    func testRootScopedSearchPreservesModesAndPagination() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert((0..<12).map {
            item("/one/report-\($0).pdf", root: "/one")
        } + (0..<12).map {
            item("/two/report-\($0).pdf", root: "/two")
        } + [item("/two/invoice.pdf", root: "/two")])

        var cursor: Int64?
        var rootOne: [IndexedItem] = []
        repeat {
            let page = try await store.searchPage(
                SearchQuery("report"),
                rootPath: "/one",
                afterRowID: cursor,
                limit: 5
            )
            rootOne.append(contentsOf: page.items)
            cursor = page.nextRowID
            if !page.hasMore { break }
        } while true

        let safeRegex = try await store.search(
            SearchQuery(#"regex:^report.*\.pdf$"#),
            rootPath: "/two"
        )
        let wildcard = try await store.search(
            SearchQuery(#"\*.pdf"#),
            rootPath: "/one"
        )
        let fallbackRegex = try await store.search(
            SearchQuery(#"regex:^(report|invoice).*\.pdf$"#),
            rootPath: "/two"
        )
        XCTAssertEqual(rootOne.count, 12)
        XCTAssertTrue(rootOne.allSatisfy { $0.rootPath == "/one" })
        XCTAssertEqual(safeRegex.count, 12)
        XCTAssertTrue(safeRegex.allSatisfy { $0.rootPath == "/two" })
        XCTAssertEqual(wildcard.count, 12)
        XCTAssertTrue(wildcard.allSatisfy { $0.rootPath == "/one" })
        XCTAssertEqual(fallbackRegex.count, 13)
        XCTAssertTrue(fallbackRegex.allSatisfy { $0.rootPath == "/two" })
    }

    func testCompoundUserExamplesUseAndGlobAndRegexSemantics() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/docs/基础架构设计.pdf", root: "/docs"),
            item("/docs/新版基础架构.pdf", root: "/docs"),
            item("/docs/基础架构说明.txt", root: "/docs"),
            item("/docs/other.pdf", root: "/docs"),
            item("/基础架构/report.pdf", root: "/docs")
        ])

        let plainAnd = try await store.search(SearchQuery(#"\*.pdf 基础架构"#))
        let connectorAnd = try await store.search(SearchQuery(#"\*.pdf 并且包含 基础架构"#))
        let combinedGlob = try await store.search(SearchQuery(#"基础架构\*.pdf"#))
        let trueRegex = try await store.search(SearchQuery(#"regex:^基础架构.*\.pdf$"#))

        XCTAssertEqual(Set(plainAnd.map(\.path)), Set(connectorAnd.map(\.path)))
        XCTAssertEqual(plainAnd.count, 3)
        XCTAssertEqual(combinedGlob.map(\.name), ["基础架构设计.pdf"])
        XCTAssertEqual(trueRegex.map(\.name), ["基础架构设计.pdf"])
    }

    func testReadOnlyConnectionUsesLowMemoryBudget() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("budget.sqlite3").path
        _ = try SQLiteIndexStore(path: databasePath)
        let reader = try SQLiteIndexStore(path: databasePath, readOnly: true)
        let budget = await reader.connectionBudget()

        XCTAssertTrue(budget.isReadOnly)
        XCTAssertEqual(budget.pageCacheBytes, 8 * 1_024 * 1_024)
        XCTAssertEqual(budget.mmapLimitBytes, 64 * 1_024 * 1_024)
        XCTAssertTrue(budget.pageCacheBytes * 3 <= 24 * 1_024 * 1_024)
    }

    func testRootScopedPageUsesRowIDOrderedIndexWithoutTemporarySort() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("root-page-plan.sqlite3").path
        _ = try SQLiteIndexStore(path: databasePath)

        var raw: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(databasePath, &raw, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        let opened = try XCTUnwrap(raw)
        defer { sqlite3_close(opened) }
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(
            opened,
            "EXPLAIN QUERY PLAN SELECT rowid FROM items WHERE root_path = ? AND rowid > ? ORDER BY rowid LIMIT ?",
            -1,
            &statement,
            nil
        ), SQLITE_OK)
        let planStatement = try XCTUnwrap(statement)
        defer { sqlite3_finalize(planStatement) }
        var plan: [String] = []
        while sqlite3_step(planStatement) == SQLITE_ROW,
              let detail = sqlite3_column_text(planStatement, 3) {
            plan.append(String(cString: detail))
        }
        let details = plan.joined(separator: " ")
        XCTAssertTrue(details.contains("idx_items_root"), "Plan: \(plan)")
        XCTAssertFalse(details.contains("TEMP B-TREE"), "Plan: \(plan)")
    }

    func testInitialReplacementBulkBuildsTrigramIndexOnFinish() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let generation = try await store.beginReplacement(for: "/root")
        let needsPreparationDuringScan = await store.searchIndexNeedsPreparation()
        try await store.upsert(
            [item("/root/bulk-report.txt", root: "/root")],
            scanGeneration: generation
        )

        let finished = try await store.finishReplacement(for: "/root", generation: generation)
        let needsPreparationAfterScan = await store.searchIndexNeedsPreparation()
        let results = try await store.search(SearchQuery("bulk report"))

        XCTAssertTrue(needsPreparationDuringScan)
        XCTAssertTrue(finished)
        XCTAssertFalse(needsPreparationAfterScan)
        XCTAssertEqual(results.map(\.name), ["bulk-report.txt"])
    }

    func testMultipleInitialRootsDeferOneSearchIndexBuildUntilAllFinish() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let first = try await store.beginReplacement(for: "/first")
        try await store.upsert(
            [item("/first/alpha-report.pdf", root: "/first")],
            scanGeneration: first
        )
        let firstFinished = try await store.finishReplacement(
            for: "/first",
            generation: first,
            prepareSearchIndex: false
        )
        let needsAfterFirst = await store.searchIndexNeedsPreparation()
        XCTAssertTrue(firstFinished)
        XCTAssertTrue(needsAfterFirst)

        let second = try await store.beginReplacement(for: "/second")
        try await store.upsert(
            [item("/second/beta-report.pdf", root: "/second")],
            scanGeneration: second
        )
        let secondFinished = try await store.finishReplacement(
            for: "/second",
            generation: second,
            prepareSearchIndex: false
        )
        let needsAfterSecond = await store.searchIndexNeedsPreparation()
        XCTAssertTrue(secondFinished)
        XCTAssertTrue(needsAfterSecond)

        let prepared = try await store.prepareSearchIndex()
        let needsAfterPreparation = await store.searchIndexNeedsPreparation()
        XCTAssertTrue(prepared)
        XCTAssertFalse(needsAfterPreparation)
        let result = try await store.search(SearchQuery("report"))
        XCTAssertEqual(Set(result.map(\.name)), Set(["alpha-report.pdf", "beta-report.pdf"]))
    }

    func testStaleGenerationCannotFinishNewerReplacement() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let first = try await store.beginReplacement(for: "/root")
        let second = try await store.beginReplacement(for: "/root")
        try await store.upsert([item("/root/new.txt", root: "/root")], scanGeneration: second)

        let staleFinished = try await store.finishReplacement(for: "/root", generation: first)
        let needsReplacement = try await store.rootsNeedingReplacement(["/root"])
        let newItem = try await store.item(atPath: "/root/new.txt")
        let currentFinished = try await store.finishReplacement(for: "/root", generation: second)

        XCTAssertFalse(staleFinished)
        XCTAssertEqual(needsReplacement, ["/root"])
        XCTAssertNotNil(newItem)
        XCTAssertTrue(currentFinished)
    }

    func testReadyRootRequiresItsOwnIndexedRootMarker() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let generation = try await store.beginReplacement(for: "/root")
        try await store.upsert(
            [item("/root", root: "/root", isDirectory: true)],
            scanGeneration: generation
        )
        let finished = try await store.finishReplacement(for: "/root", generation: generation)
        let completeNeedsReplacement = try await store.rootsNeedingReplacement(["/root"])
        XCTAssertTrue(finished)
        XCTAssertTrue(completeNeedsReplacement.isEmpty)

        try await store.removePathAndDescendants("/root")
        let emptyNeedsReplacement = try await store.rootsNeedingReplacement(["/root"])
        XCTAssertEqual(emptyNeedsReplacement, ["/root"])

        try await store.upsert([item("/root/incremental.txt", root: "/root")])
        let partialNeedsReplacement = try await store.rootsNeedingReplacement(["/root"])
        XCTAssertEqual(partialNeedsReplacement, ["/root"])
    }

    func testRootMarkerWithoutReadyStateStillNeedsReplacement() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([item("/root", root: "/root", isDirectory: true)])

        let needsReplacement = try await store.rootsNeedingReplacement(["/root"])
        XCTAssertEqual(needsReplacement, ["/root"])
    }

    func testMigratesV1AndBuildsSearchIndexWithoutLosingData() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("v1.sqlite3").path
        try createV1Database(at: databasePath)

        let store = try SQLiteIndexStore(path: databasePath)

        let version = try await store.schemaVersion()
        let count = try await store.count()
        let needsPreparation = await store.searchIndexNeedsPreparation()
        let rootsToScan = try await store.rootsNeedingReplacement(["/legacy"])
        let firstPreparation = try await store.prepareSearchIndex()
        let secondPreparation = try await store.prepareSearchIndex()
        let usesTrigram = await store.usesTrigramIndex(for: SearchQuery("legacy"))
        let migratedResults = try await store.search(SearchQuery("legacy report"))
        XCTAssertEqual(version, 4)
        XCTAssertEqual(count, 1)
        XCTAssertTrue(needsPreparation)
        XCTAssertEqual(rootsToScan, ["/legacy"])
        XCTAssertTrue(firstPreparation)
        XCTAssertFalse(secondPreparation)
        XCTAssertTrue(usesTrigram)
        XCTAssertEqual(migratedResults.map(\.name), ["Legacy Report.txt"])

        let reopened = try SQLiteIndexStore(path: databasePath)
        let reopenedNeedsPreparation = await reopened.searchIndexNeedsPreparation()
        let reopenedResults = try await reopened.search(SearchQuery("report"))
        XCTAssertFalse(reopenedNeedsPreparation)
        XCTAssertEqual(reopenedResults.count, 1)
    }

    func testMigratesV2DetailFullIndexAndPreservesCheckpoint() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("v2.sqlite3").path
        try createV2Database(at: databasePath)

        let store = try SQLiteIndexStore(path: databasePath)
        let version = try await store.schemaVersion()
        let count = try await store.count()
        let checkpoint = try await store.lastProcessedEventID()
        let needsPreparation = await store.searchIndexNeedsPreparation()
        _ = try await store.prepareSearchIndex()
        let result = try await store.search(SearchQuery("version two"))

        XCTAssertEqual(version, 4)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(checkpoint, 4242)
        XCTAssertTrue(needsPreparation)
        XCTAssertEqual(result.map(\.name), ["Version Two.pdf"])
    }

    func testMigratesV3ToV4PreservingReadyFTSAndCheckpoint() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("v3.sqlite3").path
        try createV3Database(at: databasePath)

        let store = try SQLiteIndexStore(path: databasePath)
        let version = try await store.schemaVersion()
        let count = try await store.count()
        let checkpoint = try await store.lastProcessedEventID()
        let needsPreparation = await store.searchIndexNeedsPreparation()
        let result = try await store.search(SearchQuery("version three"))

        XCTAssertEqual(version, 4)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(checkpoint, 4343)
        XCTAssertFalse(needsPreparation)
        XCTAssertEqual(result.map(\.name), ["Version Three.pdf"])
    }

    func testFSEventCheckpointOnlyMovesForwardAndPersists() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("events.sqlite3").path
        let store = try SQLiteIndexStore(path: databasePath)

        try await store.saveProcessedEventID(200)
        try await store.saveProcessedEventID(100)
        let storedID = try await store.lastProcessedEventID()
        XCTAssertEqual(storedID, 200)

        let reopened = try SQLiteIndexStore(path: databasePath)
        let reopenedID = try await reopened.lastProcessedEventID()
        XCTAssertEqual(reopenedID, 200)
    }

    func testPrunesRecordsForRootsNoLongerConfigured() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/root/keep.txt", root: "/root"),
            item("/old/remove.txt", root: "/old")
        ])

        try await store.pruneRoots(keeping: ["/root"])

        let count = try await store.count()
        let removed = try await store.item(atPath: "/old/remove.txt")
        XCTAssertEqual(count, 1)
        XCTAssertNil(removed)
    }

    func testPruningKeepsLegacyChildRootsCoveredByNewParentSelection() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/home/downloads/keep.txt", root: "/home/downloads"),
            item("/other/remove.txt", root: "/other")
        ])

        try await store.pruneRoots(
            keeping: ["/home"],
            preserveCoveredDescendants: true
        )

        let kept = try await store.item(atPath: "/home/downloads/keep.txt")
        let removed = try await store.item(atPath: "/other/remove.txt")
        XCTAssertNotNil(kept)
        XCTAssertNil(removed)

        try await store.pruneRoots(keeping: ["/home"])
        let consolidated = try await store.item(atPath: "/home/downloads/keep.txt")
        XCTAssertNil(consolidated)
    }

    func testPersistentScanQueueResumesAndRejectsStaleGeneration() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let first = try await store.beginReplacement(for: "/root")
        let firstPrepared = try await store.prepareScanQueue(for: "/root", generation: first)
        let rootClaim = try await store.claimNextScanDirectory(for: "/root", generation: first)
        let rootCompleted = try await store.completeScanDirectory(
            for: "/root",
            generation: first,
            directoryPath: "/root",
            childDirectories: ["/root/b", "/root/a"]
        )
        let firstChildClaim = try await store.claimNextScanDirectory(for: "/root", generation: first)
        XCTAssertTrue(firstPrepared)
        XCTAssertEqual(rootClaim, .directory("/root"))
        XCTAssertTrue(rootCompleted)
        XCTAssertEqual(firstChildClaim, .directory("/root/a"))

        // Simulate a terminated worker. Preparing the same generation must
        // put its processing directory back into the pending queue.
        let resumedPrepared = try await store.prepareScanQueue(for: "/root", generation: first)
        let resumedClaim = try await store.claimNextScanDirectory(for: "/root", generation: first)
        XCTAssertTrue(resumedPrepared)
        XCTAssertEqual(resumedClaim, .directory("/root/a"))

        let second = try await store.beginReplacement(for: "/root")
        let staleCompleted = try await store.completeScanDirectory(
            for: "/root",
            generation: first,
            directoryPath: "/root/a",
            childDirectories: ["/root/stale"]
        )
        let secondPrepared = try await store.prepareScanQueue(for: "/root", generation: second)
        let counts = try await store.scanQueueStateCounts(for: "/root", generation: second)
        XCTAssertFalse(staleCompleted)
        XCTAssertTrue(secondPrepared)
        XCTAssertEqual(counts["pending"], 1)
        XCTAssertNil(counts["processing"])

        let secondRootClaim = try await store.claimNextScanDirectory(for: "/root", generation: second)
        let secondRootCompleted = try await store.completeScanDirectory(
            for: "/root",
            generation: second,
            directoryPath: "/root",
            childDirectories: []
        )
        let replacementFinished = try await store.finishReplacement(for: "/root", generation: second)
        let cleanedCounts = try await store.scanQueueStateCounts(for: "/root", generation: second)
        XCTAssertEqual(secondRootClaim, .directory("/root"))
        XCTAssertTrue(secondRootCompleted)
        XCTAssertTrue(replacementFinished)
        XCTAssertTrue(cleanedCounts.isEmpty)
    }

    func testThresholdFTSBuildOccursOnceAndReaderReloadsReadiness() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("threshold.sqlite3").path
        let writer = try SQLiteIndexStore(path: databasePath)
        let reader = try SQLiteIndexStore(path: databasePath, readOnly: true)
        let generation = try await writer.beginReplacement(for: "/root")
        try await reader.reloadSearchIndexState()
        try await writer.upsert([
            item("/root/one-report.pdf", root: "/root"),
            item("/root/two-report.pdf", root: "/root"),
            item("/root/three-report.pdf", root: "/root")
        ], scanGeneration: generation)

        let readerInitiallyNeedsPreparation = await reader.searchIndexNeedsPreparation()
        let firstBuild = try await writer.prepareSearchIndexIfNeeded(minimumItemCount: 3)
        let secondBuild = try await writer.prepareSearchIndexIfNeeded(minimumItemCount: 3)
        let readerBeforeReloadNeedsPreparation = await reader.searchIndexNeedsPreparation()
        XCTAssertTrue(readerInitiallyNeedsPreparation)
        XCTAssertTrue(firstBuild)
        XCTAssertFalse(secondBuild)
        XCTAssertTrue(readerBeforeReloadNeedsPreparation)
        try await writer.upsertReplacementBatch(
            [item("/root/four-late-result.pdf", root: "/root")],
            scanGeneration: generation
        )
        try await reader.reloadSearchIndexState()
        let readerAfterReloadNeedsPreparation = await reader.searchIndexNeedsPreparation()
        let result = try await reader.search(SearchQuery("late result"))
        XCTAssertFalse(readerAfterReloadNeedsPreparation)
        XCTAssertEqual(result.count, 1)
    }

    func testReadOnlySearchConnectionSeesCommittedSnapshotDuringUncommittedWriter() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("wal.sqlite3").path
        let writer = try SQLiteIndexStore(path: databasePath)
        try await writer.upsert([item("/root/committed-report.pdf", root: "/root")])
        let reader = try SQLiteIndexStore(path: databasePath, readOnly: true)

        var raw: OpaquePointer?
        XCTAssertEqual(
            sqlite3_open_v2(databasePath, &raw, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil),
            SQLITE_OK
        )
        let opened = try XCTUnwrap(raw)
        defer { sqlite3_close(opened) }
        let uncommittedSQL = """
        BEGIN IMMEDIATE;
        INSERT INTO items(
            path, root_path, name, parent_path, normalized_name, normalized_path,
            is_directory, size, modified_at, scan_generation
        ) VALUES (
            '/root/uncommitted-report.pdf', '/root', 'uncommitted-report.pdf', '/root',
            'uncommitted-report.pdf', '/root/uncommitted-report.pdf', 0, NULL, NULL, 0
        );
        """
        XCTAssertEqual(sqlite3_exec(opened, uncommittedSQL, nil, nil, nil), SQLITE_OK)

        let committed = try await reader.search(SearchQuery("committed report"))
        let readStart = ContinuousClock.now
        let hidden = try await reader.search(SearchQuery("uncommitted report"))
        let concurrentReadSeconds = seconds(ContinuousClock.now - readStart)
        print(String(format: "NextEveryThing WAL concurrent read: %.3f ms", concurrentReadSeconds * 1_000))
        XCTAssertEqual(committed.map(\.name), ["committed-report.pdf"])
        XCTAssertTrue(hidden.isEmpty)
        XCTAssertEqual(sqlite3_exec(opened, "ROLLBACK", nil, nil, nil), SQLITE_OK)
    }

    func testSubtreeDeleteUsesIndexedRangePlan() async throws {
        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("range.sqlite3").path
        let store = try SQLiteIndexStore(path: databasePath)
        try await store.upsert([
            item("/root/a/file.txt", root: "/root"),
            item("/root/a-child/keep.txt", root: "/root")
        ])

        var raw: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(databasePath, &raw, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        let opened = try XCTUnwrap(raw)
        defer { sqlite3_close(opened) }
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(
            opened,
            "EXPLAIN QUERY PLAN DELETE FROM items WHERE path = ? OR (path >= ? AND path < ?)",
            -1,
            &statement,
            nil
        ), SQLITE_OK)
        let planStatement = try XCTUnwrap(statement)
        defer { sqlite3_finalize(planStatement) }
        var plan: [String] = []
        while sqlite3_step(planStatement) == SQLITE_ROW,
              let detail = sqlite3_column_text(planStatement, 3) {
            plan.append(String(cString: detail))
        }
        XCTAssertFalse(plan.joined(separator: " ").contains("SCAN items"), "Plan: \(plan)")
        let deleteStart = ContinuousClock.now
        try await store.removePathAndDescendants("/root/a")
        let deleteSeconds = seconds(ContinuousClock.now - deleteStart)
        print(String(format: "NextEveryThing indexed range delete: %.3f ms", deleteSeconds * 1_000))
    }

    func testSimpleRegexUsesFTSCandidatesAndFallbackRegexPreservesResults() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        try await store.upsert([
            item("/docs/Report Final.pdf", root: "/docs"),
            item("/docs/report-draft.txt", root: "/docs"),
            item("/docs/invoice.pdf", root: "/docs")
        ])
        let simple = SearchQuery(#"regex:^report.*\.pdf$"#)
        let fallback = SearchQuery(#"regex:^(report|invoice).*\.pdf$"#)

        let simpleUsesFTS = await store.usesTrigramIndex(for: simple)
        let fallbackUsesFTS = await store.usesTrigramIndex(for: fallback)
        let simpleResults = try await store.search(simple)
        let simplePage = try await store.searchPage(simple, limit: 40)
        let fallbackResults = try await store.search(fallback)
        XCTAssertTrue(simpleUsesFTS)
        XCTAssertFalse(fallbackUsesFTS)
        XCTAssertEqual(simpleResults.map(\.name), ["Report Final.pdf"])
        XCTAssertEqual(simplePage.items.map(\.name), ["Report Final.pdf"])
        XCTAssertEqual(
            Set(fallbackResults.map(\.name)),
            Set(["Report Final.pdf", "invoice.pdf"])
        )
    }

    func testOneHundredThousandRowWarmQueryPerformance() async throws {
        let store = try SQLiteIndexStore(path: ":memory:")
        let items = (0..<100_000).map { index in
            let suffix = index == 73_421 ? "needle-report" : "ordinary"
            return item("/benchmark/folder-\(index % 1000)/\(suffix)-\(index).txt", root: "/benchmark")
        }
        let buildStart = ContinuousClock.now
        let generation = try await store.beginReplacement(for: "/benchmark")
        try await store.upsert(items, scanGeneration: generation)
        let finished = try await store.finishReplacement(for: "/benchmark", generation: generation)
        let buildSeconds = seconds(ContinuousClock.now - buildStart)

        _ = try await store.search(SearchQuery("needle report"))
        let start = ContinuousClock.now
        let result = try await store.search(SearchQuery("needle report"))
        let querySeconds = seconds(ContinuousClock.now - start)

        print(String(format: "NextEveryThing 100k index write: %.3f s", buildSeconds))
        print(String(format: "NextEveryThing 100k trigram warm query: %.3f ms", querySeconds * 1_000))
        let usesTrigram = await store.usesTrigramIndex(for: SearchQuery("needle report"))
        XCTAssertTrue(finished)
        XCTAssertTrue(usesTrigram)
        XCTAssertEqual(result.count, 1)
        XCTAssertLessThan(querySeconds, 0.1)

        let broadPageStart = ContinuousClock.now
        let broadPage = try await store.searchPage(SearchQuery("ordinary"), limit: 40)
        let broadPageSeconds = seconds(ContinuousClock.now - broadPageStart)
        let selectivePageStart = ContinuousClock.now
        let selectivePage = try await store.searchPage(SearchQuery("needle report"), limit: 40)
        let selectivePageSeconds = seconds(ContinuousClock.now - selectivePageStart)
        print(String(format: "NextEveryThing 100k broad first page: %.3f ms", broadPageSeconds * 1_000))
        print(String(format: "NextEveryThing 100k selective first page: %.3f ms", selectivePageSeconds * 1_000))
        XCTAssertEqual(broadPage.items.count, 40)
        XCTAssertTrue(broadPage.hasMore)
        XCTAssertEqual(selectivePage.items.count, 1)
        XCTAssertLessThan(broadPageSeconds, 0.1)
        XCTAssertLessThan(selectivePageSeconds, 0.02)

        let cancelledSearch = Task {
            try await store.search(SearchQuery("o"))
        }
        try await Task.sleep(nanoseconds: 1_000_000)
        cancelledSearch.cancel()
        do {
            _ = try await cancelledSearch.value
            XCTFail("Expected the superseded SQLite search to be cancelled")
        } catch is CancellationError {
            // Expected. The next statement verifies that sqlite3_interrupt did not poison the connection.
        }
        let resultAfterCancellation = try await store.search(SearchQuery("needle report"))
        XCTAssertEqual(resultAfterCancellation.count, 1)

        let cancelledPage = Task {
            try await store.searchPage(
                SearchQuery(#"regex:^this-page-pattern-does-not-exist-[0-9]+$"#),
                limit: 40
            )
        }
        try await Task.sleep(nanoseconds: 1_000_000)
        cancelledPage.cancel()
        do {
            _ = try await cancelledPage.value
            XCTFail("Expected the superseded SQLite page to be cancelled")
        } catch is CancellationError {
            // Expected.
        }
        let pageAfterCancellation = try await store.searchPage(SearchQuery("needle report"), limit: 40)
        XCTAssertEqual(pageAfterCancellation.items.count, 1)

        let cancelledRegex = Task {
            try await store.search(SearchQuery(#"regex:^this-pattern-does-not-exist-[0-9]+$"#))
        }
        try await Task.sleep(nanoseconds: 1_000_000)
        cancelledRegex.cancel()
        do {
            _ = try await cancelledRegex.value
            XCTFail("Expected regex scan to be cancelled")
        } catch is CancellationError {
            // Expected.
        }
        let literalAfterRegexCancellation = try await store.search(SearchQuery("needle report"))
        XCTAssertEqual(literalAfterRegexCancellation.count, 1)
    }

    func testOptionalMillionRowTrigramBenchmark() async throws {
        guard ProcessInfo.processInfo.environment["NEXTEVERYTHING_RUN_MILLION_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NEXTEVERYTHING_RUN_MILLION_BENCHMARK=1 to run the one-million-row benchmark")
        }

        let store = try SQLiteIndexStore(path: ":memory:")
        let buildStart = ContinuousClock.now
        let generation = try await store.beginReplacement(for: "/million")
        var thresholdBuilds = 0
        for batchStart in stride(from: 0, to: 1_000_000, by: 10_000) {
            let batch = (batchStart..<(batchStart + 10_000)).map { index in
                let suffix = index == 734_210 ? "million-needle-report" : "ordinary"
                return item(
                    "/million/folder-\(index % 10_000)/\(suffix)-\(index).txt",
                    root: "/million"
                )
            }
            try await store.upsertReplacementBatch(batch, scanGeneration: generation)
            if try await store.prepareSearchIndexIfNeeded() {
                thresholdBuilds += 1
            }
        }
        let writeSeconds = seconds(ContinuousClock.now - buildStart)
        let finished = try await store.finishReplacement(for: "/million", generation: generation)
        XCTAssertTrue(finished)
        let buildSeconds = seconds(ContinuousClock.now - buildStart)

        _ = try await store.search(SearchQuery("million needle report"))
        let queryStart = ContinuousClock.now
        let result = try await store.search(SearchQuery("million needle report"))
        let querySeconds = seconds(ContinuousClock.now - queryStart)

        print(String(format: "NextEveryThing 1M index write: %.3f s", buildSeconds))
        print(String(format: "NextEveryThing 1M rows + threshold FTS: %.3f s", writeSeconds))
        print(String(format: "NextEveryThing 1M trigram warm query: %.3f ms", querySeconds * 1_000))
        XCTAssertEqual(thresholdBuilds, 1)
        XCTAssertEqual(result.count, 1)
        XCTAssertLessThan(querySeconds, 0.1)
    }

    func testOptionalCurrentMacColdIndexBenchmark() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["NEXTEVERYTHING_RUN_CURRENT_MAC_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NEXTEVERYTHING_RUN_CURRENT_MAC_BENCHMARK=1 and NEXTEVERYTHING_BENCHMARK_ROOTS to run")
        }
        let roots = RootSet.minimal(
            (environment["NEXTEVERYTHING_BENCHMARK_ROOTS"] ?? "")
                .split(separator: ":")
                .map(String.init)
        )
        guard !roots.isEmpty else {
            XCTFail("NEXTEVERYTHING_BENCHMARK_ROOTS is empty")
            return
        }

        let directory = try temporaryDirectory()
        let databasePath = directory.appendingPathComponent("current-mac.sqlite3").path
        let store = try SQLiteIndexStore(path: databasePath)
        let scanner = FileScanner()
        let buildsSearchIndexIncrementally = environment["NEXTEVERYTHING_INCREMENTAL_FTS"] == "1"
        var indexed = 0
        var skipped = 0
        let start = ContinuousClock.now

        for root in roots {
            let generation = try await store.beginReplacement(
                for: root,
                deferSearchIndexBuild: !buildsSearchIndexIncrementally
            )
            _ = try await store.prepareScanQueue(for: root, generation: generation)
            let report = try await scanner.scanQueued(
                rootPath: root,
                workerCount: 4,
                claimDirectory: {
                    try await store.claimNextScanDirectory(for: root, generation: generation)
                },
                onBatch: { batch in
                    try await store.upsertReplacementBatch(batch, scanGeneration: generation)
                    if buildsSearchIndexIncrementally {
                        _ = try await store.prepareSearchIndexIfNeeded()
                    }
                },
                completeDirectories: { completions in
                    try await store.completeScanDirectories(
                        for: root,
                        generation: generation,
                        directories: completions
                    )
                },
                onMissingDirectory: { directory in
                    try await store.removePathAndDescendants(directory)
                }
            )
            let finished = try await store.finishReplacement(
                for: root,
                generation: generation,
                prepareSearchIndex: false
            )
            XCTAssertTrue(finished)
            indexed += report.indexedCount
            skipped += report.skippedCount
        }
        let scanWriteSeconds = seconds(ContinuousClock.now - start)
        let searchIndexStart = ContinuousClock.now
        if await store.searchIndexNeedsPreparation() {
            _ = try await store.prepareSearchIndex()
        }
        let searchIndexSeconds = seconds(ContinuousClock.now - searchIndexStart)
        let totalSeconds = seconds(ContinuousClock.now - start)
        let storedCount = try await store.count()
        let databaseBytes = databaseFileBytes(at: databasePath)

        print("NextEveryThing current Mac roots: \(roots.joined(separator: ", "))")
        print("NextEveryThing current Mac incremental FTS: \(buildsSearchIndexIncrementally)")
        print("NextEveryThing current Mac indexed: \(indexed), stored: \(storedCount), skipped: \(skipped)")
        print(String(format: "NextEveryThing current Mac scan+write: %.3f s", scanWriteSeconds))
        print(String(format: "NextEveryThing current Mac FTS build: %.3f s", searchIndexSeconds))
        print(String(format: "NextEveryThing current Mac cold index total: %.3f s", totalSeconds))
        print("NextEveryThing current Mac database bytes: \(databaseBytes)")

        XCTAssertEqual(storedCount, indexed)
        XCTAssertLessThanOrEqual(totalSeconds, 60)
    }

    private func item(
        _ path: String,
        root: String,
        isDirectory: Bool = false,
        size: Int64? = nil
    ) -> IndexedItem {
        IndexedItem(
            path: path,
            rootPath: root,
            isDirectory: isDirectory,
            size: size,
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NextEveryThingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000_000
    }

    private func databaseFileBytes(at path: String) -> Int64 {
        [path, path + "-wal", path + "-shm"].reduce(0) { total, candidate in
            let attributes = try? FileManager.default.attributesOfItem(atPath: candidate)
            return total + ((attributes?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    private func createV1Database(at path: String) throws {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &database), SQLITE_OK)
        let opened = try XCTUnwrap(database)
        defer { sqlite3_close(opened) }

        let sql = """
        CREATE TABLE metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        INSERT INTO metadata(key, value) VALUES ('schema_version', '1');
        CREATE TABLE items(
            path TEXT PRIMARY KEY,
            root_path TEXT NOT NULL,
            name TEXT NOT NULL,
            parent_path TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            normalized_path TEXT NOT NULL,
            is_directory INTEGER NOT NULL,
            size INTEGER,
            modified_at REAL
        );
        CREATE TABLE root_state(
            root_path TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        INSERT INTO root_state VALUES ('/legacy', 'ready', 1700000000);
        INSERT INTO items VALUES (
            '/legacy/Legacy Report.txt', '/legacy', 'Legacy Report.txt', '/legacy',
            'legacy report.txt', '/legacy/legacy report.txt', 0, 123, 1700000000
        );
        """
        var error: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(opened, sql, nil, nil, &error)
        let message = error.map { String(cString: $0) }
        sqlite3_free(error)
        XCTAssertEqual(result, SQLITE_OK, message ?? "v1 fixture creation failed")
    }

    private func createV2Database(at path: String) throws {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &database), SQLITE_OK)
        let opened = try XCTUnwrap(database)
        defer { sqlite3_close(opened) }

        let sql = """
        CREATE TABLE metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        INSERT INTO metadata VALUES ('schema_version', '2');
        INSERT INTO metadata VALUES ('search_index_version', '1');
        INSERT INTO metadata VALUES ('fts_updates_enabled', '1');
        INSERT INTO metadata VALUES ('last_fsevent_id', '4242');
        CREATE TABLE items(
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
        );
        CREATE TABLE root_state(
            root_path TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            updated_at REAL NOT NULL,
            scan_generation INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO root_state VALUES ('/legacy', 'ready', 1700000000, 1);
        INSERT INTO items VALUES (
            '/legacy/Version Two.pdf', '/legacy', 'Version Two.pdf', '/legacy',
            'version two.pdf', '/legacy/version two.pdf', 0, 123, 1700000000, 1
        );
        CREATE VIRTUAL TABLE items_fts USING fts5(
            normalized_path,
            content = 'items',
            content_rowid = 'rowid',
            tokenize = 'trigram'
        );
        INSERT INTO items_fts(items_fts) VALUES ('rebuild');
        """
        var error: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(opened, sql, nil, nil, &error)
        let message = error.map { String(cString: $0) }
        sqlite3_free(error)
        XCTAssertEqual(result, SQLITE_OK, message ?? "v2 fixture creation failed")
    }

    private func createV3Database(at path: String) throws {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &database), SQLITE_OK)
        let opened = try XCTUnwrap(database)
        defer { sqlite3_close(opened) }

        let sql = """
        CREATE TABLE metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        INSERT INTO metadata VALUES ('schema_version', '3');
        INSERT INTO metadata VALUES ('search_index_version', '2');
        INSERT INTO metadata VALUES ('fts_updates_enabled', '1');
        INSERT INTO metadata VALUES ('last_fsevent_id', '4343');
        CREATE TABLE items(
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
        );
        CREATE TABLE root_state(
            root_path TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            updated_at REAL NOT NULL,
            scan_generation INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO root_state VALUES ('/legacy', 'ready', 1700000000, 1);
        INSERT INTO items VALUES (
            '/legacy/Version Three.pdf', '/legacy', 'Version Three.pdf', '/legacy',
            'version three.pdf', '/legacy/version three.pdf', 0, 123, 1700000000, 1
        );
        CREATE VIRTUAL TABLE items_fts USING fts5(
            normalized_path,
            content = 'items',
            content_rowid = 'rowid',
            tokenize = 'trigram',
            detail = none,
            columnsize = 0
        );
        INSERT INTO items_fts(items_fts) VALUES ('rebuild');
        """
        var error: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(opened, sql, nil, nil, &error)
        let message = error.map { String(cString: $0) }
        sqlite3_free(error)
        XCTAssertEqual(result, SQLITE_OK, message ?? "v3 fixture creation failed")
    }
}

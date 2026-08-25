import Foundation
import XCTest
@testable import SwiftFindCore

final class PartitionSearchEngineTests: XCTestCase {
    func testBoundsConcurrencyAndPublishesFastPartitionFirst() async throws {
        let probe = PartitionProbe()
        let roots = ["/a", "/b", "/c", "/d", "/e"]

        let outcome = try await PartitionSearchEngine.search(
            roots: roots,
            maximumConcurrency: 3,
            fetchPage: { _, root, _, limit in
                await probe.begin(root: root, limit: limit)
                do {
                    let delay: UInt64 = root == "/a" ? 10_000_000 : 60_000_000
                    try await Task.sleep(nanoseconds: delay)
                    await probe.end()
                } catch {
                    await probe.end()
                    throw error
                }
                return SearchPage(
                    items: [self.item("\(root)/result.txt", root: root)],
                    nextRowID: 1,
                    hasMore: false
                )
            },
            onUpdate: { update in await probe.record(update) }
        )

        let maximumActive = await probe.maximumActive
        let firstResult = await probe.firstPublishedPath
        let limits = await probe.requestedLimits
        let progressStayedBounded = await probe.progressStayedBounded
        XCTAssertEqual(outcome.results.count, 5)
        XCTAssertTrue(maximumActive >= 2)
        XCTAssertTrue(maximumActive <= 3)
        XCTAssertEqual(firstResult, "/a/result.txt")
        XCTAssertTrue(limits.allSatisfy { $0 == 40 })
        XCTAssertTrue(progressStayedBounded)
        XCTAssertEqual(outcome.progress.completedPartitions, 5)
        XCTAssertTrue(outcome.progress.isFinished)
        XCTAssertNil(outcome.progress.estimatedRemainingSeconds)
    }

    func testUsesBoundedContinuationPagesDeduplicatesAndCapsResults() async throws {
        let probe = PartitionProbe()
        let duplicate = item("/shared/duplicate.txt", root: "/one")
        let outcome = try await PartitionSearchEngine.search(
            roots: ["/one", "/two", "/three"],
            maximumConcurrency: 2,
            resultLimit: 500,
            fetchPage: { _, root, cursor, limit in
                await probe.begin(root: root, limit: limit)
                await probe.end()
                let start = Int(cursor ?? 0)
                var items = (start..<(start + limit)).map {
                    self.item("\(root)/item-\($0).txt", root: root)
                }
                if start == 0 { items.insert(duplicate, at: 0) }
                return SearchPage(
                    items: Array(items.prefix(limit)),
                    nextRowID: Int64(start + limit),
                    hasMore: start + limit < 400
                )
            },
            onUpdate: { update in await probe.record(update) }
        )

        let limits = await probe.requestedLimits
        let sawETA = await probe.sawEstimatedRemainingTime
        XCTAssertEqual(outcome.results.count, 500)
        XCTAssertEqual(Set(outcome.results.map(\.path)).count, 500)
        XCTAssertTrue(limits.prefix(3).allSatisfy { $0 == 40 })
        XCTAssertTrue(limits.dropFirst(3).allSatisfy { $0 <= 100 })
        XCTAssertTrue(sawETA)
        XCTAssertEqual(outcome.progress.fractionCompleted, 1)
    }

    func testCancellationStopsOutstandingFetches() async throws {
        let probe = PartitionProbe()
        let task = Task {
            try await PartitionSearchEngine.search(
                roots: ["/a", "/b", "/c"],
                maximumConcurrency: 3,
                fetchPage: { _, root, _, _ in
                    await probe.begin(root: root, limit: 40)
                    do {
                        try await Task.sleep(nanoseconds: 2_000_000_000)
                        await probe.end()
                    } catch {
                        await probe.end()
                        throw error
                    }
                    return SearchPage(items: [], nextRowID: nil, hasMore: false)
                }
            )
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected partition search cancellation")
        } catch is CancellationError {
            // Expected.
        }
        let active = await probe.active
        XCTAssertEqual(active, 0)

        let next = try await PartitionSearchEngine.search(
            roots: ["/next"],
            maximumConcurrency: 3,
            fetchPage: { _, root, _, _ in
                SearchPage(
                    items: [self.item("\(root)/usable.txt", root: root)],
                    nextRowID: nil,
                    hasMore: false
                )
            }
        )
        XCTAssertEqual(next.results.map(\.path), ["/next/usable.txt"])
    }

    private func item(_ path: String, root: String) -> IndexedItem {
        IndexedItem(path: path, rootPath: root, isDirectory: false)
    }
}

private actor PartitionProbe {
    private(set) var active = 0
    private(set) var maximumActive = 0
    private(set) var requestedLimits: [Int] = []
    private(set) var firstPublishedPath: String?
    private(set) var sawEstimatedRemainingTime = false
    private(set) var progressStayedBounded = true

    func begin(root: String, limit: Int) {
        active += 1
        maximumActive = max(maximumActive, active)
        requestedLimits.append(limit)
    }

    func end() {
        active -= 1
    }

    func record(_ update: PartitionSearchUpdate) {
        progressStayedBounded = progressStayedBounded
            && update.progress.fractionCompleted >= 0
            && update.progress.fractionCompleted <= 1
            && update.progress.searchedPartitions <= update.progress.totalPartitions
            && update.progress.completedPartitions <= update.progress.totalPartitions
        if firstPublishedPath == nil { firstPublishedPath = update.results.first?.path }
        if update.progress.estimatedRemainingSeconds != nil {
            sawEstimatedRemainingTime = true
        }
    }
}

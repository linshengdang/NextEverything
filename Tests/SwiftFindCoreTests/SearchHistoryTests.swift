import Foundation
import XCTest
@testable import SwiftFindCore

final class SearchHistoryTests: XCTestCase {
    func testRecordsStatesCapsSnapshotsAndEvictsOldest() {
        var history = SearchHistoryBuffer(maximumEntries: 8, maximumResultsPerEntry: 500)
        let oversized = (0..<600).map { item("/root/item-\($0).txt") }

        for index in 0..<9 {
            _ = history.record(
                queryText: "query-\(index)",
                results: index == 8 ? oversized : [],
                durationSeconds: Double(index),
                state: index == 7 ? .failed : .completed,
                createdAt: Date(timeIntervalSince1970: Double(index))
            )
        }

        XCTAssertEqual(history.entries.count, 8)
        XCTAssertEqual(history.entries.first?.queryText, "query-8")
        XCTAssertEqual(history.entries.first?.results.count, 500)
        XCTAssertFalse(history.entries.contains { $0.queryText == "query-0" })
        XCTAssertTrue(history.entries.contains { $0.state == .failed })
        XCTAssertTrue(history.totalStoredResultCount <= 4_000)
    }

    func testNormalizedDuplicateMovesToFrontAndPreservesIdentity() throws {
        var history = SearchHistoryBuffer()
        let first = try XCTUnwrap(history.record(
            queryText: "Report PDF",
            results: [item("/one.pdf")],
            durationSeconds: 1,
            state: .cancelled
        ))
        _ = history.record(
            queryText: "report pdf",
            results: [item("/two.pdf")],
            durationSeconds: 2,
            state: .completed
        )

        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries.first?.id, first.id)
        XCTAssertEqual(history.entries.first?.results.map(\.path), ["/two.pdf"])
        XCTAssertEqual(history.entries.first?.state, .completed)
    }

    func testRemoveClearAndZeroResultEntry() throws {
        var history = SearchHistoryBuffer()
        let zero = try XCTUnwrap(history.record(
            queryText: "nothing",
            results: [],
            durationSeconds: 0.2,
            state: .completed
        ))
        XCTAssertTrue(zero.results.isEmpty)
        XCTAssertEqual(history.entry(id: zero.id), zero)

        history.remove(id: zero.id)
        XCTAssertTrue(history.entries.isEmpty)
        _ = history.record(
            queryText: "failed",
            results: [item("/partial.txt")],
            durationSeconds: -1,
            state: .failed
        )
        XCTAssertEqual(history.entries.first?.durationSeconds, 0)
        history.removeAll()
        XCTAssertTrue(history.entries.isEmpty)
    }

    private func item(_ path: String) -> IndexedItem {
        IndexedItem(path: path, rootPath: "/", isDirectory: false)
    }
}

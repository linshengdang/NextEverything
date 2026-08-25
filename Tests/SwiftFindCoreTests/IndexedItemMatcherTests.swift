import Foundation
import XCTest
@testable import SwiftFindCore

final class IndexedItemMatcherTests: XCTestCase {
    func testCompoundAndGlobMatchNameOrPath() {
        let matcher = IndexedItemMatcher(SearchQuery(#"\*.pdf 基础架构"#))

        XCTAssertTrue(matcher.matches(item("/docs/基础架构设计.pdf")))
        XCTAssertTrue(matcher.matches(item("/基础架构/report.pdf")))
        XCTAssertFalse(matcher.matches(item("/docs/基础架构设计.txt")))
        XCTAssertFalse(matcher.matches(item("/docs/other.pdf")))
    }

    func testCombinedGlobAndTrueRegexRemainDistinct() {
        let glob = IndexedItemMatcher(SearchQuery(#"基础架构\*.pdf"#))
        let regex = IndexedItemMatcher(SearchQuery(#"regex:^基础架构.*\.pdf$"#))
        let expected = item("/docs/基础架构设计.PDF")

        XCTAssertTrue(glob.matches(expected))
        XCTAssertTrue(regex.matches(expected))
        XCTAssertFalse(glob.matches(item("/docs/新版基础架构设计.pdf")))
        XCTAssertFalse(regex.matches(item("/docs/基础架构设计.txt")))
    }

    func testNormalizationQuestionWildcardAndLikeCharacters() {
        XCTAssertTrue(IndexedItemMatcher(SearchQuery("resume")).matches(item("/docs/RÉSUMÉ.txt")))
        XCTAssertTrue(IndexedItemMatcher(SearchQuery("file?.txt")).matches(item("/docs/Ｆｉｌｅ1.txt")))
        XCTAssertTrue(IndexedItemMatcher(SearchQuery("100%_done")).matches(item("/docs/100%_done.txt")))
        XCTAssertFalse(IndexedItemMatcher(SearchQuery("file?.txt")).matches(item("/docs/file12.txt")))
    }

    func testInvalidAndEmptyMatchersReturnNoValues() {
        let values = [item("/docs/report.pdf")]

        XCTAssertFalse(IndexedItemMatcher(SearchQuery("regex:[")).isValid)
        XCTAssertTrue(IndexedItemMatcher(SearchQuery("regex:[")).filter(values).isEmpty)
        XCTAssertTrue(IndexedItemMatcher(SearchQuery("regex:")).filter(values).isEmpty)
        XCTAssertTrue(IndexedItemMatcher(SearchQuery("AND &&")).filter(values).isEmpty)
    }

    func testFilteringIsCappedAtFiveHundredValues() {
        let values = (0..<600).map { item("/docs/report-\($0).pdf") }
        let matcher = IndexedItemMatcher(SearchQuery(#"\*.pdf"#))
        let start = ContinuousClock.now
        let filtered = matcher.filter(values)
        let elapsed = seconds(ContinuousClock.now - start)

        print(String(format: "NextEveryThing 500-value local refinement: %.3f ms", elapsed * 1_000))
        XCTAssertEqual(filtered.count, 500)
        XCTAssertLessThan(elapsed, 0.016)
    }

    private func item(_ path: String) -> IndexedItem {
        IndexedItem(path: path, rootPath: "/", isDirectory: false)
    }

    private func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000_000
    }
}

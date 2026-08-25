import XCTest
@testable import SwiftFindCore

final class SearchQueryTests: XCTestCase {
    func testParsesWhitespaceSeparatedTerms() {
        let query = SearchQuery("  Annual\tReport   2026  ")

        XCTAssertEqual(query.terms, ["annual", "report", "2026"])
        XCTAssertEqual(query.normalizedText, "annual report 2026")
        XCTAssertFalse(query.isEmpty)
        XCTAssertTrue(SearchQuery(" \n\t ").isEmpty)
    }

    func testNormalizationIsCaseDiacriticAndWidthInsensitive() {
        XCTAssertEqual(SearchQuery.normalize("RÉSUMÉ"), "resume")
        XCTAssertEqual(SearchQuery.normalize("Ｆｉｌｅ"), "file")
    }

    func testEscapesSQLiteLikeCharactersAsLiterals() {
        XCTAssertEqual(SearchQuery.escapeLikeLiteral(#"100%_done\draft"#), #"100\%\_done\\draft"#)
        XCTAssertEqual(SearchQuery(#"%_\"#).likePatterns, [#"%\%\_\\%"#])
    }

    func testBuildsExactTrigramsForCandidateFiltering() {
        let query = SearchQuery("abcd *xyz* ab")

        XCTAssertEqual(query.requiredTrigrams, ["abc", "bcd", "xyz"])
        XCTAssertEqual(query.fts5Expression, #""abc" AND "bcd" AND "xyz""#)
        XCTAssertNil(SearchQuery("a bc").fts5Expression)
    }

    func testParsesWildcardAndBackslashWildcardExamples() {
        XCTAssertEqual(SearchQuery("*.pdf").likePatterns, ["%.pdf"])
        XCTAssertEqual(SearchQuery(#"\*.pdf"#).likePatterns, ["%.pdf"])
        XCTAssertEqual(SearchQuery(#"\*xxx\*"#).likePatterns, ["%xxx%"])
        XCTAssertEqual(SearchQuery("file?.txt").likePatterns, ["file_.txt"])
        XCTAssertEqual(SearchQuery(#"基础架构\*.pdf"#).likePatterns, ["基础架构%.pdf"])
    }

    func testParsesCompoundAndConnectorExamples() {
        let expected = SearchQuery(#"\*.pdf 基础架构"#)
        let examples = [
            #"\*.pdf 并且包含 基础架构"#,
            #"\*.pdf AND 基础架构"#,
            #"\*.pdf and 基础架构"#,
            #"\*.pdf && 基础架构"#,
            #"\*.pdf 并且 基础架构"#
        ]

        XCTAssertEqual(expected.terms, ["*.pdf", "基础架构"])
        XCTAssertEqual(expected.likePatterns, ["%.pdf", "%基础架构%"])
        for example in examples {
            XCTAssertEqual(SearchQuery(example).terms, expected.terms)
            XCTAssertEqual(SearchQuery(example).fts5Expression, expected.fts5Expression)
        }
    }

    func testConnectorOnlyIsEmptyAndEdgeOrEmbeddedConnectorRemainsLiteral() {
        XCTAssertTrue(SearchQuery("AND && 并且 并且包含").isEmpty)
        XCTAssertEqual(SearchQuery("AND report").terms, ["and", "report"])
        XCTAssertEqual(SearchQuery("report AND").terms, ["report", "and"])
        XCTAssertEqual(SearchQuery("research-and-design.pdf").terms, ["research-and-design.pdf"])
    }

    func testParsesAndValidatesRegularExpressionMode() {
        let valid = SearchQuery(#"regex:^report.*\.pdf$"#)
        let invalid = SearchQuery("regex:[")

        XCTAssertEqual(valid.mode, .regularExpression)
        XCTAssertEqual(valid.regularExpression, #"^report.*\.pdf$"#)
        XCTAssertNil(valid.validationError)
        XCTAssertNotNil(invalid.validationError)
    }

    func testExtractsOnlySafeMandatoryRegexLiterals() {
        let simple = SearchQuery(#"regex:^report.*\.pdf$"#)
        let branch = SearchQuery(#"regex:^(report|invoice).*\.pdf$"#)
        let characterClass = SearchQuery(#"regex:^report-[0-9]+\.pdf$"#)

        XCTAssertEqual(simple.regularExpressionRequiredLiterals, ["report", ".pdf"])
        XCTAssertEqual(
            simple.regularExpressionFTS5Expression,
            #""rep" AND "epo" AND "por" AND "ort" AND ".pd" AND "pdf""#
        )
        XCTAssertTrue(branch.regularExpressionRequiredLiterals.isEmpty)
        XCTAssertNil(branch.regularExpressionFTS5Expression)
        XCTAssertTrue(characterClass.regularExpressionRequiredLiterals.isEmpty)
        XCTAssertNil(characterClass.regularExpressionFTS5Expression)
    }
}

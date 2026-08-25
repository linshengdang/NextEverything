import Foundation

public struct IndexedItemMatcher {
    public let query: SearchQuery

    private let ordinaryExpressions: [NSRegularExpression]
    private let regularExpression: NSRegularExpression?

    public init(_ query: SearchQuery) {
        self.query = query
        switch query.mode {
        case .wildcard:
            ordinaryExpressions = query.terms.compactMap(Self.expression(forOrdinaryTerm:))
            regularExpression = nil
        case .regularExpression:
            ordinaryExpressions = []
            if let pattern = query.regularExpression, query.validationError == nil {
                regularExpression = try? NSRegularExpression(
                    pattern: pattern,
                    options: [.caseInsensitive, .dotMatchesLineSeparators]
                )
            } else {
                regularExpression = nil
            }
        }
    }

    public var isValid: Bool {
        query.validationError == nil
    }

    public func matches(_ item: IndexedItem) -> Bool {
        guard !query.isEmpty, isValid else { return false }
        switch query.mode {
        case .wildcard:
            guard ordinaryExpressions.count == query.terms.count else { return false }
            return ordinaryExpressions.allSatisfy { expression in
                Self.matches(expression, in: item.normalizedName)
                    || Self.matches(expression, in: item.normalizedPath)
            }
        case .regularExpression:
            guard let regularExpression else { return false }
            return Self.matches(regularExpression, in: item.name)
                || Self.matches(regularExpression, in: item.path)
        }
    }

    public func filter(_ items: [IndexedItem], limit: Int = 500) -> [IndexedItem] {
        let safeLimit = max(0, min(limit, 500))
        guard safeLimit > 0 else { return [] }
        return items.prefix(safeLimit).filter(matches)
    }

    private static func expression(forOrdinaryTerm term: String) -> NSRegularExpression? {
        let containsWildcard = term.contains("*") || term.contains("?")
        var pattern = containsWildcard ? "^" : ""
        for character in term {
            switch character {
            case "*": pattern += ".*"
            case "?": pattern += "."
            default:
                pattern += NSRegularExpression.escapedPattern(for: String(character))
            }
        }
        if containsWildcard { pattern += "$" }
        return try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }

    private static func matches(_ expression: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.firstMatch(in: text, range: range) != nil
    }
}

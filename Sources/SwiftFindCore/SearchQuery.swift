import Foundation

public enum SearchQueryMode: Equatable, Sendable {
    case wildcard
    case regularExpression
}

public enum SearchQueryError: LocalizedError, Equatable {
    case invalidRegularExpression(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRegularExpression(let message):
            return "正则表达式无效：\(message)"
        }
    }
}

public struct SearchQuery: Equatable, Sendable {
    public let originalText: String
    public let mode: SearchQueryMode
    public let terms: [String]
    public let normalizedText: String
    public let regularExpression: String?
    public let validationError: String?

    public init(_ text: String) {
        originalText = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.lowercased().hasPrefix("regex:") {
            mode = .regularExpression
            let pattern = String(trimmed.dropFirst("regex:".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            regularExpression = pattern
            terms = []
            normalizedText = pattern
            if pattern.isEmpty {
                validationError = "regex: 后需要输入表达式"
            } else {
                do {
                    _ = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
                    validationError = nil
                } catch {
                    validationError = error.localizedDescription
                }
            }
        } else {
            mode = .wildcard
            regularExpression = nil
            validationError = nil
            terms = Self.meaningfulOrdinaryTokens(in: text)
                .map(Self.canonicalizeWildcards)
                .map(Self.normalize)
                .filter { !$0.isEmpty }
            normalizedText = terms.joined(separator: " ")
        }
    }

    public var isEmpty: Bool {
        switch mode {
        case .wildcard:
            return terms.isEmpty
        case .regularExpression:
            return regularExpression?.isEmpty != false
        }
    }

    public static func normalize(_ text: String) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        return text
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: locale
            )
            .lowercased(with: locale)
    }

    public static func escapeLikeLiteral(_ text: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(text.count)
        for character in text {
            if character == "\\" || character == "%" || character == "_" {
                escaped.append("\\")
            }
            escaped.append(character)
        }
        return escaped
    }

    public var likePatterns: [String] {
        terms.map(Self.likePattern)
    }

    /// Exact three-scalar tokens required by the query. Short fragments are
    /// still verified by LIKE; any available trigrams narrow the candidate set.
    public var requiredTrigrams: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for term in terms {
            for fragment in Self.fixedFragments(in: term) {
                let scalars = Array(fragment.unicodeScalars)
                guard scalars.count >= 3 else { continue }
                for offset in 0...(scalars.count - 3) {
                    let trigram = String(String.UnicodeScalarView(scalars[offset..<(offset + 3)]))
                    if seen.insert(trigram).inserted {
                        result.append(trigram)
                    }
                }
            }
        }
        return result
    }

    public var fts5Expression: String? {
        Self.fts5Expression(for: requiredTrigrams)
    }

    /// A deliberately conservative set of literals that every match of a
    /// simple regular expression must contain. Returning no literals merely
    /// disables the optimization; SQLite still evaluates the complete regex.
    public var regularExpressionRequiredLiterals: [String] {
        guard let regularExpression else { return [] }
        return Self.mandatoryRegexLiterals(in: regularExpression) ?? []
    }

    public var regularExpressionFTS5Expression: String? {
        var seen = Set<String>()
        var trigrams: [String] = []
        for literal in regularExpressionRequiredLiterals {
            let scalars = Array(literal.unicodeScalars)
            guard scalars.count >= 3 else { continue }
            for offset in 0...(scalars.count - 3) {
                let trigram = String(String.UnicodeScalarView(scalars[offset..<(offset + 3)]))
                if seen.insert(trigram).inserted { trigrams.append(trigram) }
            }
        }
        return Self.fts5Expression(for: trigrams)
    }

    private static func fts5Expression(for trigrams: [String]) -> String? {
        let phrases = trigrams.map { token in
            let quoted = token.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(quoted)\""
        }
        return phrases.isEmpty ? nil : phrases.joined(separator: " AND ")
    }

    private static func canonicalizeWildcards(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"\*"#, with: "*")
            .replacingOccurrences(of: #"\?"#, with: "?")
    }

    private static func meaningfulOrdinaryTokens(in text: String) -> [String] {
        let tokens = text
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard tokens.contains(where: { !isConnector($0) }) else { return [] }

        return tokens.enumerated().compactMap { offset, token in
            guard isConnector(token) else { return token }
            let hasConditionBefore = tokens[..<offset].contains { !isConnector($0) }
            let hasConditionAfter = tokens[(offset + 1)...].contains { !isConnector($0) }
            return hasConditionBefore && hasConditionAfter ? nil : token
        }
    }

    private static func isConnector(_ token: String) -> Bool {
        switch token.lowercased(with: Locale(identifier: "en_US_POSIX")) {
        case "and", "&&", "并且", "并且包含": return true
        default: return false
        }
    }

    private static func likePattern(_ term: String) -> String {
        let containsWildcard = term.contains("*") || term.contains("?")
        var pattern = ""
        pattern.reserveCapacity(term.count + 2)
        for character in term {
            switch character {
            case "*": pattern.append("%")
            case "?": pattern.append("_")
            default:
                if character == "\\" || character == "%" || character == "_" {
                    pattern.append("\\")
                }
                pattern.append(character)
            }
        }
        return containsWildcard ? pattern : "%" + pattern + "%"
    }

    private static func fixedFragments(in term: String) -> [String] {
        term.split(whereSeparator: { $0 == "*" || $0 == "?" }).map(String.init)
    }

    private static func mandatoryRegexLiterals(in pattern: String) -> [String]? {
        let characters = Array(pattern)
        var fragments: [String] = []
        var literal = ""
        var index = 0
        var previousWasWildcard = false

        func flush() {
            let normalized = normalize(literal)
            if !normalized.isEmpty { fragments.append(normalized) }
            literal.removeAll(keepingCapacity: true)
        }

        while index < characters.count {
            let character = characters[index]
            switch character {
            case "\\":
                guard index + 1 < characters.count else { return nil }
                let escaped = characters[index + 1]
                // Escaped regex punctuation is a literal. Character classes,
                // boundaries and back references are intentionally unsupported.
                guard #".^$*+?()[]{}|\"#.contains(escaped) else { return nil }
                literal.append(escaped)
                previousWasWildcard = false
                index += 2
                continue
            case ".":
                flush()
                previousWasWildcard = true
            case "*":
                guard previousWasWildcard else { return nil }
                previousWasWildcard = false
            case "^":
                guard index == 0 else { return nil }
                previousWasWildcard = false
            case "$":
                guard index == characters.count - 1 else { return nil }
                flush()
                previousWasWildcard = false
            case "[", "]", "(", ")", "|", "?", "+", "{", "}":
                return nil
            default:
                literal.append(character)
                previousWasWildcard = false
            }
            index += 1
        }
        flush()
        return fragments
    }
}

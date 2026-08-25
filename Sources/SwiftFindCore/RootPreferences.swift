import Foundation

public enum RootSet {
    public static func minimal(_ roots: [String]) -> [String] {
        let normalized = Array(Set(roots.map(PathUtilities.normalizeRoot).filter { !$0.isEmpty }))
            .sorted { lhs, rhs in
                if lhs.count == rhs.count { return lhs < rhs }
                return lhs.count < rhs.count
            }

        var result: [String] = []
        for candidate in normalized {
            if result.contains(where: { PathUtilities.isSameOrDescendant(candidate, of: $0) }) {
                continue
            }
            result.removeAll { PathUtilities.isSameOrDescendant($0, of: candidate) }
            result.append(candidate)
        }
        return result.sorted()
    }

    public static func adding(_ root: String, to roots: [String]) -> [String] {
        minimal(roots + [root])
    }

    public static func removing(_ root: String, from roots: [String]) -> [String] {
        let target = PathUtilities.normalizeRoot(root)
        return minimal(roots.filter { PathUtilities.normalizeRoot($0) != target })
    }
}

public final class RootPreferences {
    private let defaults: UserDefaults
    private let key: String
    private let legacyDefaults: [UserDefaults]

    public init(
        defaults: UserDefaults = .standard,
        key: String = "indexedRoots",
        legacyDefaults: [UserDefaults] = []
    ) {
        self.defaults = defaults
        self.key = key
        self.legacyDefaults = legacyDefaults
    }

    public var hasStoredValue: Bool {
        defaults.object(forKey: key) != nil
    }

    public func load(defaultRoots: [String] = []) -> [String] {
        if hasStoredValue {
            return RootSet.minimal(defaults.stringArray(forKey: key) ?? [])
        }
        for candidate in legacyDefaults where candidate.object(forKey: key) != nil {
            let migrated = RootSet.minimal(candidate.stringArray(forKey: key) ?? [])
            save(migrated)
            return migrated
        }
        let initial = RootSet.minimal(defaultRoots)
        save(initial)
        return initial
    }

    public func save(_ roots: [String]) {
        defaults.set(RootSet.minimal(roots), forKey: key)
    }
}

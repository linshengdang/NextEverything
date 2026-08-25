import Darwin
import Foundation

public enum PathUtilities {
    public static func normalize(_ path: String) -> String {
        guard !path.isEmpty else { return path }

        let expanded = (path as NSString).expandingTildeInPath
        let isAbsolute = expanded.hasPrefix("/")
        var components: [Substring] = []
        for component in expanded.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." { continue }
            if component == ".." {
                if !components.isEmpty && components.last != ".." {
                    components.removeLast()
                } else if !isAbsolute {
                    components.append(component)
                }
            } else {
                components.append(component)
            }
        }

        let joined = components.joined(separator: "/")
        if isAbsolute {
            return joined.isEmpty ? "/" : "/" + joined
        }
        return joined.isEmpty ? "." : joined
    }

    public static func normalizeRoot(_ path: String) -> String {
        let normalized = normalize(path)
        guard !normalized.isEmpty else { return normalized }
        return resolvedRealPath(normalized) ?? normalized
    }

    public static func isSameOrDescendant(_ path: String, of root: String) -> Bool {
        let candidate = normalize(path)
        let normalizedRoot = normalize(root)

        return isSameOrDescendantLexically(candidate, of: normalizedRoot)
            || isSameOrDescendantLexically(
                canonicalizingParent(of: candidate),
                of: normalizeRoot(normalizedRoot)
            )
    }

    public static func deepestContainingRoot(for path: String, roots: [String]) -> String? {
        roots
            .filter { isSameOrDescendant(path, of: $0) }
            .max { $0.count < $1.count }
    }

    private static func canonicalizingParent(of path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let parentPath = url.deletingLastPathComponent().path
        let resolvedParent = resolvedRealPath(parentPath) ?? normalize(parentPath)
        return normalize(URL(fileURLWithPath: resolvedParent).appendingPathComponent(url.lastPathComponent).path)
    }

    private static func isSameOrDescendantLexically(_ path: String, of root: String) -> Bool {
        if path == root { return true }
        if root == "/" { return path.hasPrefix("/") }
        return path.hasPrefix(root + "/")
    }

    private static func resolvedRealPath(_ path: String) -> String? {
        path.withCString { pointer in
            guard let resolved = Darwin.realpath(pointer, nil) else { return nil }
            defer { free(resolved) }
            return String(cString: resolved)
        }
    }
}

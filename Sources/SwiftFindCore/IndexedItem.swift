import Foundation

public struct IndexedItem: Identifiable, Hashable, Sendable {
    public let path: String
    public let rootPath: String
    public let name: String
    public let parentPath: String
    public let normalizedName: String
    public let normalizedPath: String
    public let isDirectory: Bool
    public let size: Int64?
    public let modifiedAt: Date?

    public var id: String { path }

    public init(
        path: String,
        rootPath: String,
        name: String? = nil,
        parentPath: String? = nil,
        isDirectory: Bool,
        size: Int64? = nil,
        modifiedAt: Date? = nil
    ) {
        let normalizedPathValue = PathUtilities.normalize(path)
        let normalizedRootValue = PathUtilities.normalize(rootPath)
        let url = URL(fileURLWithPath: normalizedPathValue)
        let itemName = name ?? url.lastPathComponent
        let itemParent = parentPath ?? url.deletingLastPathComponent().path

        self.path = normalizedPathValue
        self.rootPath = normalizedRootValue
        self.name = itemName.isEmpty ? normalizedPathValue : itemName
        self.parentPath = PathUtilities.normalize(itemParent)
        normalizedName = SearchQuery.normalize(self.name)
        normalizedPath = SearchQuery.normalize(normalizedPathValue)
        self.isDirectory = isDirectory
        self.size = isDirectory ? nil : size
        self.modifiedAt = modifiedAt
    }

    public init(
        storedPath: String,
        rootPath: String,
        name: String,
        parentPath: String,
        normalizedName: String,
        normalizedPath: String,
        isDirectory: Bool,
        size: Int64?,
        modifiedAt: Date?
    ) {
        path = storedPath
        self.rootPath = rootPath
        self.name = name
        self.parentPath = parentPath
        self.normalizedName = normalizedName
        self.normalizedPath = normalizedPath
        self.isDirectory = isDirectory
        self.size = size
        self.modifiedAt = modifiedAt
    }

    public static func read(from url: URL, rootPath: String) throws -> IndexedItem {
        let values = try url.resourceValues(forKeys: resourceKeys)
        return make(from: url, rootPath: rootPath, values: values)
    }

    static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .fileSizeKey,
        .contentModificationDateKey
    ]

    static func make(
        from url: URL,
        rootPath: String,
        values: URLResourceValues
    ) -> IndexedItem {
        let path = url.path
        let name = url.lastPathComponent
        return IndexedItem(
            storedPath: path,
            rootPath: rootPath,
            name: name.isEmpty ? path : name,
            parentPath: url.deletingLastPathComponent().path,
            normalizedName: SearchQuery.normalize(name.isEmpty ? path : name),
            normalizedPath: SearchQuery.normalize(path),
            isDirectory: values.isDirectory ?? false,
            size: values.fileSize.map(Int64.init),
            modifiedAt: values.contentModificationDate
        )
    }

    static func makeFast(
        from url: URL,
        rootPath: String,
        isDirectory: Bool
    ) -> IndexedItem {
        let path = url.path
        let name = url.lastPathComponent
        let displayName = name.isEmpty ? path : name
        let normalizedPath = SearchQuery.normalize(path)
        let normalizedName = name.isEmpty
            ? normalizedPath
            : (normalizedPath as NSString).lastPathComponent
        return IndexedItem(
            storedPath: path,
            rootPath: rootPath,
            name: displayName,
            parentPath: url.deletingLastPathComponent().path,
            normalizedName: normalizedName,
            normalizedPath: normalizedPath,
            isDirectory: isDirectory,
            size: nil,
            modifiedAt: nil
        )
    }
}

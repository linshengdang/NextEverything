import Darwin
import Foundation

public struct FileExportFailure: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case sourceUnavailable
        case other
    }

    public let sourcePath: String
    public let reason: String
    public let kind: Kind

    public init(
        sourcePath: String,
        reason: String,
        kind: Kind = .other
    ) {
        self.sourcePath = sourcePath
        self.reason = reason
        self.kind = kind
    }
}

public struct FileExportReport: Equatable, Sendable {
    public let requestedCount: Int
    public let copiedCount: Int
    public let collisionRenamedCount: Int
    public let skippedDirectoryCount: Int
    public let failures: [FileExportFailure]

    public var failedCount: Int { failures.count }

    public init(
        requestedCount: Int,
        copiedCount: Int,
        collisionRenamedCount: Int,
        skippedDirectoryCount: Int,
        failures: [FileExportFailure]
    ) {
        self.requestedCount = requestedCount
        self.copiedCount = copiedCount
        self.collisionRenamedCount = collisionRenamedCount
        self.skippedDirectoryCount = skippedDirectoryCount
        self.failures = failures
    }
}

public enum FileExporterError: LocalizedError, Sendable {
    case destinationUnavailable(String)
    case destinationIsNotDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .destinationUnavailable(let path):
            return "导出目录不存在或不可访问：\(path)"
        case .destinationIsNotDirectory(let path):
            return "导出目标不是目录：\(path)"
        }
    }
}

public enum FileExporter {
    public static func export(
        items: [IndexedItem],
        to destinationDirectory: URL
    ) async throws -> FileExportReport {
        try await Task.detached(priority: .utility) {
            try exportSynchronously(items: items, to: destinationDirectory)
        }.value
    }

    private static func exportSynchronously(
        items: [IndexedItem],
        to destinationDirectory: URL
    ) throws -> FileExportReport {
        let fileManager = FileManager()
        let destinationPath = PathUtilities.normalizeRoot(destinationDirectory.path)
        var destinationIsDirectory: ObjCBool = false
        guard fileManager.fileExists(
            atPath: destinationPath,
            isDirectory: &destinationIsDirectory
        ) else {
            throw FileExporterError.destinationUnavailable(destinationPath)
        }
        guard destinationIsDirectory.boolValue else {
            throw FileExporterError.destinationIsNotDirectory(destinationPath)
        }

        let destinationRoot = URL(fileURLWithPath: destinationPath, isDirectory: true)
        var copiedCount = 0
        var collisionRenamedCount = 0
        var skippedDirectoryCount = 0
        var failures: [FileExportFailure] = []
        var nextCollisionIndexByName: [String: Int] = [:]

        for item in items {
            do {
                let relativeComponents = try relativePathComponents(for: item)
                switch try validateSource(
                    item,
                    relativeComponents: relativeComponents
                ) {
                case .directory:
                    skippedDirectoryCount += 1
                    continue
                case .regularFile:
                    break
                }

                let stagingDirectory = try makeStagingDirectory(
                    under: destinationRoot,
                    fileManager: fileManager
                )
                defer { try? fileManager.removeItem(at: stagingDirectory) }

                let temporaryTarget = stagingDirectory.appendingPathComponent("item")
                try copyRegularFile(
                    atPath: item.path,
                    toPath: temporaryTarget.path
                )

                let baseName = relativeComponents.last!
                var collisionIndex = nextCollisionIndexByName[baseName] ?? 0
                while true {
                    let candidateName = targetFileName(
                        baseName: baseName,
                        collisionIndex: collisionIndex
                    )
                    let finalTarget = destinationRoot.appendingPathComponent(
                        candidateName,
                        isDirectory: false
                    )
                    if try moveItemExclusively(
                        atPath: temporaryTarget.path,
                        toPath: finalTarget.path
                    ) {
                        copiedCount += 1
                        if collisionIndex > 0 {
                            collisionRenamedCount += 1
                        }
                        nextCollisionIndexByName[baseName] = collisionIndex == Int.max
                            ? Int.max
                            : collisionIndex + 1
                        break
                    }
                    guard collisionIndex < Int.max else {
                        throw ExportItemError.cannotAllocateTargetName(baseName)
                    }
                    collisionIndex += 1
                }
            } catch {
                failures.append(FileExportFailure(
                    sourcePath: item.path,
                    reason: error.localizedDescription,
                    kind: failureKind(for: error)
                ))
            }
        }

        return FileExportReport(
            requestedCount: items.count,
            copiedCount: copiedCount,
            collisionRenamedCount: collisionRenamedCount,
            skippedDirectoryCount: skippedDirectoryCount,
            failures: failures
        )
    }

    private static func relativePathComponents(for item: IndexedItem) throws -> [String] {
        let sourceComponents = URL(
            fileURLWithPath: PathUtilities.normalize(item.path)
        ).standardizedFileURL.pathComponents
        let rootComponents = URL(
            fileURLWithPath: PathUtilities.normalize(item.rootPath)
        ).standardizedFileURL.pathComponents

        guard sourceComponents.count > rootComponents.count,
              sourceComponents.starts(with: rootComponents) else {
            throw ExportItemError.sourceOutsideRoot(item.path, item.rootPath)
        }

        let relativeComponents = Array(sourceComponents.dropFirst(rootComponents.count))
        guard relativeComponents.allSatisfy({ component in
            !component.isEmpty && component != "/" && component != "." && component != ".."
        }) else {
            throw ExportItemError.invalidRelativePath(item.path)
        }
        return relativeComponents
    }

    private static func validateSource(
        _ item: IndexedItem,
        relativeComponents: [String]
    ) throws -> ValidatedSourceKind {
        let rootPath = PathUtilities.normalize(item.rootPath)
        guard try entryKind(atPath: rootPath) == .directory else {
            throw ExportItemError.sourceRootUnavailable(rootPath)
        }

        var current = URL(fileURLWithPath: rootPath, isDirectory: true)
        for component in relativeComponents.dropLast() {
            current.appendPathComponent(component, isDirectory: true)
            switch try entryKind(atPath: current.path) {
            case .directory:
                continue
            case .symbolicLink:
                throw ExportItemError.sourceParentIsSymbolicLink(current.path)
            case .regularFile, .other:
                throw ExportItemError.sourceParentIsNotDirectory(current.path)
            case nil:
                throw ExportItemError.sourceUnavailable(item.path)
            }
        }

        switch try entryKind(atPath: item.path) {
        case .directory:
            return .directory
        case .regularFile:
            return .regularFile
        case .symbolicLink:
            throw ExportItemError.sourceIsSymbolicLink(item.path)
        case .other:
            throw ExportItemError.unsupportedSourceType(item.path)
        case nil:
            throw ExportItemError.sourceUnavailable(item.path)
        }
    }

    private static func failureKind(for error: Error) -> FileExportFailure.Kind {
        guard let exportError = error as? ExportItemError else { return .other }
        switch exportError {
        case .sourceUnavailable, .sourceRootUnavailable:
            return .sourceUnavailable
        default:
            return .other
        }
    }

    private static func targetFileName(
        baseName: String,
        collisionIndex: Int
    ) -> String {
        guard collisionIndex > 0 else { return baseName }
        let suffix = " (\(collisionIndex))"
        guard !baseName.hasPrefix("."),
              let separator = baseName.lastIndex(of: "."),
              separator != baseName.startIndex,
              baseName.index(after: separator) != baseName.endIndex else {
            return baseName + suffix
        }

        return String(baseName[..<separator]) + suffix + String(baseName[separator...])
    }

    private static func copyRegularFile(
        atPath sourcePath: String,
        toPath destinationPath: String
    ) throws {
        let flags = copyfile_flags_t(
            COPYFILE_ALL
                | COPYFILE_EXCL
                | COPYFILE_NOFOLLOW_SRC
                | COPYFILE_NOFOLLOW_DST
        )
        let result = sourcePath.withCString { source in
            destinationPath.withCString { destination in
                copyfile(source, destination, nil, flags)
            }
        }
        guard result == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard try entryKind(atPath: destinationPath) == .regularFile else {
            throw ExportItemError.unsupportedSourceType(sourcePath)
        }
    }

    private static func moveItemExclusively(
        atPath sourcePath: String,
        toPath destinationPath: String
    ) throws -> Bool {
        let result = sourcePath.withCString { source in
            destinationPath.withCString { destination in
                renameatx_np(
                    AT_FDCWD,
                    source,
                    AT_FDCWD,
                    destination,
                    UInt32(RENAME_EXCL)
                )
            }
        }
        if result == 0 {
            return true
        }
        if errno == EEXIST {
            return false
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }

    private static func makeStagingDirectory(
        under parent: URL,
        fileManager: FileManager
    ) throws -> URL {
        for _ in 0..<10 {
            let candidate = parent.appendingPathComponent(
                ".nexteverything-export-\(UUID().uuidString)",
                isDirectory: true
            )
            do {
                try fileManager.createDirectory(
                    at: candidate,
                    withIntermediateDirectories: false
                )
                return candidate
            } catch {
                if try entryKind(atPath: candidate.path) != nil {
                    continue
                }
                throw error
            }
        }
        throw ExportItemError.cannotCreateTemporaryDirectory(parent.path)
    }

    private static func entryKind(atPath path: String) throws -> EntryKind? {
        var info = stat()
        if lstat(path, &info) == 0 {
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                return .directory
            case S_IFREG:
                return .regularFile
            case S_IFLNK:
                return .symbolicLink
            default:
                return .other
            }
        }
        if errno == ENOENT {
            return nil
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}

private enum EntryKind: Equatable {
    case directory
    case regularFile
    case symbolicLink
    case other
}

private enum ValidatedSourceKind {
    case directory
    case regularFile
}

private enum ExportItemError: LocalizedError {
    case sourceUnavailable(String)
    case sourceRootUnavailable(String)
    case sourceOutsideRoot(String, String)
    case sourceParentIsSymbolicLink(String)
    case sourceParentIsNotDirectory(String)
    case sourceIsSymbolicLink(String)
    case unsupportedSourceType(String)
    case invalidRelativePath(String)
    case cannotAllocateTargetName(String)
    case cannotCreateTemporaryDirectory(String)

    var errorDescription: String? {
        switch self {
        case .sourceUnavailable(let path):
            return "源文件不存在或不可访问：\(path)"
        case .sourceRootUnavailable(let path):
            return "索引根目录不存在或不可访问：\(path)"
        case .sourceOutsideRoot(let path, let root):
            return "源文件不在索引根目录中：\(path)（根目录：\(root)）"
        case .sourceParentIsSymbolicLink(let path):
            return "源文件的上级目录是符号链接：\(path)"
        case .sourceParentIsNotDirectory(let path):
            return "源文件路径中的上级项目不是目录：\(path)"
        case .sourceIsSymbolicLink(let path):
            return "不导出符号链接文件：\(path)"
        case .unsupportedSourceType(let path):
            return "不支持该源文件类型：\(path)"
        case .invalidRelativePath(let path):
            return "无法生成安全的相对路径：\(path)"
        case .cannotAllocateTargetName(let name):
            return "无法为重名文件分配目标名称：\(name)"
        case .cannotCreateTemporaryDirectory(let path):
            return "无法在目标目录中创建临时目录：\(path)"
        }
    }
}

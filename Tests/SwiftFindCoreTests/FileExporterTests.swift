import Foundation
import XCTest
@testable import SwiftFindCore

final class FileExporterTests: XCTestCase {
    func testNestedSourceExportsFlat() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let source = root.appendingPathComponent("Documents/Reports/annual.txt")
        try createDirectory(source.deletingLastPathComponent())
        try createDirectory(destination)
        try "annual report".write(to: source, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [item(at: source, root: root)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 1)
        XCTAssertEqual(report.collisionRenamedCount, 0)
        XCTAssertEqual(report.failedCount, 0)
        XCTAssertEqual(
            try String(
                contentsOf: destination.appendingPathComponent("annual.txt"),
                encoding: .utf8
            ),
            "annual report"
        )
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("Documents").path
        ))
    }

    func testExistingCandidatesArePreservedAndNextSuffixIsUsed() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let source = root.appendingPathComponent("report.txt")
        let existing = destination.appendingPathComponent("report.txt")
        let existingSuffix = destination.appendingPathComponent("report (1).txt")
        try createDirectory(root)
        try createDirectory(destination)
        try "new".write(to: source, atomically: true, encoding: .utf8)
        try "existing".write(to: existing, atomically: true, encoding: .utf8)
        try "existing suffix".write(to: existingSuffix, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [item(at: source, root: root)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 1)
        XCTAssertEqual(report.collisionRenamedCount, 1)
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "existing")
        XCTAssertEqual(
            try String(contentsOf: existingSuffix, encoding: .utf8),
            "existing suffix"
        )
        XCTAssertEqual(
            try String(
                contentsOf: destination.appendingPathComponent("report (2).txt"),
                encoding: .utf8
            ),
            "new"
        )
        try assertNoStagingDirectories(in: destination)
    }

    func testDuplicateBasenamesUseInputOrder() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let firstRoot = workspace.appendingPathComponent("first", isDirectory: true)
        let secondRoot = workspace.appendingPathComponent("second", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let first = firstRoot.appendingPathComponent("Reports/report.txt")
        let second = secondRoot.appendingPathComponent("Archive/report.txt")
        try createDirectory(first.deletingLastPathComponent())
        try createDirectory(second.deletingLastPathComponent())
        try createDirectory(destination)
        try "first".write(to: first, atomically: true, encoding: .utf8)
        try "second".write(to: second, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [item(at: first, root: firstRoot), item(at: second, root: secondRoot)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 2)
        XCTAssertEqual(report.collisionRenamedCount, 1)
        XCTAssertEqual(
            try String(
                contentsOf: destination.appendingPathComponent("report.txt"),
                encoding: .utf8
            ),
            "first"
        )
        XCTAssertEqual(
            try String(
                contentsOf: destination.appendingPathComponent("report (1).txt"),
                encoding: .utf8
            ),
            "second"
        )
    }

    func testSuffixNamingForExtensionsAndHiddenFiles() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        try createDirectory(root)
        try createDirectory(destination)

        let names = ["archive.tar.gz", "README", ".env", ".env.local"]
        var items: [IndexedItem] = []
        for name in names {
            let source = root.appendingPathComponent(name)
            try name.write(to: source, atomically: true, encoding: .utf8)
            let indexedItem = item(at: source, root: root)
            items.append(indexedItem)
            items.append(indexedItem)
        }

        let report = try await FileExporter.export(items: items, to: destination)

        XCTAssertEqual(report.copiedCount, 8)
        XCTAssertEqual(report.collisionRenamedCount, 4)
        let expectedNames = [
            "archive.tar.gz",
            "archive.tar (1).gz",
            "README",
            "README (1)",
            ".env",
            ".env (1)",
            ".env.local",
            ".env.local (1)"
        ]
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: destination.path).sorted(),
            expectedNames.sorted()
        )
    }

    func testOccupiedDirectoryAndSymbolicLinkUseSuffixes() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let directorySource = root.appendingPathComponent("folder.txt")
        let linkSource = root.appendingPathComponent("linked.txt")
        let linkTarget = workspace.appendingPathComponent("outside.txt")
        try createDirectory(root)
        try createDirectory(destination)
        try createDirectory(destination.appendingPathComponent("folder.txt", isDirectory: true))
        try "directory source".write(to: directorySource, atomically: true, encoding: .utf8)
        try "link source".write(to: linkSource, atomically: true, encoding: .utf8)
        try "outside".write(to: linkTarget, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: destination.appendingPathComponent("linked.txt"),
            withDestinationURL: linkTarget
        )

        let report = try await FileExporter.export(
            items: [
                item(at: directorySource, root: root),
                item(at: linkSource, root: root)
            ],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 2)
        XCTAssertEqual(report.collisionRenamedCount, 2)
        XCTAssertEqual(
            try String(
                contentsOf: destination.appendingPathComponent("folder (1).txt"),
                encoding: .utf8
            ),
            "directory source"
        )
        XCTAssertEqual(
            try String(
                contentsOf: destination.appendingPathComponent("linked (1).txt"),
                encoding: .utf8
            ),
            "link source"
        )
        XCTAssertEqual(try String(contentsOf: linkTarget, encoding: .utf8), "outside")
    }

    func testSourceAlreadyInDestinationUsesSuffix() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let source = workspace.appendingPathComponent("file.txt")
        try "original".write(to: source, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [item(at: source, root: workspace)],
            to: workspace
        )

        XCTAssertEqual(report.copiedCount, 1)
        XCTAssertEqual(report.collisionRenamedCount, 1)
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "original")
        XCTAssertEqual(
            try String(
                contentsOf: workspace.appendingPathComponent("file (1).txt"),
                encoding: .utf8
            ),
            "original"
        )
        try assertNoStagingDirectories(in: workspace)
    }

    func testDirectoriesAreSkippedWhileFilesContinue() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let directory = root.appendingPathComponent("Folder", isDirectory: true)
        let source = root.appendingPathComponent("file.txt")
        try createDirectory(directory)
        try createDirectory(destination)
        try "file".write(to: source, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [
                item(at: directory, root: root, isDirectory: true),
                item(at: source, root: root)
            ],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 1)
        XCTAssertEqual(report.skippedDirectoryCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("file.txt").path
        ))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("Folder").path
        ))
    }

    func testPerItemFailureDoesNotStopBatch() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let missing = root.appendingPathComponent("missing.txt")
        let source = root.appendingPathComponent("valid.txt")
        try createDirectory(root)
        try createDirectory(destination)
        try "valid".write(to: source, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [item(at: missing, root: root), item(at: source, root: root)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 1)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(report.failures.first?.sourcePath, missing.path)
        XCTAssertEqual(report.failures.first?.kind, .sourceUnavailable)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("valid.txt").path
        ))
    }

    func testSourceOutsideDeclaredRootIsRejected() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let outside = workspace.appendingPathComponent("outside.txt")
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        try createDirectory(root)
        try createDirectory(destination)
        try "outside".write(to: outside, atomically: true, encoding: .utf8)

        let report = try await FileExporter.export(
            items: [item(at: outside, root: root)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), [])
    }

    func testSourceSymbolicLinkIsRejected() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let target = workspace.appendingPathComponent("outside.txt")
        let sourceLink = root.appendingPathComponent("linked.txt")
        try createDirectory(root)
        try createDirectory(destination)
        try "outside".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: sourceLink,
            withDestinationURL: target
        )

        let report = try await FileExporter.export(
            items: [item(at: sourceLink, root: root)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("linked.txt").path
        ))
    }

    func testSourceParentSymbolicLinkIsRejected() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let actualParent = root.appendingPathComponent("actual", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let actualSource = actualParent.appendingPathComponent("file.txt")
        let linkedParent = root.appendingPathComponent("linked", isDirectory: true)
        try createDirectory(actualParent)
        try createDirectory(destination)
        try "inside root".write(to: actualSource, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: linkedParent,
            withDestinationURL: actualParent
        )

        let source = linkedParent.appendingPathComponent("file.txt")
        let report = try await FileExporter.export(
            items: [item(at: source, root: root)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), [])
    }

    func testStaleFileItemThatBecameDirectoryIsSkipped() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("root", isDirectory: true)
        let staleSource = root.appendingPathComponent("stale", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        try createDirectory(staleSource)
        try createDirectory(destination)
        try "child".write(
            to: staleSource.appendingPathComponent("child.txt"),
            atomically: true,
            encoding: .utf8
        )

        let report = try await FileExporter.export(
            items: [item(at: staleSource, root: root, isDirectory: false)],
            to: destination
        )

        XCTAssertEqual(report.copiedCount, 0)
        XCTAssertEqual(report.skippedDirectoryCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("stale").path
        ))
    }

    func testConcurrentExportsClaimDistinctNames() async throws {
        let workspace = try makeWorkspace()
        defer { try? FileManager.default.removeItem(at: workspace) }
        let firstRoot = workspace.appendingPathComponent("first", isDirectory: true)
        let secondRoot = workspace.appendingPathComponent("second", isDirectory: true)
        let destination = workspace.appendingPathComponent("export", isDirectory: true)
        let first = firstRoot.appendingPathComponent("same.txt")
        let second = secondRoot.appendingPathComponent("same.txt")
        try createDirectory(firstRoot)
        try createDirectory(secondRoot)
        try createDirectory(destination)
        try "A".write(to: first, atomically: true, encoding: .utf8)
        try "B".write(to: second, atomically: true, encoding: .utf8)

        async let firstReport = FileExporter.export(
            items: [item(at: first, root: firstRoot)],
            to: destination
        )
        async let secondReport = FileExporter.export(
            items: [item(at: second, root: secondRoot)],
            to: destination
        )
        let reports = try await [firstReport, secondReport]

        XCTAssertEqual(reports.map(\.copiedCount).reduce(0, +), 2)
        XCTAssertEqual(reports.map(\.collisionRenamedCount).reduce(0, +), 1)
        let exportedContents = try ["same.txt", "same (1).txt"].map { name in
            try String(
                contentsOf: destination.appendingPathComponent(name),
                encoding: .utf8
            )
        }
        XCTAssertEqual(Set(exportedContents), Set(["A", "B"]))
        try assertNoStagingDirectories(in: destination)
    }

    private func makeWorkspace() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileExporterTests.\(UUID().uuidString)", isDirectory: true)
        try createDirectory(url)
        return url
    }

    private func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true
        )
    }

    private func item(
        at url: URL,
        root: URL,
        isDirectory: Bool = false
    ) -> IndexedItem {
        IndexedItem(
            path: url.path,
            rootPath: root.path,
            isDirectory: isDirectory
        )
    }

    private func assertNoStagingDirectories(in directory: URL) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertFalse(names.contains { $0.hasPrefix(".nexteverything-export-") })
    }
}

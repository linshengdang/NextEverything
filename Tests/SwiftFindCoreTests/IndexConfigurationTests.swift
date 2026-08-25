import Foundation
import XCTest
@testable import SwiftFindCore

final class IndexConfigurationTests: XCTestCase {
    func testCatalogIncludesSystemLocationsVolumesAndExistingRoots() throws {
        let root = try temporaryDirectory()
        let home = root.appendingPathComponent("home", isDirectory: true)
        let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
        let volume = root.appendingPathComponent("Portable", isDirectory: true)
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)

        let locations = IndexLocationCatalog.locations(
            homePath: home.path,
            mountedVolumePaths: [volume.path],
            existingRoots: [root.appendingPathComponent("custom").path]
        )

        XCTAssertTrue(locations.contains { $0.name == "整台 Mac" && $0.path == "/" })
        XCTAssertTrue(locations.contains {
            $0.name == "个人目录" && $0.path == PathUtilities.normalizeRoot(home.path)
        })
        XCTAssertTrue(locations.contains {
            $0.name == "桌面" && $0.path == PathUtilities.normalizeRoot(desktop.path)
        })
        XCTAssertTrue(locations.contains {
            $0.name == "Portable" && $0.path == PathUtilities.normalizeRoot(volume.path)
        })
        XCTAssertTrue(locations.contains { $0.name == "custom" })
        XCTAssertEqual(Set(locations.map(\.path)).count, locations.count)
    }

    func testStoragePrefersNextEveryThingThenMyEverythingThenSwiftFind() throws {
        let support = try temporaryDirectory()
        let swiftFind = support
            .appendingPathComponent("SwiftFind", isDirectory: true)
            .appendingPathComponent("index.sqlite3")
        try FileManager.default.createDirectory(
            at: swiftFind.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        XCTAssertTrue(FileManager.default.createFile(atPath: swiftFind.path, contents: Data()))

        XCTAssertEqual(
            try IndexStorage.databasePath(applicationSupportDirectory: support),
            swiftFind.path
        )

        let myEverything = support
            .appendingPathComponent("MyEverything", isDirectory: true)
            .appendingPathComponent("index.sqlite3")
        try FileManager.default.createDirectory(
            at: myEverything.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        XCTAssertTrue(FileManager.default.createFile(atPath: myEverything.path, contents: Data()))
        XCTAssertEqual(
            try IndexStorage.databasePath(applicationSupportDirectory: support),
            myEverything.path
        )

        let nextEveryThing = support
            .appendingPathComponent("NextEveryThing", isDirectory: true)
            .appendingPathComponent("index.sqlite3")
        try FileManager.default.createDirectory(
            at: nextEveryThing.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        XCTAssertTrue(FileManager.default.createFile(atPath: nextEveryThing.path, contents: Data()))
        XCTAssertEqual(
            try IndexStorage.databasePath(applicationSupportDirectory: support),
            nextEveryThing.path
        )
    }

    func testFreshStorageCreatesNextEveryThingDirectory() throws {
        let support = try temporaryDirectory()
        let path = try IndexStorage.databasePath(applicationSupportDirectory: support)

        XCTAssertEqual(
            path,
            support.appendingPathComponent("NextEveryThing/index.sqlite3").path
        )
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: support.appendingPathComponent("NextEveryThing").path
        ))
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NextEveryThingConfigTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }
}

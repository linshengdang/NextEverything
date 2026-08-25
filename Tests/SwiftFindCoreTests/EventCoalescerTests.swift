import CoreServices
import XCTest
@testable import SwiftFindCore

final class EventCoalescerTests: XCTestCase {
    func testDeduplicatesAndRemovesDescendantsWhenParentExists() {
        let events = [
            FileSystemEvent(path: "/root/folder/child.txt", flags: 0),
            FileSystemEvent(path: "/root/folder", flags: 0),
            FileSystemEvent(path: "/root/folder", flags: 0),
            FileSystemEvent(path: "/outside/file.txt", flags: 0)
        ]

        let plan = EventCoalescer.coalesce(events, roots: ["/root"])

        XCTAssertEqual(plan.changedPaths, ["/root/folder"])
        XCTAssertTrue(plan.fullScanRoots.isEmpty)
    }

    func testCriticalFlagsRequestFullRootScan() {
        let criticalFlags: [FSEventStreamEventFlags] = [
            FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs),
            FSEventStreamEventFlags(kFSEventStreamEventFlagUserDropped),
            FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped),
            FSEventStreamEventFlags(kFSEventStreamEventFlagEventIdsWrapped),
            FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged)
        ]

        for flag in criticalFlags {
            let plan = EventCoalescer.coalesce(
                [FileSystemEvent(path: "/root/changed", flags: flag)],
                roots: ["/root"]
            )
            XCTAssertEqual(plan.fullScanRoots, ["/root"])
            XCTAssertTrue(plan.changedPaths.isEmpty)
        }
    }

    func testRenameIsIncrementalAndCarriesEventID() {
        let event = FileSystemEvent(
            path: "/root/renamed.txt",
            flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed),
            eventID: 42
        )

        let plan = EventCoalescer.coalesce([event], roots: ["/root"])

        XCTAssertEqual(event.eventID, 42)
        XCTAssertTrue(plan.fullScanRoots.isEmpty)
        XCTAssertEqual(plan.changedPaths, ["/root/renamed.txt"])
    }

    func testFullScanSuppressesIncrementalPathsInSameRootOnly() {
        let plan = EventCoalescer.coalesce(
            [
                FileSystemEvent(
                    path: "/root/a",
                    flags: FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped)
                ),
                FileSystemEvent(path: "/root/b", flags: 0),
                FileSystemEvent(path: "/other/c", flags: 0)
            ],
            roots: ["/root", "/other"]
        )

        XCTAssertEqual(plan.fullScanRoots, ["/root"])
        XCTAssertEqual(plan.changedPaths, ["/other/c"])
    }

    func testRemovedItemRemainsAnIncrementalCalibration() {
        let event = FileSystemEvent(
            path: "/root/removed.txt",
            flags: FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved)
        )

        let plan = EventCoalescer.coalesce([event], roots: ["/root"])

        XCTAssertTrue(plan.fullScanRoots.isEmpty)
        XCTAssertEqual(plan.changedPaths, ["/root/removed.txt"])
    }

    func testExcludedDatabaseEventsDoNotCreateIncrementalOrFullScanWork() {
        let critical = FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped)
        let plan = EventCoalescer.coalesce(
            [
                FileSystemEvent(path: "/root/Library/App/index.sqlite3-wal", flags: 0),
                FileSystemEvent(path: "/root/Library/App", flags: critical),
                FileSystemEvent(path: "/root/Documents/new.pdf", flags: 0)
            ],
            roots: ["/root"],
            excludedPaths: ["/root/Library/App"]
        )

        XCTAssertTrue(plan.fullScanRoots.isEmpty)
        XCTAssertEqual(plan.changedPaths, ["/root/Documents/new.pdf"])
    }

    func testRealWatcherReportsCreateRenameAndDelete() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftFind-FSEvents-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let canonicalRoot = PathUtilities.normalizeRoot(root.path)
        let recorder = EventRecorder()
        let watcher = FileSystemWatcher(paths: [root.path]) { events in
            Task { await recorder.append(events) }
        }
        try watcher.start()
        defer { watcher.stop() }

        try await Task.sleep(nanoseconds: 500_000_000)
        let created = root.appendingPathComponent("created.txt")
        let renamed = root.appendingPathComponent("renamed.txt")
        try Data("event".utf8).write(to: created)
        try await Task.sleep(nanoseconds: 700_000_000)
        try FileManager.default.moveItem(at: created, to: renamed)
        try await Task.sleep(nanoseconds: 700_000_000)
        try FileManager.default.removeItem(at: renamed)
        try await Task.sleep(nanoseconds: 900_000_000)

        let events = await recorder.events
        XCTAssertTrue(events.contains { $0.path == canonicalRoot + "/created.txt" })
        XCTAssertTrue(events.contains { $0.path == canonicalRoot + "/renamed.txt" })
        XCTAssertTrue(events.contains {
            $0.flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated) != 0
        })
        XCTAssertTrue(events.contains {
            $0.flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed) != 0
        })
        XCTAssertTrue(events.contains {
            $0.flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved) != 0
        })
        XCTAssertTrue(events.allSatisfy { $0.eventID > 0 })
    }
}

private actor EventRecorder {
    private(set) var events: [FileSystemEvent] = []

    func append(_ batch: [FileSystemEvent]) {
        events.append(contentsOf: batch)
    }
}

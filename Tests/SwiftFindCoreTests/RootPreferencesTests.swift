import Foundation
import XCTest
@testable import SwiftFindCore

final class RootPreferencesTests: XCTestCase {
    func testPathNormalizationAndComponentBoundary() {
        XCTAssertEqual(PathUtilities.normalize("/tmp/work/../work/"), "/tmp/work")
        XCTAssertEqual(PathUtilities.normalizeRoot("/tmp"), "/private/tmp")
        XCTAssertTrue(PathUtilities.isSameOrDescendant("/tmp/work/a", of: "/tmp/work"))
        XCTAssertFalse(PathUtilities.isSameOrDescendant("/tmp/work2/a", of: "/tmp/work"))
    }

    func testMinimalRootsRemoveDuplicatesAndNestedDirectories() {
        XCTAssertEqual(
            RootSet.minimal(["/Users/example/work/src", "/Users/example/work", "/Users/example/work/", "/Users/example/work2"]),
            ["/Users/example/work", "/Users/example/work2"]
        )

        XCTAssertEqual(
            RootSet.adding("/Users/example", to: ["/Users/example/work", "/var/data"]),
            ["/Users/example", "/var/data"]
        )
    }

    func testPreferencesRoundTripUsesInjectedDefaults() throws {
        let suiteName = "SwiftFindCoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = RootPreferences(defaults: defaults, key: "roots")

        preferences.save(["/tmp/work/sub", "/tmp/work"])

        XCTAssertEqual(preferences.load(), ["/tmp/work"])
    }

    func testMigratesLegacyRootsInPriorityOrderOnlyWhenNewPreferenceIsUnset() throws {
        let newSuite = "NextEveryThingTests.new.\(UUID().uuidString)"
        let myEverythingSuite = "NextEveryThingTests.myeverything.\(UUID().uuidString)"
        let swiftFindSuite = "NextEveryThingTests.swiftfind.\(UUID().uuidString)"
        let newDefaults = try XCTUnwrap(UserDefaults(suiteName: newSuite))
        let myEverythingDefaults = try XCTUnwrap(UserDefaults(suiteName: myEverythingSuite))
        let swiftFindDefaults = try XCTUnwrap(UserDefaults(suiteName: swiftFindSuite))
        defer {
            newDefaults.removePersistentDomain(forName: newSuite)
            myEverythingDefaults.removePersistentDomain(forName: myEverythingSuite)
            swiftFindDefaults.removePersistentDomain(forName: swiftFindSuite)
        }
        myEverythingDefaults.set(["/tmp/myeverything"], forKey: "indexedRoots")
        swiftFindDefaults.set(["/tmp/swiftfind"], forKey: "indexedRoots")
        let preferences = RootPreferences(
            defaults: newDefaults,
            legacyDefaults: [myEverythingDefaults, swiftFindDefaults]
        )

        XCTAssertEqual(preferences.load(defaultRoots: ["/tmp/default"]), ["/tmp/myeverything"])
        XCTAssertEqual(newDefaults.stringArray(forKey: "indexedRoots"), ["/tmp/myeverything"])
    }

    func testFreshInstallGetsDefaultsButExplicitEmptySelectionStaysEmpty() throws {
        let suite = "NextEveryThingTests.defaults.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = RootPreferences(defaults: defaults)

        XCTAssertEqual(preferences.load(defaultRoots: ["/tmp/default"]), ["/tmp/default"])
        preferences.save([])
        XCTAssertEqual(preferences.load(defaultRoots: ["/tmp/default"]), [])
    }
}

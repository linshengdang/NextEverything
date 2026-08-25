import Foundation

public enum IndexStorage {
    public static func databasePath(
        applicationSupportDirectory: URL,
        fileManager: FileManager = .default
    ) throws -> String {
        let newDirectory = applicationSupportDirectory
            .appendingPathComponent("NextEveryThing", isDirectory: true)
        let newDatabase = newDirectory.appendingPathComponent("index.sqlite3")
        if fileManager.fileExists(atPath: newDatabase.path) {
            return newDatabase.path
        }

        for legacyProduct in ["MyEverything", "SwiftFind"] {
            let legacyDatabase = applicationSupportDirectory
                .appendingPathComponent(legacyProduct, isDirectory: true)
                .appendingPathComponent("index.sqlite3")
            if fileManager.fileExists(atPath: legacyDatabase.path) {
                return legacyDatabase.path
            }
        }

        try fileManager.createDirectory(at: newDirectory, withIntermediateDirectories: true)
        return newDatabase.path
    }
}

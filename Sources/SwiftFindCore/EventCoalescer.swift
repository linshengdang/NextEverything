import CoreServices
import Foundation

public struct FileSystemEvent: Equatable, Sendable {
    public let path: String
    public let flags: FSEventStreamEventFlags
    public let eventID: FSEventStreamEventId

    public init(
        path: String,
        flags: FSEventStreamEventFlags,
        eventID: FSEventStreamEventId = 0
    ) {
        self.path = PathUtilities.normalize(path)
        self.flags = flags
        self.eventID = eventID
    }

    public var requiresFullScan: Bool {
        let fullScanFlags = FSEventStreamEventFlags(
            kFSEventStreamEventFlagMustScanSubDirs |
            kFSEventStreamEventFlagUserDropped |
            kFSEventStreamEventFlagKernelDropped |
            kFSEventStreamEventFlagEventIdsWrapped |
            kFSEventStreamEventFlagRootChanged
        )
        return flags & fullScanFlags != 0
    }
}

public struct FileSystemEventPlan: Equatable, Sendable {
    public let fullScanRoots: [String]
    public let changedPaths: [String]

    public init(fullScanRoots: [String], changedPaths: [String]) {
        self.fullScanRoots = fullScanRoots
        self.changedPaths = changedPaths
    }
}

public enum EventCoalescer {
    public static func coalesce(
        _ events: [FileSystemEvent],
        roots: [String],
        excludedPaths: [String] = []
    ) -> FileSystemEventPlan {
        let normalizedRoots = RootSet.minimal(roots)
        let normalizedExclusions = RootSet.minimal(excludedPaths)
        let relevantEvents = events.filter { event in
            !normalizedExclusions.contains {
                PathUtilities.isSameOrDescendant(event.path, of: $0)
            }
        }
        var fullScanRoots = Set<String>()

        for event in relevantEvents where event.requiresFullScan {
            if let root = PathUtilities.deepestContainingRoot(for: event.path, roots: normalizedRoots) {
                fullScanRoots.insert(root)
            }
        }

        let candidates = Set(relevantEvents.compactMap { event -> String? in
            guard let root = PathUtilities.deepestContainingRoot(for: event.path, roots: normalizedRoots) else {
                return nil
            }
            guard !fullScanRoots.contains(root), !event.requiresFullScan else {
                return nil
            }
            return event.path
        })
        .sorted { lhs, rhs in
            if lhs.count == rhs.count { return lhs < rhs }
            return lhs.count < rhs.count
        }

        var changedPaths: [String] = []
        for path in candidates {
            if changedPaths.contains(where: { PathUtilities.isSameOrDescendant(path, of: $0) }) {
                continue
            }
            changedPaths.append(path)
        }

        return FileSystemEventPlan(
            fullScanRoots: fullScanRoots.sorted(),
            changedPaths: changedPaths.sorted()
        )
    }
}

import CoreServices
import Foundation

public enum FileSystemWatcherError: LocalizedError {
    case noPaths
    case streamCreationFailed
    case streamStartFailed

    public var errorDescription: String? {
        switch self {
        case .noPaths:
            return "没有可监听的索引目录"
        case .streamCreationFailed:
            return "无法创建文件系统事件监听"
        case .streamStartFailed:
            return "无法启动文件系统事件监听"
        }
    }
}

public final class FileSystemWatcher {
    private final class CallbackBox {
        let handler: @Sendable ([FileSystemEvent]) -> Void

        init(handler: @escaping @Sendable ([FileSystemEvent]) -> Void) {
            self.handler = handler
        }
    }

    private let paths: [String]
    private let sinceWhen: FSEventStreamEventId
    private let callbackBox: CallbackBox
    private let queue = DispatchQueue(label: "com.local.nexteverything.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?

    public init(
        paths: [String],
        sinceWhen: FSEventStreamEventId = FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
        handler: @escaping @Sendable ([FileSystemEvent]) -> Void
    ) {
        self.paths = RootSet.minimal(paths)
        self.sinceWhen = sinceWhen
        callbackBox = CallbackBox(handler: handler)
    }

    public static var currentEventID: FSEventStreamEventId {
        FSEventsGetCurrentEventId()
    }

    public func start() throws {
        guard !paths.isEmpty else { throw FileSystemWatcherError.noPaths }
        stop()

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(callbackBox).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, eventCount, rawPaths, flags, eventIDs in
            guard let info else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
            let pathsPointer = rawPaths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            var events: [FileSystemEvent] = []
            events.reserveCapacity(eventCount)
            for index in 0..<eventCount {
                events.append(
                    FileSystemEvent(
                        path: String(cString: pathsPointer[index]),
                        flags: flags[index],
                        eventID: eventIDs[index]
                    )
                )
            }
            if !events.isEmpty {
                box.handler(events)
            }
        }
        let createFlags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagWatchRoot |
            kFSEventStreamCreateFlagNoDefer
        )

        guard let newStream = FSEventStreamCreate(
            nil,
            callback,
            &context,
            paths as CFArray,
            sinceWhen,
            0.35,
            createFlags
        ) else {
            throw FileSystemWatcherError.streamCreationFailed
        }

        stream = newStream
        FSEventStreamSetDispatchQueue(newStream, queue)
        guard FSEventStreamStart(newStream) else {
            FSEventStreamInvalidate(newStream)
            FSEventStreamRelease(newStream)
            stream = nil
            throw FileSystemWatcherError.streamStartFailed
        }
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        stop()
    }
}

# Idea

## Rough Idea

Upgrade NextEveryThing to 1.0.5 so separately indexed directories can be searched as parallel partitions, every meaningful query can be retained as a temporary result page, and the UI reports search progress plus an estimated remaining time.

## Initial Goal

Make multi-root searches feel faster and observable without turning the app into a high-memory search service. Results should still appear progressively, old query results should be easy to revisit during the current app session, and users should understand that selecting independent sibling directories enables parallel partition search.

## Known Constraints

- Keep the native macOS SwiftUI application and the existing SQLite index format unless a schema change is genuinely required.
- Preserve wildcard and `regex:` behavior, progressive first results, FSEvents updates, persistent indexing queue, login launch, and portable DMG distribution.
- Limit actual SQLite query concurrency and connection cache sizes so indexing plus search does not consume excessive memory.
- Search history is temporary session state, not a new permanent database and not restored after relaunch.
- Continue to avoid reading file contents, networking, third-party dependencies, or background helper services.
- Version and package name must become NextEveryThing 1.0.5.

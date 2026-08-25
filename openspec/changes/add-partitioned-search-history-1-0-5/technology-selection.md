# Technology Selection

## Decision Summary

- Frontend: existing SwiftUI/AppKit macOS 13+ application.
- Backend: none; all work remains in-process and local.
- Database: existing single SQLite WAL file and schema v4; no schema v5 migration.
- Concurrency: Swift structured concurrency plus a bounded pool of at most three `SQLiteIndexStore` read-only actors.
- History: bounded `@MainActor` in-memory value models only.
- Tests: existing Swift core tests, compatible local XCTest runner, focused coordinator/history unit tests, synthetic timing probes and debug/release builds.
- Deployment: existing ad-hoc signed arm64 `.app` in a portable DMG.

## Frontend

Keep SwiftUI and extend the main window with a collapsible history sidebar, a current/history page selector and compact progress details in the existing status area. This preserves native table actions, keyboard behavior and accessibility. No web view or third-party UI dependency is justified.

## Backend

No backend is needed. Query history contains local filesystem paths and must stay on-device. Structured concurrency inside `AppModel` is sufficient for bounded parallel orchestration.

## Database

Keep one SQLite file in WAL mode. Add optional exact-root predicates to existing SQL and create up to three read-only connections. The existing `(root_path, scan_generation)` index supplies a root prefix for fallback scans, while trigram FTS still narrows selective queries before the root predicate.

Configure read-only connections with `cache_size = -8192` and `mmap_size = 67108864`. Keep the writer cache unchanged because indexing throughput depends on it. Temporary history requires no table and therefore no schema migration.

## Testing

- Verify root predicates in literal, wildcard, safe-regex and fallback-regex modes.
- Add a deterministic partition coordinator model test for bounds, progressive merge, cancellation and ETA.
- Test history de-duplication, eviction, terminal state and total item limits without instantiating AppKit UI.
- Preserve all 1.0.4 index, queue, FTS, WAL and performance tests.
- Record query timing and reader/cache limits through inspectable APIs rather than relying only on UI observation.

## Build and Deployment

Continue Swift Package Manager debug/release builds and the existing app/DMG scripts. `Config/VERSION` remains the single version source and advances to 1.0.5.

## Architecture

1. `SQLiteIndexStore.searchPage` accepts an optional root filter and binds it into every SQL mode.
2. `SearchCoordinator` in `SwiftFindCore` owns value-only partition state, round scheduling math, progressive de-duplication, progress and ETA calculations. It does not own SQLite connections.
3. `AppModel` owns at most three reader actors, maps root tasks onto them, executes coordinator rounds with task groups and publishes each completed page on the main actor.
4. `SearchHistoryStore` is a small value/actor or main-actor model with an eight-entry/500-result bound and no persistence.
5. SwiftUI reads `displayedResults`, which resolves to live results or the selected immutable history snapshot.

## Rejected Options

- Physical SQLite database per root: rejected due migration, duplication, checkpoint, FSEvents and cleanup complexity.
- One reader per root: rejected because dozens of caches and mmap regions can cause excessive memory and I/O contention.
- Unlimited task groups: rejected because parallel full scans can make latency and memory worse.
- Persistent history table/UserDefaults: rejected because the request is temporary, path data is sensitive and storage would grow.
- Row-count preflight for exact progress: rejected because counting candidates can double expensive scans.
- SQLite progress-handler ETA: rejected because VM instruction counts do not provide a reliable total and callbacks would add complexity to every statement.

## Upgrade Path

If profiling later shows physical hot spots, add optional user-visible search scopes or a per-root timing panel first. A per-root database layout should only be reconsidered with a migration plan and measured evidence that bounded root-scoped WAL readers are insufficient. Configurable concurrency can be added after telemetry-free local benchmarks establish safe machine-size defaults.

# Technology Selection

## Decision Summary

Keep the native Swift/SwiftUI/AppKit application and its embedded SQLite index. Extend the existing FSEvents, actor-isolated SQLite store, and Swift concurrency pipeline. Add only Apple’s ServiceManagement framework for login launch. No network service or third-party dependency is introduced.

## Frontend

Continue using SwiftUI for the main and settings windows, with AppKit integration already used by the application lifecycle. Add a native checkbox and status copy to the existing settings view. Progressive results use the existing observable `AppModel`, so no new UI framework or state library is required.

## Backend

No separate backend is needed. `AppModel` remains the local orchestrator for scans, FSEvents, search tasks, and UI state. Swift structured concurrency provides cancellation and incremental MainActor publication.

## Database

Continue with SQLite through the existing C API wrapper and FTS5 trigram table. Add a rowid-keyset paging API alongside the existing ranked one-shot API. Keyset paging avoids `OFFSET` rescans and, unlike the ranked query, can return a small first page without globally sorting every match. Add a conflict-update predicate so unchanged rows do not cause writes.

The existing schema remains compatible; scan resume uses the current `root_state.scan_generation` and does not require a schema migration.

## Testing

Use Swift Testing/XCTest through `swift test`. Add deterministic temporary-database tests for generation resume, no-op upsert, excluded paths, keyset page continuity, duplicate prevention, and cancellation. Retain the real FSEvents integration coverage where available. Run release-build tests and the existing optional benchmark harness for the agreed page latency targets.

## Build and Deployment

Use Swift Package Manager and the existing `scripts/build_dmg.sh` packaging flow. Link the system `ServiceManagement` framework on macOS 13+. Preserve ad-hoc/local app signing used by the project so `SMAppService.mainApp` can operate when the app is installed. Produce `dist/NextEveryThing-1.0.3.dmg`.

## Architecture

The application remains a single native process:

1. `RootPreferences` selects roots.
2. `FileSystemWatcher` observes changes from a state-appropriate checkpoint.
3. `EventCoalescer` removes database feedback events and plans incremental or full reconciliation.
4. `FileScanner` emits bounded 32,768-item batches.
5. `SQLiteIndexStore` resumes generations, skips unchanged writes, and exposes paged searches.
6. `AppModel` publishes the first search page immediately, appends later pages, and coordinates login launch through `SMAppService`.

## Rejected Options

- A persistent breadth-first directory queue is deferred because it requires a larger schema and recovery redesign; generation reuse plus no-op writes addresses the observed restart cost with lower release risk.
- Spotlight/Metadata Query is not used because the product requires its own predictable index and filename matching behavior.
- A daemon or privileged helper is not used because it complicates installation, permissions, and signing without solving the current event-loop defect.
- `OFFSET` pagination is rejected because later pages repeatedly scan preceding matches.
- Returning the existing globally ranked 500-row result before publishing is rejected because it delays all visible feedback.
- A third-party login-item helper is rejected because `SMAppService` is native on the minimum supported macOS version.

## Upgrade Path

If scanning still misses the one-minute target on very large roots, add a persisted directory-work queue and filesystem identity metadata in a future schema version. If result ordering must combine progressive display with strict relevance, introduce a two-stage candidate cache or asynchronous re-ranking while preserving immediate first-page delivery. A signed/notarized universal build can later add Intel support and distribution hardening without changing the index architecture.

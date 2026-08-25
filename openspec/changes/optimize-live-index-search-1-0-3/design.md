# Design

## Architecture

The release keeps the current single-process native architecture. Startup first opens and prepares the index, computes which roots require replacement, then chooses the watcher checkpoint. Ready roots replay the persisted FSEvent ID; any unready root makes startup use the current event ID because the full scan is the reconciliation baseline.

Full scans use the existing bounded batch pipeline but reuse an incomplete generation. Upserts include a conflict predicate so revisiting already completed paths is cheap. The active database directory is a shared exclusion supplied to both scanner and event coalescer.

Search adds a fast, unordered-by-global-rank paging path based on ascending SQLite rowid. `AppModel` publishes a 40-row page, yields to the UI, and appends 100-row pages. A monotonically increasing search generation and SQLite interrupt prevent stale publication.

## Module Boundaries

- `Sources/SwiftFindCore/SQLiteIndexStore.swift`: generation resume, no-op upserts, `SearchPage`, keyset SQL, cancellation.
- `Sources/SwiftFindCore/FileScanner.swift`: 32,768 default batches and excluded-subtree traversal.
- `Sources/SwiftFindCore/EventCoalescer.swift`: excluded-event filtering before critical/full-scan planning.
- `Sources/NextEveryThing/AppModel.swift`: startup ordering, scan de-duplication/follow-up, exclusions, paged result publication, status priority, and login-item state.
- `Sources/NextEveryThing/SettingsView.swift`: login-launch checkbox and approval/error status.
- `Package.swift`: ServiceManagement system framework link.
- `Tests/SwiftFindCoreTests`: deterministic storage, scanner, event, and page coverage.
- `Config/VERSION`, plist/build resources, README: release metadata.

## Data Flow

### Startup and scanning

1. Resolve the SQLite database URL and derive its standardized parent-directory exclusion.
2. Prepare the search index, prune removed roots, and read replacement states.
3. Choose current FSEvent ID for a replacement startup or the persisted ID for a ready startup, then begin watching.
4. For each unready root, call `beginReplacement(resumeIfIncomplete: true)` and scan batches.
5. `INSERT ... ON CONFLICT DO UPDATE ... WHERE` changes only differing rows.
6. Finish the generation, remove older rows, prepare FTS, and mark the root ready.
7. Coalesced later events update/delete only affected paths and persist the handled event ID.

### Critical event during scan

1. If the root is idle, start one automatic reconciliation scan.
2. If it is active, record a follow-up request and checkpoint candidate instead of cancelling.
3. After the active task completes, run at most one fresh follow-up scan and persist the candidate only after success.

### Progressive search

1. Debounce input for 50 ms and increment the AppModel search generation.
2. Execute `searchPage(query, afterRowID: nil, limit: 40)`.
3. Publish matching rows immediately after confirming the generation/query is current.
4. Request further 100-row pages using the last returned rowid, append unique rows, and stop at 500 or `hasMore == false`.
5. Cancelling the task triggers `sqlite3_interrupt`; generation guards discard any late result.

### Login launch

Settings reads `SMAppService.mainApp.status`. On the first launch from an app bundle, a one-time preference guards an attempt to call `register()`. Toggling off calls asynchronous unregister. Status is refreshed after either operation and maps approval/error states to user-facing text.

## Key Decisions

- Rowid order is deliberately used for progressive pages; strict global relevance remains available through the existing one-shot `search` compatibility API.
- Exclusions compare standardized paths and treat descendants as excluded.
- Resume behavior is opt-in at the store call site so manual rebuilding keeps its existing fresh-generation semantics.
- The scan task registry is authoritative for de-duplication; automatic calls never cancel an entry already present.
- Search status takes precedence whenever trimmed query text is non-empty.
- Login registration only runs from an `.app` bundle to avoid changing developer login items during `swift run` or tests.

## Risks and Mitigations

- **Rowid order is less relevance-ranked:** first-visible latency is the explicit priority; the old ranked API remains for compatibility and later re-ranking is an upgrade path.
- **An event occurs while its subtree has already been scanned:** critical events schedule one post-scan reconciliation rather than prematurely saving the checkpoint.
- **Resuming revisits early directories:** unchanged conflict rows become no-ops, bounding the cost without a risky queue-schema migration.
- **SQLite cancellation affects the connection:** the store serializes actor access and resets interrupt state when the next statement begins.
- **Login registration requires signing/system approval:** only installed app launches attempt registration and settings surfaces `requiresApproval` and errors.
- **Large batch memory:** at most three 32,768-item batches remain in flight; tests watch correctness and release benchmarks check throughput.

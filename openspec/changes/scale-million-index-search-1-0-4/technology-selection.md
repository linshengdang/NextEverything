# Technology Selection

## Decision Summary

Keep SwiftUI/AppKit, Swift concurrency, FSEvents and embedded SQLite. Scale the existing design with two WAL connections, FTS readiness management, an additive schema-v4 directory queue, and bounded native directory workers. Add no external service or dependency.

## Frontend

Retain the existing SwiftUI result table and status bar. No new framework is required. AppModel will continue publishing progressive pages but source them from a dedicated search-store actor. Status copy distinguishes search-index preparation from directory restoration.

## Backend

There is no server. The local control plane remains AppModel. `FileScanner` gains a queue-driven scan mode with generic claim/complete closures; `SQLiteIndexStore` owns persistent queue state and the single write connection.

## Database

SQLite remains appropriate for one million rows. Use:

- one write `SQLiteIndexStore` connection;
- one independent search `SQLiteIndexStore` connection for disk databases;
- WAL snapshot isolation;
- the existing `path` primary key and FTS5 detail-none trigram table;
- one targeted `(root_path, scan_generation)` index;
- schema-v4 `scan_queue` keyed by root, generation and directory.

Do not add ordinary normalized-name/path indexes because leading-wildcard substring search cannot use them. Do not partition by root because cross-root search and atomic lifecycle management would become more complex without addressing the measured bottlenecks.

## Testing

Retain XCTest sources and the local compatibility runner used when Command Line Tools lacks XCTest. Add temporary-database tests for schema migration, queue state/resume, range deletion boundaries/query plan, early FTS preparation, separate-connection WAL reads, regex prefilter correctness, cancellation and 100k/optional-million performance.

## Build and Deployment

Use SwiftPM and existing app/DMG scripts. The schema migration is additive and runs only when the user launches the replacement app. Package an ad-hoc signed arm64 `NextEveryThing-1.0.4.dmg` without launching or installing it during development.

## Architecture

1. Startup opens a writer and, for file-backed storage, a second search connection.
2. Schema v4 creates queue and cleanup indexes without rewriting items.
3. Startup evaluates root state and FTS threshold; writer rebuilds if necessary, then search connection reloads readiness.
4. Replacement initializes or resumes the directory queue.
5. Four workers claim directories, list direct children, batch-upsert items, and complete/enqueue queue state.
6. UI search pages execute on the search actor concurrently with writer activity.
7. FSEvents continue using the writer, with subtree removal mapped to primary-key ranges.
8. Safe regex literals select FTS candidates; the full regex remains the final predicate.

## Rejected Options

- Multiple per-root databases: rejected because merging, deduplication, migration and live events become harder.
- Many B-tree indexes: rejected because they do not optimize `%substring%` and slow million-row writes.
- Keeping FTS disabled until every root finishes: rejected because it causes measured multi-second searches during long scans.
- Persisting a recursive enumerator cursor: rejected because Foundation does not expose a stable resumable cursor.
- Unbounded task-per-directory concurrency: rejected due memory, file-descriptor and SQLite contention risk.
- Automatic VACUUM: rejected because it can block a gigabyte database for a long time.

## Upgrade Path

If four workers are I/O-bound, dynamically tune worker count using observed latency rather than exceeding eight. If regex workloads dominate, introduce a dedicated regex-literal parser or optional n-gram candidate cache. If indexes exceed several million paths, consider root partitioning only after measuring WAL/checkpoint and cross-root query costs.

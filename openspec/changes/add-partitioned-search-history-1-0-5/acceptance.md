# Acceptance Criteria

## Automated Tests

1. Root-scoped wildcard and literal pages never return rows from another root and preserve stable keyset pagination.
2. Root-scoped safe-regex FTS and unsafe-regex fallback return the same matches as global results filtered by root.
3. The partition engine runs no more than three supplied fetch operations concurrently and demonstrates overlap with deterministic delayed test closures.
4. A fast partition update is published before a slower sibling completes.
5. Initial pages use 40, continuation pages use no more than 100, duplicate paths are removed and merged results stop at 500.
6. Cancelling the parent search cancels all outstanding partition fetches and a subsequent search remains usable.
7. Progress never exceeds its bounds, counts page/root completions, reports elapsed time and emits ETA only after a timing sample.
8. History records completed, zero-result, cancelled-partial and failed executed queries; invalid/non-started queries are omitted by AppModel behavior.
9. Repeating a normalized query replaces its previous history entry, the ninth distinct entry evicts the oldest, and every snapshot is capped at 500 results.
10. Selecting/removing/clearing history does not change live results or query text in model-level tests where practical.
11. Disk initialization creates at most three reader stores; their declared cache targets total no more than 24 MiB and in-memory fallback uses one store.
12. Existing 1.0.4 search, regex, queue, WAL, 100k and optional-million tests remain correct.
13. Debug/release builds pass and version documentation/package metadata report 1.0.5.

## Manual UI Checks

1. Configure at least Workspace and Downloads as sibling roots, search a broad term and verify progress identifies multiple partitions and results appear before all finish.
2. Verify elapsed time changes while a slow regex runs and ETA appears only after measurable work completes.
3. Run several searches, open the history sidebar and switch among snapshots without changing the search field or causing a busy indicator.
4. Delete one history item, clear all, and confirm current live results remain.
5. Run more than eight distinct searches and verify only the newest eight remain.
6. Observe Activity Monitor during multi-root search and verify memory remains stable across repeated searches rather than growing with unbounded history/connections.
7. Confirm file actions operate on a selected historical result.

## Completion Criteria

- All OpenSpec artifacts and tasks are complete and strict validation passes.
- Root SQL, partition coordinator, history buffer, progress/ETA and SwiftUI controls match the spec.
- Non-optional tests pass; bounded concurrency and history limits have direct automated coverage.
- Debug/release builds succeed without warnings.
- `NextEveryThing-1.0.5.dmg` mounts read-only, contains the signed app and Applications link, and its size/SHA-256 are recorded.
- Development does not launch the new build or modify/stop the installed app/live index database.

## Verification Results (2026-08-24)

- 64 non-optional regression tests passed; the two opt-in environment benchmarks were skipped by the normal runner.
- The opt-in 1,000,000-row benchmark was run separately and passed: 34.712 s index build and 0.497 ms warm trigram query.
- Direct tests confirmed no more than three overlapping partition fetches, progressive fast-partition publication, cancellation recovery, 40/100 paging, 500-result cap, progress bounds and ETA emission.
- Direct tests confirmed exact-root literal/wildcard/safe-regex/fallback-regex results, rowid-ordered root paging without a temporary sort, and a three-reader SQLite page-cache target of at most 24 MiB.
- Direct history tests confirmed eight-entry eviction, 500-result snapshots, normalized replacement, completed/cancelled/failed and zero/partial result records.
- Debug and release builds completed without compiler warnings. OpenSpec strict validation reported zero errors and zero warnings.
- `NextEveryThing-1.0.5.dmg` is 2,057,761 bytes; SHA-256 is `31af39f651bbea45e3b0dca3b103db67096e2f861ae2bc44d58d59af72eea254`.
- The DMG mounted read-only and contained the ad-hoc signed arm64 app, `/Applications` link and bundle short/build versions `1.0.5`.
- Manual UI scenarios were reviewed against the implementation but the newly built app was intentionally not launched, so the installed application and live index database were not touched.

# Acceptance Criteria

## Automated Tests

1. Starting replacement for a `scanning` root with resume enabled returns its existing generation; an explicit fresh replacement returns a greater generation.
2. Upserting an identical item twice in the same generation produces zero SQLite row changes on the second upsert.
3. `FileScanner` omits an excluded directory and all descendants while continuing with sibling paths.
4. `EventCoalescer` ignores normal and critical events inside excluded paths without hiding valid sibling events.
5. Existing create/delete/rename event plans and the real FSEvents integration tests continue to pass.
6. A broad query returns a first keyset page of at most 40 rows, followed by stable non-overlapping pages until exhaustion.
7. Literal, glob, and regex keyset pages preserve matching semantics.
8. Cancellation interrupts an active paged SQLite query, and a newer query can execute immediately afterward.
9. On a 100,000-row benchmark fixture, the first 40-row broad page completes under 100 ms and a selective trigram page under 20 ms when optional performance tests are enabled.
10. All pre-existing tests pass under `swift test` and release configuration.

## Manual UI Checks

1. Install and launch `NextEveryThing.app`; verify it reports version 1.0.3.
2. Start with an interrupted Home index and confirm the indexed count continues upward without repeatedly resetting or continuously showing a restarted `danglinsheng` scan.
3. During indexing, create, rename, and delete a test file under a selected root; verify search updates without pressing “重新索引”.
4. Search with a broad glob or regex and confirm initial results appear before the total stops increasing.
5. Change the query rapidly and confirm results from the prior query do not appear in the new list.
6. Search while indexing and confirm the result count remains the primary status instead of being overwritten by scan progress.
7. Toggle “登录时自动启动” in settings and verify the displayed macOS login-item state updates; check the approval message when macOS requires it.
8. Confirm the SQLite database, WAL, and SHM paths are never returned by search.

## Completion Criteria

- OpenSpec implementation tasks are all checked.
- Version files and app metadata consistently report 1.0.3.
- Automated correctness tests pass; benchmark results are recorded separately from correctness tests.
- A release app is packaged as `dist/NextEveryThing-1.0.3.dmg` and its SHA-256 is reported.
- The currently running installed process and its live user database are not stopped, deleted, migrated in place, or mutated by the development workflow.

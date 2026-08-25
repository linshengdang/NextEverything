# Acceptance Criteria

## Automated Tests

1. Opening a v3 database upgrades to schema v4 without losing items, roots, FTS metadata or event checkpoint.
2. A replacement that starts from an empty database may defer FTS, then `prepareSearchIndexIfNeeded(minimumItemCount:)` builds exactly once after the threshold.
3. An incomplete disk database above the threshold prepares FTS and a separate read-only store sees trigram readiness after reload.
4. A separate search connection returns a committed result while another WAL connection holds an uncommitted write transaction.
5. Subtree removal deletes the exact path and descendants but preserves lexical siblings; `EXPLAIN QUERY PLAN` does not contain a full items scan for the range predicate.
6. Queue preparation inserts the root, claims pending work once, atomically enqueues children/completes parent, resets processing on resume, and never reclaims done work.
7. Stale queue generations cannot complete current work and successful replacement removes its queue entries.
8. Queue scanner indexes nested/hidden files, skips package and symlink descendants, excludes the database directory, uses no more than four workers, and terminates when pending/processing reach zero.
9. Cancelling a queue scan leaves processing work recoverable in the next run.
10. `regex:^report.*\.pdf$` uses an FTS candidate expression and returns exactly the same matches as the full regex scan.
11. Regex containing unsafe branches/classes bypasses prefiltering and remains correct/cancellable.
12. Existing literal, glob, ranking, progressive page and cancellation tests continue to pass.
13. The complete non-optional test suite passes; optional million/current-Mac benchmarks remain explicitly gated.

## Manual UI Checks

1. On the current migrated database, launch 1.0.4 and verify “正在构建快速查询索引” appears before scan resume when FTS is disabled.
2. While Home indexing continues, enter `*.pdf`, a rare three-character term, and a nonexistent long term; verify first-page feedback remains responsive.
3. Create/delete/rename a directory tree during scanning and verify search remains usable while calibration runs.
4. Quit during a large scan, relaunch, and verify the status reports restored queue progress rather than restarting from Home.
5. Verify regex results for `regex:^report.*\.pdf$` and a class-heavy fallback expression.
6. Confirm settings/login launch and previous 1.0.3 behavior are unchanged.

## Completion Criteria

- OpenSpec strict validation passes and all tasks are checked.
- Config, app plist and DMG report 1.0.4.
- Debug/release builds and all non-optional tests pass.
- Performance output records first-page FTS, range deletion and WAL concurrent-read timings.
- `dist/NextEveryThing-1.0.4.dmg` mounts, contains the signed app and Applications link, and has a reported SHA-256.
- Development never launches the new app or mutates/stops the currently installed process or live database.

## Verification Record — 2026-08-21

- Strict OpenSpec validation: passed.
- Release and debug builds: passed without warnings.
- Non-optional compatible test run: 55 passed, 0 failed; two optional benchmarks remained gated.
- 100k release-equivalent run: write 1.040 s; broad first page 0.170 ms; selective first page 0.099 ms; warm query 0.187 ms.
- Optional synthetic million run: rows plus threshold FTS 42.670 s; total 42.793 s; warm query 1.054 ms.
- WAL committed-snapshot read while another connection held an uncommitted transaction: 0.097 ms.
- Indexed subtree range delete: 0.182 ms; query plan contained no full items scan.
- Optional real `~/workspace` cold run: 1,326,839 items in 189.861 s. This records that the synthetic-million target passes while a real full-disk one-minute guarantee is not physically met on the current directory shape.
- `NextEveryThing-1.0.4.dmg`: 1,939,402 bytes; SHA-256 `4aa294d223120a8cd0676ae670a9b7d8c21ad3c4ad32b652798f4ca11c2f2c8f`.
- DMG mounted read-only and contained the ad-hoc signed arm64 app plus `/Applications` link; bundle short/build versions were both 1.0.4.
- The new app was not launched. Manual UI upgrade checks remain for the user's first launch so the installed process and live database stay untouched during development.

# Tasks

## 1. Planning Review

- [x] 1.1 Review idea, discovery, requirements, technology choice, spec, design, and acceptance against the measured 1.16M-row baseline.

## 2. SQLite Search Index

- [x] 2.1 Add safe FTS5 query-expression generation to `SearchQuery`.
- [x] 2.2 Migrate SQLite schema v1→v2 with generation columns, FTS5 trigram external-content table, sync triggers, and tuned pragmas.
- [x] 2.3 Add resumable `prepareSearchIndex` state without deleting existing items.
- [x] 2.4 Route ≥3-character searches through FTS candidates, retain LIKE/ranking semantics and short-query fallback.
- [x] 2.5 Make SQLite searches interruptible when the calling task is cancelled.

## 3. Faster Index Maintenance

- [x] 3.1 Implement root generation begin/batch/finish reconciliation without delete-first behavior.
- [x] 3.2 Optimize scanner item construction and raise the default transaction batch to 4096.
- [x] 3.3 Carry FSEvent IDs, persist/resume checkpoint, and reserve full-root scans for unreliable stream flags.
- [x] 3.4 Update AppModel startup to prepare FTS, reuse ready roots, pass scan generations, shorten debounce, and advance event checkpoints.

## 4. Tests and Performance

- [x] 4.1 Add SearchQuery FTS expression tests including special characters and short terms.
- [x] 4.2 Add schema migration, FTS readiness/semantic, event ID and generation reconciliation tests.
- [x] 4.3 Add cancellation coverage and prove the connection remains usable.
- [x] 4.4 Run 100k/1m performance baselines and record query/build timings.
- [x] 4.5 Run all existing tests and fix regressions.

## 5. Review and Distribution

- [x] 5.1 Validate OpenSpec schema/status and review behavior against spec/design/acceptance.
- [x] 5.2 Build release `.app`, verify arm64/codesign, generate the updated DMG, mount-check it, and calculate SHA-256.
- [x] 5.3 Update README performance/upgrade notes and document the one-time FTS build plus <3-character fallback.

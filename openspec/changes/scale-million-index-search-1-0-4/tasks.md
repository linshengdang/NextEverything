# Tasks

## 1. Planning Review

- [x] 1.1 Review all discovery-driven artifacts and strict delta spec.

## 2. SQLite Scale Foundation

- [x] 2.1 Add schema v4 queue tables and root-generation cleanup index with migration coverage.
- [x] 2.2 Add read-only store initialization and readiness reload for a separate search connection.
- [x] 2.3 Add threshold-based FTS preparation while preserving valid active FTS.
- [x] 2.4 Replace subtree LIKE deletion with exact plus primary-key range and lightweight post-scan optimization.

## 3. Persistent Parallel Scanning

- [x] 3.1 Implement queue prepare/claim/complete/resume/cleanup APIs with generation guards.
- [x] 3.2 Implement direct-directory scanner mode with package, symlink and exclusion behavior.
- [x] 3.3 Add bounded four-worker orchestration, progress aggregation, missing-directory cleanup and cancellation recovery.
- [x] 3.4 Route AppModel replacement scans through the persistent queue and synchronize FTS readiness.

## 4. Concurrent and Faster Search

- [x] 4.1 Route AppModel pages to an independent disk search connection with safe fallback.
- [x] 4.2 Add conservative regex literal/trigram candidate extraction.
- [x] 4.3 Apply regex FTS candidates to one-shot and paged SQL without changing results.
- [x] 4.4 Preserve progressive paging, cancellation isolation, de-duplication and search-priority UI state.

## 5. Release and Tests

- [x] 5.1 Update version/documentation to NextEveryThing 1.0.4.
- [x] 5.2 Add schema, queue, range, threshold, WAL dual-connection and regex tests.
- [x] 5.3 Run the complete non-optional suite and record 100k/optional-million performance.
- [x] 5.4 Build debug/release targets and fix warnings/regressions.

## 6. Verification and Packaging

- [x] 6.1 Validate OpenSpec strictly and review every acceptance criterion.
- [x] 6.2 Build, mount and inspect `NextEveryThing-1.0.4.dmg` without launching it.
- [x] 6.3 Record package size/SHA-256 and complete the checklist.

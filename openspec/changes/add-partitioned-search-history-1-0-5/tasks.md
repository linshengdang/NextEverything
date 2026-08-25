# Tasks

## 1. Planning Review

- [x] 1.1 Review all discovery-driven artifacts and validate the change before implementation.

## 2. Root-Scoped Search Foundation

- [x] 2.1 Add optional exact-root filters to wildcard, literal, safe-regex and fallback-regex one-shot/page SQL.
- [x] 2.2 Reduce read-only SQLite cache/mmap budgets and expose inspectable connection budget data.
- [x] 2.3 Add root-filter correctness, pagination and cache-budget tests.

## 3. Bounded Partition Coordinator

- [x] 3.1 Add partition progress/update/outcome value models and round-based search engine.
- [x] 3.2 Enforce three-task concurrency, 40/100 paging, progressive updates, de-duplication and 500-result cap.
- [x] 3.3 Add elapsed/ETA calculation and cancellation behavior.
- [x] 3.4 Add deterministic overlap, bounds, progressive-order, ETA and cancellation tests.

## 4. Temporary Search History

- [x] 4.1 Add bounded history entry/buffer models with state, timing, normalized replacement and eviction.
- [x] 4.2 Add history limit, duplicate, zero/partial/error and memory-count tests.
- [x] 4.3 Integrate execution lifecycle, archiving, selection and displayed results into AppModel.

## 5. App Integration and UI

- [x] 5.1 Replace the single search reader with a best-effort pool of at most three readers and readiness synchronization.
- [x] 5.2 Route live searches through the partition engine and publish progressive progress/ETA safely by generation.
- [x] 5.3 Add the collapsible history sidebar, history page header and management actions.
- [x] 5.4 Update result actions/status bar/settings guidance for live and historical pages.

## 6. Release and Verification

- [x] 6.1 Update version/documentation to NextEveryThing 1.0.5.
- [x] 6.2 Run all non-optional tests plus bounded-concurrency/performance/memory diagnostics.
- [x] 6.3 Build debug/release and resolve warnings or regressions.
- [x] 6.4 Strictly validate OpenSpec and review every acceptance criterion.
- [x] 6.5 Build, mount and inspect `NextEveryThing-1.0.5.dmg` without launching it.
- [x] 6.6 Record package size/SHA-256 and complete the checklist.

# Design

## Architecture

The writer remains one `SQLiteIndexStore` actor. Disk-backed searches use a pool of one to three independent read-only `SQLiteIndexStore` actors. `PartitionSearchEngine` in SwiftFindCore schedules root-scoped page fetches through numbered reader slots, merges results and emits value-only updates. `AppModel` binds slots to reader actors, guards generations and owns a bounded `SearchHistoryBuffer`. SwiftUI switches between live and immutable historical result pages.

## Module Boundaries

- `SQLiteIndexStore.swift`
  - Add optional `rootPath` to one-shot/page APIs and all wildcard/regex SQL builders.
  - Add a narrow `root_path` index so root-scoped rowid keyset pages avoid temporary sorting.
  - Normalize/bind root once per operation.
  - Lower read-only cache/mmap pragmas and expose cache-budget diagnostics.
- `PartitionSearchEngine.swift` (new)
  - Value types: `PartitionSearchProgress`, `PartitionSearchUpdate`, `PartitionSearchOutcome`.
  - Execute page rounds with a throwing task group and at most `maximumConcurrency` live child fetches.
  - Allocate a reader slot only to one child at a time.
  - Merge/de-duplicate, cap results, track cursors/hasMore, timings, root/page counts and ETA.
- `SearchHistory.swift` (new)
  - `SearchHistoryState`, `SearchHistoryEntry`, `SearchHistoryBuffer`.
  - Normalize keys, replace duplicates, cap each snapshot and evict oldest entries.
- `AppModel.swift`
  - Replace one search store with a bounded `[SQLiteIndexStore]` pool.
  - Route search through `PartitionSearchEngine` and publish updates only for the active generation/query.
  - Run a lightweight elapsed-time ticker while SQL is active.
  - Archive executed searches on completion, failure or supersession.
  - Expose selected history, displayed results and history actions.
- `SearchHistorySidebar.swift` (new), `ContentView.swift`, `SearchResultsView.swift`
  - Collapsible sidebar, current page, snapshot rows, state/count/time labels and removal controls.
  - Show compact progress details and ETA; render table from `displayedResults`.
- `SettingsView.swift`
  - Explain disjoint sibling-root parallelism and parent consolidation.

## Data Flow

1. Query text changes cancel the previous engine/ticker and increment the generation.
2. After debounce and validation, AppModel marks the query as executed and starts the progress ticker.
3. The engine creates one state per normalized configured root.
4. For each round it schedules at most three roots. Each child calls its assigned reader actor with root, cursor and page limit.
5. A response returns its slot, root index, page and measured seconds. The engine immediately merges unique paths and emits progress/results, then reuses the free slot for another pending root.
6. Continuation rounds operate only on roots with `hasMore`, stopping when none remain or 500 unique results are retained.
7. AppModel accepts updates only if generation and parsed query still match, then updates live results/progress.
8. Terminal state produces one bounded history snapshot. Selecting it changes only `selectedHistoryID`; no SQL is run and active results stay resident.

## Key Decisions

- Reader slots are explicit and bounded in the engine, not merely serialized accidentally by actor reuse.
- One task group exists per page round, so no root can run far ahead and monopolize the global result cap.
- Initial/continuation limits remain 40/100 for fast first paint and bounded transient arrays.
- Results publish on each child completion, even though the next continuation round begins after the current round drains.
- ETA is approximate: average completed page duration multiplied by estimated waves of unfinished partitions. It is hidden with zero samples and cleared at terminal state.
- History is value-based and session-only. Eight times 500 snapshots plus 500 active values is the hard item-count bound.
- Root partitions remain disjoint through `RootSet.minimal`; nested roots are not duplicated.
- Reader creation is best-effort. Fewer readers reduce concurrency but never disable search.

## Risks and Mitigations

- Concurrent broad scans can compete for SSD/cache: cap at three readers, use 8 MiB caches, schedule rounds and retain only 500 results.
- FTS root filtering may still inspect candidates from other roots: selective FTS remains fast; fallback scans benefit from the root-leading composite index. Physical sharding remains unnecessary until profiling proves otherwise.
- ETA may jump for uneven roots: label it approximate, use completed samples only and never claim row-level precision.
- Search history may retain long path strings: cap entries/results, replace duplicates and provide clear/remove actions.
- Query changes can race old updates: retain generation/query guards and operation-specific SQLite interruption.
- One failed partition could leave partial UI: cancel siblings, retain partial results as a failed history snapshot and show the error.
- Historical result paths may later disappear: reuse existing existence validation and removal behavior when the user opens/reveals them.

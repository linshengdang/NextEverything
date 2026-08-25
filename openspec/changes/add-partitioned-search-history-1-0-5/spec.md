# Spec

## Behavior Requirements

### Requirement: Root-scoped search pages
The index store shall support exact `root_path` filtering for literal, wildcard and regex page queries while preserving existing global-query overloads.

#### Scenario: Search one independent root
- **WHEN** the same name exists under two configured roots and one root is supplied to `searchPage`
- **THEN** every returned item belongs to exactly that root and keyset pagination remains stable

#### Scenario: FTS and fallback modes
- **WHEN** a root-scoped query uses trigram FTS, short LIKE fallback, safe regex candidates or unsafe regex fallback
- **THEN** the root predicate is applied before final result publication and match results equal a sequential root-filtered reference

### Requirement: Bounded parallel partition search
The application shall query configured roots as independent partitions through at most three read-only SQLite actors.

#### Scenario: Multiple roots
- **WHEN** a valid query runs with two or more roots
- **THEN** root page operations overlap up to the reader-pool limit, results publish as each page finishes, paths are de-duplicated and at most 500 results are retained

#### Scenario: Single root
- **WHEN** only one root is configured
- **THEN** one query stream runs with unchanged correctness and no artificial extra partition work

#### Scenario: More roots than readers
- **WHEN** more than three roots are configured
- **THEN** logical tasks share the three actors and effective SQLite statement concurrency never exceeds three

### Requirement: Progressive page rounds
Search shall request 40 items for initial root pages and at most 100 for continuation pages.

#### Scenario: One root returns first
- **WHEN** one root completes before other roots
- **THEN** its unique results appear immediately without waiting for the slowest partition

#### Scenario: Global result cap
- **WHEN** merged results reach 500
- **THEN** outstanding partition work is cancelled and no additional results are retained

### Requirement: Query progress and ETA
The UI shall display observable progress derived from completed partitions/pages and measured durations.

#### Scenario: Search starts
- **WHEN** SQLite work begins
- **THEN** progress shows zero completed partitions out of the configured total, elapsed time starts, and ETA is initially absent

#### Scenario: Units complete
- **WHEN** one or more page/partition units complete
- **THEN** page count, partition count, unique matches and elapsed time update, and a non-negative approximate ETA is shown when calculable

#### Scenario: Search ends
- **WHEN** search completes, fails or is superseded
- **THEN** timer work stops and the final duration/state is retained without stale progress overwriting a newer query

### Requirement: Temporary result pages
The current app session shall retain the latest eight executed valid queries as in-memory history entries.

#### Scenario: Completed query
- **WHEN** a valid query that reached SQLite completes
- **THEN** one entry stores its text, timestamp, duration, terminal state and up to 500 displayed results

#### Scenario: Superseded query
- **WHEN** a running query with partial results is replaced by another input
- **THEN** its partial snapshot is stored once as cancelled, while debounce-cancelled input that never reached SQLite is omitted

#### Scenario: Duplicate query
- **WHEN** the same normalized query executes again
- **THEN** its prior entry is replaced and moved to the newest position rather than consuming another slot

#### Scenario: History limit
- **WHEN** a ninth distinct query is recorded
- **THEN** the oldest entry is evicted and the value-count bound remains at most 4,500 including active results

### Requirement: History page controls
History is a read-only view over captured values.

#### Scenario: Open history
- **WHEN** the user opens the history sidebar and selects an entry
- **THEN** its captured results display without changing the search field or issuing SQL

#### Scenario: Manage history
- **WHEN** the user removes one entry or clears all entries
- **THEN** those snapshots are released and the current live query/results remain unchanged

#### Scenario: Return to current
- **WHEN** the user chooses the current-search page
- **THEN** the active live results and progress reappear

### Requirement: Memory budget
Parallelism and retention shall have explicit upper bounds.

#### Scenario: Reader pool creation
- **WHEN** a disk database is opened
- **THEN** no more than three read-only stores are created, each targeting an 8 MiB page cache and 64 MiB mmap ceiling

#### Scenario: Long session
- **WHEN** many queries execute
- **THEN** history never exceeds eight entries or 4,000 snapshot items, active results never exceed 500, and no result history is written to SQLite or UserDefaults

### Requirement: Partition guidance
Settings shall communicate how to obtain parallel partitions without duplicate indexing.

#### Scenario: User reviews roots
- **WHEN** the settings window is visible
- **THEN** it explains that selecting sibling directories separately enables parallel queries, while a selected parent consolidates covered children

## Error Handling

- Invalid regex input remains a visible validation error and creates no history entry.
- Failure in one partition ends the active query as failed, cancels sibling work, preserves already published unique results in one failed history entry and exposes the localized error.
- Reader-pool creation failure falls back to the writer store or fewer readers without preventing search.
- History selection/removal tolerates entries evicted by the cap and returns to current results.
- ETA overflow, missing timing samples or a zero denominator yields no ETA instead of an invalid value.

# Requirement

## Product Goal

NextEveryThing 1.0.5 shall make searches across independently selected roots faster and easier to understand by running bounded partition queries in parallel, progressively merging results, reporting progress and ETA, and retaining recent query results as temporary pages without materially increasing memory use.

## Users

- A macOS user with hundreds of thousands or millions of indexed paths.
- A user who selects Workspace, Downloads, Documents and other sibling directories as independent index roots instead of one broad Home root.
- A user who repeatedly compares search results and wants to return to an earlier query without running it again.
- A user who values low idle/background resource use over unlimited parallelism or permanent history.

## Functional Requirements

1. Every valid search page API shall optionally accept one normalized root path and return only rows whose `root_path` exactly matches that partition.
2. Wildcard, literal and regex modes shall apply the same root predicate in FTS and fallback SQL without changing match correctness.
3. The application shall maintain no more than three independent disk read-only SQLite search stores; `:memory:` tests may safely reuse one store.
4. A multi-root query shall schedule one logical task per configured root while actual SQLite execution is bounded by the reader pool.
5. The first page shall request 40 rows per active partition. Continuation rounds shall request at most 100 rows per active partition and stop at 500 globally displayed unique paths.
6. Results shall publish after each completed partition page instead of waiting for the whole round.
7. Changing the query shall cancel all prior partition work without interrupting a newer operation on any connection.
8. Query progress shall expose total partitions, completed partitions, completed pages, unique match count, elapsed duration and optional ETA.
9. ETA shall use observed completed-unit timing, remain non-negative, and be omitted before enough timing data exists or after completion.
10. Every valid query that starts SQLite work shall produce/update one temporary history entry when it finishes or is superseded. Invalid or debounce-cancelled input shall not create entries.
11. Each history entry shall include query text, timestamp, snapshot results, duration and terminal state (`completed`, `cancelled`, `failed`).
12. The history UI shall allow opening an entry as a read-only result page, returning to current results, deleting one entry and clearing all history.
13. Selecting history shall not execute SQL or modify the search input.
14. The app shall retain at most eight history entries and at most 500 results per entry. Oldest entries shall be evicted automatically.
15. The settings UI shall explain that sibling roots are independent parallel partitions and that selecting a parent consolidates covered children.
16. The version source, bundle version and DMG shall report 1.0.5.

## Non-Functional Requirements

- Search correctness, FTS candidate safety, progressive display, event indexing and existing actions shall remain backward compatible.
- Effective SQLite query concurrency shall never exceed three.
- Each read-only store shall target no more than 8 MiB SQLite page cache and a 64 MiB mmap ceiling; the history/result layer shall hold no more than 4,500 `IndexedItem` values (500 active plus eight snapshots of 500).
- No new database table or schema migration shall be needed for temporary history.
- Progress updates shall be throttled to page/partition boundaries rather than per SQLite row.
- A multi-root slow-query benchmark shall demonstrate overlapping work and no worse correctness than sequential root-scoped queries.
- All non-optional tests, debug/release builds, strict OpenSpec validation and DMG inspection shall pass.

## Scope

In scope: root-scoped SQL, a bounded read pool, concurrent progressive coordinator, timing/progress model, session-only result pages, history controls, settings guidance, tests, documentation and packaging.

Out of scope: permanent history, per-root physical databases, nested duplicate indexing, unlimited concurrency, exact row-level progress, file-content search and cloud synchronization.

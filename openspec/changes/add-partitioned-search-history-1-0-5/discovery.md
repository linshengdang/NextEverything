# Discovery

## Inferred Requirements

- Treat each independently configured index root as a search partition and search more than one partition concurrently.
- Keep the current single SQLite index file, but use separate read-only WAL connections so partitions can execute at the same time without blocking indexing.
- Add root-scoped SQL to ensure each task scans only its assigned partition.
- Continue publishing the first page as soon as any partition returns, then merge and de-duplicate later pages.
- Show elapsed time, completed/total partitions, searched pages, current matches and an estimated remaining time while a query runs.
- Preserve completed or partially completed query results as temporary, selectable pages for the current application session.
- Bound query concurrency, SQLite cache sizes, active results and history snapshots to control memory.
- Explain in settings that independent sibling roots can be searched in parallel, while selecting their parent combines them into one root.

## Missing Decisions

- Whether history must survive relaunch.
- Whether cancelled, invalid and zero-result queries belong in history.
- Exact history count and per-entry result cap.
- Exact parallelism and read-cache budget.
- Whether ETA should represent database rows, pages or configured partitions.
- Whether nested roots should duplicate content or override a selected parent.
- Whether to create one physical SQLite database per root.

## Recommended Defaults

- Keep history in memory only and discard it on app exit; this matches “temporary page” and avoids privacy/storage growth.
- Retain the latest eight valid queries that actually begin SQL work. Store up to the existing 500 displayed results per entry. Save zero-result and cancelled partial queries with their terminal state; do not save invalid regexes or debounce-cancelled keystrokes that never queried SQLite.
- Keep a maximum of three independent read-only SQLite actors. Give each reader an 8 MiB SQLite page-cache target and a 64 MiB mmap ceiling; these are upper targets rather than permanently allocated resident memory.
- Interpret progress as completed root partitions and completed result pages. Compute ETA from a rolling average of observed partition/page durations, label it as an estimate, and omit it until at least one unit has completed.
- Keep configured roots disjoint through the existing parent/child consolidation rule. Users can deselect a broad parent and select Workspace, Downloads, Documents or other sibling entries separately to gain partition concurrency without duplicate records.
- Keep one shared SQLite WAL file. Multiple physical databases would complicate migration, cross-root de-duplication, FSEvents and backup while offering little benefit for selective FTS queries.
- Use root-scoped keyset pages in rounds: first 40 results per active partition, then up to 100 per continuation page, with a global 500-result cap.

## Must-Have

- Root-filtered wildcard and regex search pages with unchanged correctness.
- Up to three root-search subtasks using independent reader actors.
- Progressive merge, global de-duplication, cancellation isolation and 500-result cap.
- Observable progress and elapsed/estimated remaining time.
- In-memory history pages with select, return-to-current, remove and clear-all actions.
- Explicit limits for history and reader memory.
- Existing single-root behavior remains correct and does not create unnecessary concurrent work.
- Version 1.0.5, automated tests, OpenSpec validation and a verified portable DMG.

## Nice-to-Have

- Pinning history entries across relaunch.
- Per-root timing diagnostics in the UI.
- User-configurable concurrency and history limits.
- Drag-and-drop arbitrary directory selection beyond the existing catalog.

## Out of Scope

- A permanent query-history database.
- One SQLite database per directory.
- Duplicating a nested root while its parent is selected.
- Parallel full-table scans without a concurrency bound.
- File-content search, cloud synchronization, analytics or networking.
- A precise row-level ETA, which SQLite cannot provide cheaply for regex and LIKE scans.

## Questions for User

No blocking question is required. The defaults above directly match temporary history and low-memory intent, remain reversible, and preserve the existing index/database migration path.

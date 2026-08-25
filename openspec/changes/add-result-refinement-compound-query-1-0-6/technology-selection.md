# Technology Selection

## Decision Summary

Extend the existing native Swift/SwiftUI application and SwiftFindCore. Keep SQLite WAL/FTS5 for primary search, add a precompiled Foundation matcher for bounded in-memory refinement, and package with the existing SwiftPM/ad-hoc DMG pipeline.

## Frontend

Keep SwiftUI on macOS 13+. Refactor `SearchResultsView` to own a compact secondary filter bar and filtered-empty state. Reuse AppModel so live and historical pages share file actions and selection behavior.

## Backend

No backend or network service. `SearchQuery` remains the common parser. A new value matcher compiles glob/regex expressions once per secondary input and evaluates at most 500 `IndexedItem` values.

## Database

Keep one SQLite WAL file, schema v4, FTS5 and at most three read-only actors. Extend `rootsNeedingReplacement` with indexed point lookups for each configured root marker; no table scan, new table, migration or history persistence is required.

## Testing

Extend SearchQuery tests for connectors, compound glob and local matcher parity. Extend SQLite tests for stale-ready root detection. Retain all partition/history/query/queue/WAL tests and run the opt-in million-row benchmark separately.

## Build and Deployment

Keep SwiftPM, `Config/VERSION`, existing app script and compressed green DMG. Build debug/release, ad-hoc sign, mount read-only and verify the arm64 bundle without launching it.

## Architecture

- `SearchQuery`: remove standalone AND connectors before canonicalization; preserve whole-input `regex:` mode.
- `IndexedItemMatcher`: precompile ordinary/glob expressions or one true regex and expose `matches`/`filter`.
- `SQLiteIndexStore`: require a root marker in addition to ready state.
- `AppModel`: own transient result-filter text, matcher and error; derive base and visible results.
- `SearchResultsView`: render filtering controls, counts, validation and the visible table.

## Rejected Options

- SQL nested queries for secondary filtering: would rerun storage work and make historical pages non-immutable.
- A full boolean parser: unnecessary for the requested AND examples and creates quoting/precedence complexity.
- Persisting per-history filters: increases state and memory without improving file discovery.
- Filtering beyond the retained 500 rows: would no longer be “search within current results” and would need a new database query contract.

## Upgrade Path

If users later require OR/NOT, introduce a tokenized query AST shared by SQLite compilation and local matching. If 500-row refinement proves insufficient, add an explicit “apply to entire index” action instead of silently changing local-filter semantics.

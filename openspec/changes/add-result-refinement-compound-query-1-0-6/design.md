# Design

## Architecture

The primary search pipeline remains `SearchQuery -> PartitionSearchEngine -> root-scoped SQLite pages`. Query parsing gains connector cleanup before normal term canonicalization. A new `IndexedItemMatcher` compiles the same ordinary/glob/regex semantics for bounded local filtering. AppModel keeps one transient matcher and exposes base versus visible results. SQLite startup auditing requires both a ready root state and the root directory's own indexed marker.

## Module Boundaries

- `SearchQuery.swift`
  - Remove standalone connectors only when they occur between meaningful conditions.
  - Preserve existing wildcard canonicalization, normalization, FTS and complete `regex:` parsing.
- `IndexedItemMatcher.swift` (new)
  - Compile ordinary terms to case-folded escaped/glob regex patterns once.
  - Compile true regex once with case-insensitive options.
  - Match name or path for each condition; expose array filtering.
- `SQLiteIndexStore.swift`
  - Change `rootsNeedingReplacement` to require a root marker via `path = ? AND root_path = ? LIMIT 1`.
- `AppModel.swift`
  - Add `resultFilterText`, `resultFilterError`, matcher, `baseDisplayedResults`, filtered `displayedResults`, counts and clear/focus-safe lifecycle.
  - Clear filtering on primary query and history selection/removal.
- `SearchResultsView.swift`
  - Add filter bar, count, validation, clear/Command-F action and filtered-empty state above the existing table.
- `ContentView.swift`, `README.md`, `Config/VERSION`
  - Update syntax guidance, status counts and 1.0.6 documentation.

## Data Flow

1. Primary input constructs `SearchQuery`. Non-regex input splits on whitespace, removes allowed connectors between conditions, canonicalizes escaped wildcards and normalizes meaningful terms.
2. SQLite receives the same existing list of LIKE/FTS AND clauses, so no query schema changes.
3. Progressive pages update the live base results, still capped at 500; history selection chooses an immutable base snapshot.
4. Secondary input constructs a query and one matcher. Invalid regex exposes an error and yields no visible values.
5. `displayedResults` filters only the chosen base array. Table selection/context actions resolve against this array.
6. Any primary query/history-page transition clears the transient filter/matcher.
7. At startup, pruning completes first. `rootsNeedingReplacement` checks ready state and root markers; an absent marker schedules a full replacement even if stale root_state says ready.

## Key Decisions

- Connectors are recognized only as standalone whitespace tokens between conditions, preventing broad substring rewriting.
- Glob remains separate from true regex; the user's `基础架构\*.pdf` example is accepted as glob compatibility.
- Local matcher compiles once per filter change rather than once per row.
- Result refinement explicitly applies only to retained values, avoiding hidden database work and preserving history immutability.
- Root marker existence is a strong scan-completion invariant because every replacement scan indexes the root itself before completion.
- No schema version bump is required; the completeness query uses the existing path primary key.

## Risks and Mitigations

- Users may expect filtering across results beyond 500: show visible/original counts and describe the scope as current results.
- Connector words could be legitimate filenames: only remove exact standalone tokens located between non-connectors.
- Glob/SQLite/local behavior may diverge: build parity cases for literals, wildcard anchoring, normalization, name/path and regex.
- Computed filtering may run during SwiftUI updates: cap input at 500 and reuse precompiled expressions.
- A genuinely empty ready root lacks child rows but still contains its root marker, so it will not rescan forever.
- Startup audit might rebuild stale roots once: point lookup is cheap and replacement then restores the marker.
- Existing live database is already empty: implementation fixes future startup behavior, while the installed build still requires the user to trigger reindex or install 1.0.6.

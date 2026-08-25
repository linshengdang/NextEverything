# Acceptance Criteria

## Automated Tests

1. `\*.pdf 基础架构` parses into exactly two meaningful AND terms with the expected LIKE/FTS fragments.
2. `\*.pdf 并且包含 基础架构`, `\*.pdf AND 基础架构`, `\*.pdf && 基础架构` and `\*.pdf 并且 基础架构` produce the same meaningful terms.
3. Connector-only input is empty, while connector text embedded inside a normal filename token remains searchable.
4. `基础架构\*.pdf` remains glob mode and matches compatible names but rejects wrong extensions/prefixes.
5. `regex:^基础架构.*\.pdf$` validates and the local matcher produces the same expected matches as SQLite semantics.
6. Local matching preserves AND, normalization, literal `%`/`_`, `*`/`?`, name-or-path and invalid-regex behavior.
7. Filtering 500 representative values stays bounded and does not retain or generate more than the filtered array.
8. A ready root with its own root item is not scheduled for replacement.
9. A ready root with zero rows or only descendant incremental rows but no root item is scheduled for replacement.
10. Missing/non-ready roots keep existing replacement behavior and marker point lookup uses the path primary key.
11. Existing root SQL, partition concurrency, history, regex, queue, WAL and 100k tests pass.
12. The opt-in million-row benchmark remains below 60 seconds for synthetic indexing and below 100 ms for its warm query.
13. Debug/release builds pass and version/app/DMG report 1.0.6.

## Manual UI Checks

1. After rebuilding Workspace, search `\*.pdf 基础架构` and verify every visible result satisfies both conditions.
2. Repeat with `\*.pdf 并且包含 基础架构` and verify the same result set.
3. Search `基础架构\*.pdf`, then the equivalent true regex, and compare results.
4. Enter a secondary filter on live results; verify counts update immediately and clearing restores the table.
5. Press Command-F and verify the result filter receives focus.
6. Select a history page, apply a filter, then switch pages; verify the filter clears and no search progress starts.
7. Select a filtered historical item and verify open/reveal/copy target that visible item.
8. Start with a stale ready/empty test database and verify automatic reindex begins instead of showing a permanent zero count.
9. Observe repeated filtering in Activity Monitor and verify memory does not grow with new snapshots or connections.

## Completion Criteria

- OpenSpec artifacts/tasks are complete and strict validation has no issues.
- Compound parser, local matcher, UI refinement and root audit match the spec.
- All non-optional automated tests plus the opt-in million benchmark pass.
- Debug/release builds complete without warnings.
- `NextEveryThing-1.0.6.dmg` mounts read-only, contains the signed arm64 app/Applications link, and has recorded size/SHA-256.
- The new build is not launched and the live installed application/database is not modified during development.

## Verification Results (2026-08-25)

- 74 non-optional regression tests passed; the normal runner skipped only the two explicitly opt-in environment benchmarks.
- Direct SQLite tests confirmed `\*.pdf 基础架构` and `\*.pdf 并且包含 基础架构` return the same three-item fixture set; combined glob and true regex each return the intended item.
- Parser/matcher tests cover all four connectors, connector edge cases, normalization, `%`/`_`, `*`/`?`, name/path, invalid and empty regex.
- Local refinement filtered the bounded 500-value fixture in 0.402 ms and returned no more than 500 values.
- Ready-complete, ready-zero, ready-partial and marker-without-ready-state recovery tests passed.
- The opt-in 1,000,000-row benchmark passed: 34.516 s synthetic index build and 0.487 ms warm trigram query.
- Debug and release builds completed without compiler warnings. OpenSpec strict validation reported zero errors and zero warnings.
- `NextEveryThing-1.0.6.dmg` is 2,082,509 bytes; SHA-256 is `d0afb2a2e11c4788d61f8c9f07ce0e5a6c133432334d53ea616c7b1faefecf47`.
- The DMG mounted read-only and contained the ad-hoc signed arm64 app, `/Applications` link and bundle short/build versions `1.0.6`.
- UI scenarios were reviewed against the SwiftUI/AppModel implementation, but the newly built application was intentionally not launched and the live index was not modified.

# Design

## Architecture

The search/index pipeline remains unchanged. `AppModel` replaces optional single selection with `Set<IndexedItem.ID>`, while a computed `selectedID` preserves existing single-item callers. `SearchResultsView` binds the Table directly to the set and adds a compact action row. `FileExporter` is a new Foundation-only SwiftFindCore boundary for deterministic filesystem work.

## Module Boundaries

- `AppModel.swift`
  - Own `selectedIDs`, single-item compatibility, selection reconciliation and export orchestration.
  - Snapshot selected visible rows and call existing `validateExists` before the directory panel.
  - Keep `isExporting` independent from indexing/search `isBusy`.
- `SearchResultsView.swift`
  - Bind native multi-selection and render selection counts/all/clear/export controls.
- `FileExporter.swift`
  - Validate paths and live source types, create relative parents, copy regular files, publish exclusively, return a report.
- `FileExporterTests.swift`
  - Exercise deterministic filesystem rules with isolated temporary directories.

## Data Flow

1. Table selection updates `selectedIDs`.
2. Derived selected items are resolved in current `displayedResults` order.
3. Query/history changes clear selection; filter and progressive updates intersect it with visible IDs.
4. Export snapshots selection, validates stale paths, and opens a directory-only `NSOpenPanel`.
5. `FileExporter` canonicalizes the destination and processes snapshot items sequentially off the main actor.
6. Each ordinary source file maps to validated relative components, copies into a unique staging directory, then publishes with `RENAME_EXCL`.
7. AppModel displays the report through existing status and warning surfaces.

## Key Decisions

- A Set has no stable primary element, so legacy commands require exactly one selection.
- Full selection is a snapshot, not a persistent “select future results” mode.
- Current directories are counted and skipped; source symbolic links are rejected rather than exported as outward references.
- Multi-root relative-path collisions follow displayed order; the first target wins and later mappings are skipped as existing.
- Search, SQLite, scanner and watcher code remain untouched.

## Risks and Mitigations

- Control row width: use compact borderless actions and allow secondary help text to compress.
- Stale index entries: call existing validation before export and re-check live filesystem type in the core.
- Large files: run serial filesystem work at utility priority and stage on the destination volume.
- Existing-target races: use `renameatx_np` with `RENAME_EXCL` for final publication.
- Static link escapes: reject source links and destination child links.
- Fully adversarial path replacement between pathname system calls is outside this local desktop feature's threat boundary; no claim is made that the destination is a hostile shared namespace.

# Design

## Architecture

The search/index pipeline remains unchanged. `AppModel` owns independent row focus and export checkmarks. `SearchResultsView` restores single-row Table selection and adds file checkboxes plus a local AppKit tri-state control. `FileExporter` retains its Foundation-only boundary while changing only target allocation and report semantics.

## Module Boundaries

- `AppModel.swift`
  - Own `selectedID`, `checkedIDs`, visible-state reconciliation and export orchestration.
  - Snapshot checked files in displayed order, preserve exporter failures in the final report, and batch-reconcile unavailable paths afterward.
- `SearchResultsView.swift`
  - Render per-file checkboxes and a tri-state select-all checkbox while preserving focused-row actions.
- `FileExporter.swift`
  - Validate source paths/types, copy once to destination-volume staging, allocate flat target names and publish exclusively.
- `FileExporterTests.swift`
  - Exercise deterministic naming and safety rules with isolated temporary directories.

## Data Flow

1. Table interaction updates only `selectedID`; row checkbox interaction updates only `checkedIDs`.
2. Query/history changes clear both; filtering and result updates intersect them with the visible context.
3. Export snapshots checked files, validates stale paths and opens a directory-only `NSOpenPanel`.
4. `FileExporter` validates each source, copies it once to a staging file under the destination, then tries the basename and ascending suffixes with `RENAME_EXCL`.
5. The first successful candidate increments copied count; a suffixed candidate also increments collision-renamed count.
6. `AppModel` displays the report through existing status and warning surfaces.

## Key Decisions

- Separate focus and checkmarks avoid accidental export-selection loss during normal row navigation.
- Directories are not checkable but the core retains live directory skipping for stale index entries.
- Full selection is a snapshot, not a persistent select-future-results mode.
- Hidden files beginning with `.` are treated as extensionless; other names insert the suffix before only the final extension.
- Search, SQLite, scanner, watcher and packaging code remain untouched.

## Risks and Mitigations

- SwiftUI lacks mixed-state Toggle on macOS 13: use a small private `NSButton` representable.
- Existing-target races: retry the same staged file after `RENAME_EXCL` reports `EEXIST`.
- Large files: copy serially at utility priority and never recopy solely because of a name collision.
- Stale index entries: validate before export and re-check live source type in the core.
- Maximum-length basenames: report the resulting filesystem error instead of introducing lossy truncation.

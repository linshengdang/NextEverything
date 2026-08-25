# Spec

## Behavior Requirements

### Requirement: Incomplete scans resume without restarting
NextEveryThing MUST reuse the existing scan generation when automatically resuming a root whose state is `scanning`. A user-requested rebuild MUST start a new generation.

#### Scenario: App resumes an interrupted Home scan
- **WHEN** the app starts and the selected Home root has state `scanning`
- **THEN** it continues writing the existing generation and does not discard already indexed rows

#### Scenario: User explicitly rebuilds an active root
- **WHEN** the user chooses “重新索引”
- **THEN** the current scan is cancelled and a new generation is created

### Requirement: Repeated scan rows do not cause database writes
The index store MUST skip an `UPDATE` when a conflicting path already has the same generation and all indexed fields are unchanged.

#### Scenario: A resumed scan reaches an unchanged file
- **WHEN** an identical item from the same generation is upserted again
- **THEN** SQLite reports no changed row and does not create avoidable WAL or FTS work

### Requirement: Index database events cannot feed back into indexing
The active SQLite database directory MUST be excluded from both full scans and FSEvents coalescing.

#### Scenario: SQLite writes its WAL
- **WHEN** an event is received for the database, WAL, SHM, or another descendant of the database directory
- **THEN** the event produces no incremental or full-scan work

#### Scenario: A selected root contains the database directory
- **WHEN** a full scan traverses the selected root
- **THEN** the database directory and descendants are omitted from indexed items

### Requirement: Startup event replay matches scan state
When at least one root needs a full scan, watching MUST begin at the current FSEvent ID. When all roots are ready, watching MUST resume from the persisted checkpoint.

#### Scenario: Startup needs a full scan
- **WHEN** the app starts with an unready root
- **THEN** historical events already reconciled by the scan are not replayed and cannot restart it

#### Scenario: Startup roots are ready
- **WHEN** the app starts with all selected roots ready
- **THEN** offline changes since the persisted checkpoint are replayed

### Requirement: Repeated automatic requests do not cancel active scans
An automatic scan request for a root already being scanned MUST keep the current scan running. A critical event received during that scan MUST be reconciled by at most one follow-up scan.

#### Scenario: Duplicate automatic request arrives
- **WHEN** an active root receives another ordinary full-scan request
- **THEN** the active task continues without a new generation

### Requirement: File changes update the index automatically
New, removed, renamed, and changed paths under selected roots MUST be reconciled after the existing 350 ms debounce, and a successfully handled event batch MUST advance the checkpoint.

#### Scenario: User creates a file
- **WHEN** a new file is created under a selected root while NextEveryThing is running
- **THEN** it becomes searchable without a manual rebuild

#### Scenario: User deletes or renames a file
- **WHEN** an indexed path disappears or moves
- **THEN** the old path is removed and the new path is indexed automatically

### Requirement: App supports login launch
The settings UI MUST expose a “登录时自动启动” checkbox backed by `SMAppService.mainApp`. A first signed app-bundle launch SHOULD attempt registration once, and the user MUST be able to disable it.

#### Scenario: First launch from a signed app bundle
- **WHEN** the login-item preference has never been configured
- **THEN** the app attempts to register itself and exposes the resulting status

#### Scenario: Registration needs approval or fails
- **WHEN** macOS does not immediately enable the login item
- **THEN** settings displays a useful status instead of claiming success

### Requirement: Search publishes progressive pages
The store MUST support rowid-keyset `SearchPage` queries. The model MUST publish up to 40 initial results, then append pages of up to 100 until 500 results or exhaustion.

#### Scenario: Broad query has many matches
- **WHEN** the first page completes
- **THEN** those rows are visible immediately while later pages continue loading

#### Scenario: Query changes during pagination
- **WHEN** the user changes the query before all pages complete
- **THEN** the old SQLite query is interrupted and no stale or duplicate rows are appended

### Requirement: Search feedback has priority over scan feedback
While a non-empty query is active, scan progress MUST NOT overwrite the visible count and progressive-search state.

#### Scenario: Search runs during a background scan
- **WHEN** a search page is published while scanning continues
- **THEN** the status reports the number displayed and may additionally mention background indexing

### Requirement: Release identity is 1.0.3
All user-visible and packaged version metadata MUST be updated to `1.0.3`, and the distributable MUST retain the `NextEveryThing` product name.

#### Scenario: DMG is built
- **WHEN** the release script completes
- **THEN** it produces `NextEveryThing-1.0.3.dmg` containing a version 1.0.3 app

## Error Handling

- Failure to register the login item MUST leave indexing and searching usable and show an actionable settings message.
- Scanner permission and unreadable-directory errors MUST remain non-fatal and continue scanning accessible paths.
- A cancelled or superseded search page MUST not clear results belonging to the current query.
- A failed full scan MUST preserve the prior generation and report the failure; it MUST not mark an incomplete root ready.
- Checkpoint persistence MUST occur only after the corresponding incremental work or required follow-up scan succeeds.

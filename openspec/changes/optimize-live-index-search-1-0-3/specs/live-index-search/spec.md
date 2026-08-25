## ADDED Requirements

### Requirement: Resilient index lifecycle
The application SHALL resume an incomplete automatic scan in its existing generation, skip identical row updates, exclude its active database directory, and avoid cancelling an active scan for duplicate automatic requests.

#### Scenario: Interrupted Home scan resumes
- **WHEN** the application starts with the Home root marked `scanning`
- **THEN** it uses the existing generation and starts FSEvents from a current baseline without replaying historical full-scan triggers

#### Scenario: Database WAL changes
- **WHEN** SQLite writes below the excluded index directory
- **THEN** neither scanning nor event coalescing schedules work for that path

### Requirement: Automatic index maintenance and launch
The application SHALL incrementally reconcile file-system changes and expose a macOS login-launch setting.

#### Scenario: A file is created while the app runs
- **WHEN** a file appears below a selected root
- **THEN** it becomes searchable after the event debounce without a manual rebuild

#### Scenario: Login launch is selected
- **WHEN** the user enables the setting
- **THEN** `SMAppService.mainApp` is registered or an approval/error status is shown

### Requirement: Progressive cancellable search
The application SHALL publish a first rowid-keyset page of up to 40 matches and append pages of up to 100, stopping at 500 or exhaustion.

#### Scenario: A broad query has many matches
- **WHEN** the first page is available
- **THEN** it is displayed immediately while later non-overlapping pages continue loading

#### Scenario: Query text changes
- **WHEN** a newer query supersedes pagination
- **THEN** the old SQLite operation is interrupted and cannot publish stale rows

### Requirement: Versioned distributable
The release SHALL be packaged as NextEveryThing version 1.0.3.

#### Scenario: Distribution is built
- **WHEN** the DMG build finishes
- **THEN** `NextEveryThing-1.0.3.dmg` contains a signed arm64 app whose bundle metadata reports 1.0.3

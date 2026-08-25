## ADDED Requirements

### Requirement: Configured roots search as bounded partitions
The application SHALL query independent configured roots concurrently through no more than three low-cache read-only SQLite connections.

#### Scenario: Multiple sibling roots are selected
- **WHEN** a valid query runs
- **THEN** root-scoped pages overlap up to the concurrency limit and publish progressively into one de-duplicated result set

### Requirement: Search reports observable progress
The application SHALL report partition/page completion, matches, elapsed time and an approximate ETA derived from completed work.

#### Scenario: A slow query is running
- **WHEN** at least one page timing sample completes
- **THEN** progress updates without per-row callbacks and displays a non-negative estimated remaining time

### Requirement: Search results have temporary history pages
The application SHALL retain at most eight in-memory query snapshots of at most 500 results each for the current session.

#### Scenario: The user opens an earlier query
- **WHEN** a history entry is selected
- **THEN** its captured results display without modifying the live query or executing SQLite

### Requirement: Parallel query memory is bounded
The application SHALL cap active results, history values, reader count and read-only SQLite cache targets.

#### Scenario: Many queries run during one session
- **WHEN** more than eight distinct searches execute
- **THEN** oldest snapshots are evicted and no persistent history storage is created

### Requirement: Version 1.0.5 distribution
The release SHALL be packaged as NextEveryThing 1.0.5.

#### Scenario: DMG verification succeeds
- **WHEN** the distribution is mounted read-only
- **THEN** `NextEveryThing-1.0.5.dmg` contains the signed arm64 app and Applications link

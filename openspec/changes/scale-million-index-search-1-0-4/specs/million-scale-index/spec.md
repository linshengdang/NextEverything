## ADDED Requirements

### Requirement: Search stays indexed during replacement
The application SHALL make FTS available after 100,000 committed items and SHALL use an independent WAL reader for UI search.

#### Scenario: Million-file scan is incomplete
- **WHEN** the user enters a three-character or longer indexed query
- **THEN** the first page uses FTS and does not wait behind the writer connection

### Requirement: Full scanning resumes by directory
The application SHALL persist directory work by root and generation and enumerate it with at most four workers.

#### Scenario: Process exits during scanning
- **WHEN** the same generation resumes
- **THEN** processing directories return to pending while done directories remain complete

### Requirement: Subtree calibration is index-bounded
The application SHALL remove descendants using the path primary-key range.

#### Scenario: A nonexistent directory is calibrated
- **WHEN** no rows belong to that subtree
- **THEN** SQLite does not scan the complete items table

### Requirement: Regex can use safe trigram candidates
The application SHALL prefilter only when mandatory regex literals can be extracted without risking false negatives.

#### Scenario: Regex contains uncertain branches
- **WHEN** mandatory literals cannot be proven
- **THEN** the query uses the correct cancellable full-scan fallback

### Requirement: Version 1.0.4 distribution
The release SHALL be packaged as NextEveryThing 1.0.4.

#### Scenario: DMG build succeeds
- **WHEN** the distribution is verified
- **THEN** `NextEveryThing-1.0.4.dmg` contains the signed arm64 app and Applications link

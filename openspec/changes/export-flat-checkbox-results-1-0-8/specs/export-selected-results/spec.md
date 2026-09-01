# Export Selected Results Delta

## ADDED Requirements

### Requirement: Export checkmarks are independent from row focus
The application SHALL keep one focused result identifier for legacy file actions and a separate set of checked visible regular-file identifiers for export.

#### Scenario: User focuses another row
- **WHEN** files are checked and the user focuses a different row
- **THEN** checkmarks remain while open, reveal and copy-path target only the focused row

### Requirement: Current visible files support tri-state select-all
The application SHALL expose unchecked, mixed and checked states for the current visible regular files.

#### Scenario: User selects current visible files
- **WHEN** select-all is activated from unchecked or mixed state
- **THEN** exactly the current visible regular files are checked and later progressive arrivals remain unchecked

### Requirement: Checked files export directly to one flat directory
The application SHALL publish each checked regular file directly below the selected destination using its final source path component.

#### Scenario: Nested file is exported
- **WHEN** `/Root/Documents/Reports/a.pdf` has indexed root `/Root`
- **THEN** it is copied to `<destination>/a.pdf` without creating `Documents/Reports`

### Requirement: Collisions receive deterministic numeric suffixes
The application SHALL try the original basename followed by ascending ` (n)` suffixes and SHALL never overwrite an existing file, directory or symbolic link.

#### Scenario: Earlier candidates are occupied
- **WHEN** `report.pdf` and `report (1).pdf` already exist
- **THEN** the new file is published as `report (2).pdf` and existing entries remain unchanged

### Requirement: Concurrent collision publication is exclusive
The application SHALL publish each candidate atomically and exclusively, retrying the staged file after a collision.

#### Scenario: Candidate appears concurrently
- **WHEN** another publisher claims the current candidate
- **THEN** the exporter attempts the next suffix without recopying or overwriting

### Requirement: Batch export continues after individual failures
The application SHALL process checked files in visible order and report copied, collision-renamed, skipped-directory and failed counts without aborting after one item error.

#### Scenario: Missing source precedes a valid source
- **WHEN** one checked source is missing and a later checked source is valid
- **THEN** stale-index reconciliation is requested and the valid source is still exported

### Requirement: Version 1.0.8 identifies the refinement release
The application distribution SHALL use `Config/VERSION` value 1.0.8.

#### Scenario: Version source is inspected
- **WHEN** build scripts read `Config/VERSION`
- **THEN** the application and distribution version resolve to 1.0.8

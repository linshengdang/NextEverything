# Export Selected Results Delta

## ADDED Requirements

### Requirement: Current visible results support multi-selection
The application SHALL store result selection as a set of visible result identifiers and SHALL allow native partial selection plus explicit selection of the current visible snapshot.

#### Scenario: User selects current visible results
- **WHEN** the user chooses “全选当前结果”
- **THEN** exactly the current `displayedResults` snapshot is selected and later progressive arrivals are not automatically selected

#### Scenario: Visible context changes
- **WHEN** a query/history transition occurs or filtering removes selected rows
- **THEN** selection is cleared for a new context or intersected with the remaining visible identifiers

### Requirement: Existing single-item actions remain deterministic
The application SHALL only resolve open, reveal and copy-path actions when exactly one visible result is selected.

#### Scenario: Multiple rows are selected
- **WHEN** two or more result identifiers are selected
- **THEN** global single-item actions are disabled and no arbitrary set element is used

### Requirement: Selected regular files export with relative structure
The application SHALL export selected current regular files beneath a user-chosen directory using path components relative to each file's indexed root.

#### Scenario: Nested file is exported
- **WHEN** `/Root/Documents/Reports/a.pdf` has indexed root `/Root`
- **THEN** it is copied to `<destination>/Documents/Reports/a.pdf`

### Requirement: Export never overwrites an existing target
The application SHALL skip an existing final target and SHALL use an atomic exclusive publication operation for newly copied files.

#### Scenario: Target exists before or during publication
- **WHEN** the final target path already exists or appears concurrently
- **THEN** its content remains unchanged and the item is counted as skipped existing

### Requirement: Batch export continues after individual failures
The application SHALL process selected items in visible order and report copied, skipped-directory, skipped-existing and failed counts without aborting after a single item error.

#### Scenario: Missing source precedes a valid source
- **WHEN** one selected source is missing and a later selected source is valid
- **THEN** the missing source is reported, stale-index reconciliation is requested, and the valid source is still exported

### Requirement: Unsafe link-based exports are rejected
The application SHALL reject source symbolic links and existing symbolic-link components below the chosen destination.

#### Scenario: Link could reference outside the export tree
- **WHEN** a selected source is a symbolic link or a destination child component is a symbolic link
- **THEN** no final target is produced for that item and the failure is included in the summary

### Requirement: Version 1.0.7 identifies the feature release
The application distribution SHALL use `Config/VERSION` value 1.0.7.

#### Scenario: Version source is inspected
- **WHEN** the build scripts read `Config/VERSION`
- **THEN** the application and distribution version resolve to 1.0.7

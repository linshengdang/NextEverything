# Spec

## Behavior Requirements

### Requirement: Export checkmarks are independent from row focus
The application SHALL keep one focused Table row for legacy actions and a separate set of checked regular-file identifiers for export.

#### Scenario: User inspects rows after checking files
- **WHEN** multiple files are checked and the user focuses another result row
- **THEN** the export checkmarks remain and open/reveal/copy-path operate only on the focused row

### Requirement: Current visible files support tri-state select-all
The application SHALL expose unchecked, mixed and checked states for the current visible regular files.

#### Scenario: User selects all during progressive search
- **WHEN** the user activates select-all before the search completes
- **THEN** exactly the currently visible regular files are checked and later arrivals remain unchecked

### Requirement: Checked files export flat
The application SHALL copy every checked regular file directly below the selected destination using only its final path component.

#### Scenario: Nested source is exported
- **WHEN** `/Root/Documents/Reports/a.pdf` has root `/Root`
- **THEN** it is copied to `<destination>/a.pdf` and no `Documents/Reports` target directory is created

### Requirement: Name collisions receive deterministic suffixes
The application SHALL try the original basename and then ascending numeric suffixes without overwriting any existing entry.

#### Scenario: Two candidates already exist
- **WHEN** `report.pdf` and `report (1).pdf` already exist
- **THEN** the new file is published as `report (2).pdf` and both existing contents remain unchanged

### Requirement: Final publication remains atomic and exclusive
The application SHALL use exclusive publication for every target candidate and retry after a concurrent collision.

#### Scenario: Another process claims a candidate
- **WHEN** a candidate appears before exclusive publication completes
- **THEN** the exporter keeps the staged copy and tries the next numeric suffix

### Requirement: Export is best-effort per item
The application SHALL continue after individual failures and SHALL report copied, collision-renamed, skipped-directory and failed counts.

#### Scenario: One source is missing
- **WHEN** a missing source precedes a valid source
- **THEN** the valid source is still copied and the missing source appears in failures

### Requirement: Unsafe sources are rejected
The application SHALL reject source symbolic links, symbolic-link source parents and sources outside the declared index root.

#### Scenario: Source path traverses a symbolic link
- **WHEN** a source parent below `rootPath` is a symbolic link
- **THEN** no destination file is produced for that item

### Requirement: Version 1.0.8
The release SHALL identify as NextEveryThing 1.0.8 through `Config/VERSION`.

## Error Handling

- Global destination errors SHALL surface through the existing warning banner.
- Missing sources SHALL trigger existing stale-index reconciliation before export.
- Automatic collision renaming SHALL count as success and SHALL not independently raise a warning.
- Cleanup is best effort; copy or publish failures SHALL be recorded per item and processing SHALL continue.

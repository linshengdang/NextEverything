# Spec

## Behavior Requirements

### Requirement: Current visible results support multi-selection
The application SHALL store result selection as a set of visible `IndexedItem.ID` values.

#### Scenario: User partially selects results
- **WHEN** the user Command-clicks or Shift-clicks rows
- **THEN** all selected visible rows remain in one native Table selection set

#### Scenario: User selects all current results
- **WHEN** the user chooses “全选当前结果”
- **THEN** exactly the current `displayedResults` snapshot is selected and later progressive arrivals are not automatically selected

### Requirement: Selection follows the visible result context
The application SHALL clear selection across primary query/history context changes and SHALL remove IDs that become hidden or absent.

#### Scenario: Result filter hides a selected row
- **WHEN** the visible result filter changes
- **THEN** hidden selected IDs are removed and clearing the filter does not silently reselect them

### Requirement: Legacy file actions remain single-item operations
The application SHALL enable open, reveal and copy-path commands only when exactly one visible result is selected.

#### Scenario: Multiple rows are selected
- **WHEN** two or more rows are selected
- **THEN** global single-item commands are disabled and no arbitrary Set element is used

### Requirement: Selected files export with relative structure
The application SHALL export each current regular file below its indexed `rootPath` into the chosen destination using the same relative components.

#### Scenario: Nested file is exported
- **WHEN** `/Root/Documents/Reports/a.pdf` has root `/Root`
- **THEN** it is copied to `<destination>/Documents/Reports/a.pdf`

### Requirement: Export never overwrites an existing target
The application SHALL skip any existing final target and SHALL publish a new target with an atomic exclusive operation.

#### Scenario: Destination already contains the path
- **WHEN** the final target exists before or appears during export
- **THEN** its content is unchanged and the item is counted as skipped existing

### Requirement: Export is best-effort per item
The application SHALL continue after individual source failures and SHALL report copied, skipped and failed counts.

#### Scenario: One source is missing
- **WHEN** a missing source precedes a valid source
- **THEN** the valid source is still copied and the missing source appears in failures

### Requirement: Unsafe source and destination links are rejected
The application SHALL not export source symbolic links or traverse symbolic-link components below the selected destination.

#### Scenario: Link could point outside the export tree
- **WHEN** the source is a symbolic link or an existing destination parent is a symbolic link
- **THEN** that item fails without creating the final target outside the intended tree

### Requirement: Version 1.0.7
The release SHALL identify as NextEveryThing 1.0.7 through `Config/VERSION`.

## Error Handling

- Global destination errors SHALL surface through the existing warning banner.
- Missing sources SHALL trigger existing stale-index reconciliation before export.
- Directories, packages represented as directories, source links and unsupported filesystem types SHALL not be recursively copied.
- Cleanup is best effort; a copy or publish failure SHALL be recorded for the item and processing SHALL continue.

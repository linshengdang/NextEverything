# Spec

## Behavior Requirements

### Requirement: Multiple ordinary conditions use AND semantics
The application SHALL require every non-connector ordinary query term to match either the normalized item name or path.

#### Scenario: PDF and architecture conditions are combined
- **WHEN** the user enters `\*.pdf 基础架构` or `\*.pdf 并且包含 基础架构`
- **THEN** every returned item satisfies both the PDF glob and the “基础架构” condition

### Requirement: Glob and regular-expression syntax remain distinct
The application SHALL accept backslash-compatible glob syntax without weakening the explicit `regex:` contract.

#### Scenario: Combined filename glob is entered
- **WHEN** the user enters `基础架构\*.pdf`
- **THEN** the query matches names or paths compatible with `基础架构*.pdf`

#### Scenario: True regex is entered
- **WHEN** the user enters `regex:^基础架构.*\.pdf$`
- **THEN** the complete pattern is validated and evaluated as a case-insensitive regular expression

### Requirement: Displayed results can be refined locally
The application SHALL provide a result-filter field for live and historical result pages using the same ordinary/glob/regex semantics.

#### Scenario: A result filter is entered
- **WHEN** a current page contains at most 500 results and the user enters a filter
- **THEN** only matching values remain visible, the visible/original counts update, and SQLite is not called

### Requirement: Result refinement is bounded and page-local
The application SHALL clear refinement when the primary query or selected history page changes and SHALL not persist refined snapshots.

#### Scenario: History selection changes
- **WHEN** the user selects another history page
- **THEN** the filter is cleared and the immutable captured page becomes the unfiltered source

### Requirement: Ready roots require an indexed root marker
The application SHALL consider a configured ready root incomplete when its root directory item is absent.

#### Scenario: Stale ready state has zero or partial incremental rows
- **WHEN** startup audits a ready root without an item whose path and root_path both equal the configured root
- **THEN** that root is scheduled for replacement indexing

### Requirement: Version 1.0.6 distribution
The release SHALL be packaged as NextEveryThing 1.0.6.

#### Scenario: Distribution is verified
- **WHEN** the DMG is mounted read-only
- **THEN** it contains the signed arm64 1.0.6 app and Applications link

## Error Handling

- Invalid `regex:` in either field SHALL show an inline validation message and no matches.
- A query containing only connectors SHALL be treated as empty.
- Missing historical paths SHALL continue through existing existence validation before file actions.
- Index audit or replacement errors SHALL surface through the existing warning banner without deleting user files.

## ADDED Requirements

### Requirement: Compound AND query syntax
The application SHALL combine ordinary query conditions with AND semantics and recognize standalone `AND`, `&&`, `并且`, and `并且包含` connectors.

#### Scenario: User combines extension and path keyword
- **WHEN** `\*.pdf 并且包含 基础架构` is submitted
- **THEN** returned items satisfy both meaningful conditions

### Requirement: Local result refinement
The application SHALL refine at most 500 currently displayed live or historical values without querying SQLite or persisting another snapshot.

#### Scenario: User filters a result page
- **WHEN** a valid glob or regex is entered in the result filter
- **THEN** the table, count and file actions use only locally matching items

### Requirement: Ready-root completeness audit
The application SHALL rescan a configured ready root whose indexed root-directory marker is absent.

#### Scenario: Old root data was pruned
- **WHEN** the configured root state remains ready but its root item is missing
- **THEN** startup includes that root in replacement work

### Requirement: Version 1.0.6 distribution
The release SHALL report NextEveryThing 1.0.6.

#### Scenario: DMG verification succeeds
- **WHEN** the distribution is mounted read-only
- **THEN** `NextEveryThing-1.0.6.dmg` contains the signed arm64 app and Applications link

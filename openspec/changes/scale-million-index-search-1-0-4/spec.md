# Spec

## Behavior Requirements

### Requirement: Fast search remains available during long scans
NextEveryThing MUST build and enable FTS once an incomplete index contains at least 100,000 items, and MUST preserve an already valid FTS index when starting a replacement.

#### Scenario: Upgrading the current incomplete database
- **WHEN** startup finds `fts_updates_enabled=0`, an incomplete root, and at least 100,000 items
- **THEN** it rebuilds FTS before continuing the directory queue and refreshes search readiness

#### Scenario: Fresh scan reaches the threshold
- **WHEN** a new index crosses 100,000 committed items
- **THEN** FTS is built once, enabled, and maintained for later batches

### Requirement: Search reads do not queue behind index writes
UI search MUST use a separate SQLite connection from replacement and event writes when the index is stored on disk.

#### Scenario: Writer holds an active WAL transaction
- **WHEN** a search page is requested concurrently
- **THEN** the search connection reads the prior committed snapshot without waiting for the writer to complete

#### Scenario: Writer completes an FTS rebuild
- **WHEN** the metadata search version changes
- **THEN** the search connection reloads its readiness before the next UI page

### Requirement: Subtree deletion uses the path primary key
Removing a path and descendants MUST use exact path equality plus a bounded lexical descendant range.

#### Scenario: Removing `/root/a`
- **WHEN** `/root/a` is calibrated as absent
- **THEN** `/root/a` and `/root/a/...` are removed while `/root/a-other` remains

#### Scenario: Missing subtree in a million-row index
- **WHEN** no matching subtree exists
- **THEN** SQLite uses the path primary-key range rather than scanning all rows

### Requirement: Full scans use a persistent directory queue
Every replacement MUST persist directory work by root and generation. Queue state MUST survive process cancellation.

#### Scenario: Fresh replacement starts
- **WHEN** no queue exists for the generation
- **THEN** the root directory is inserted as pending and stale generations are removed

#### Scenario: App exits during a directory
- **WHEN** a queue entry is left processing
- **THEN** the next resume resets only processing entries to pending and does not reclaim done directories

#### Scenario: Directory completes
- **WHEN** its direct items are successfully upserted
- **THEN** eligible child directories are inserted pending and the current entry becomes done atomically

#### Scenario: All workers are idle
- **WHEN** no pending or processing entries remain
- **THEN** scanning finishes and the generation may be marked ready

### Requirement: Directory enumeration uses bounded concurrency
The scanner MUST use at most four directory workers and one serialized SQLite writer.

#### Scenario: Large directory tree is scanned
- **WHEN** multiple pending directories exist
- **THEN** up to four directories are enumerated concurrently without unbounded batches or tasks

#### Scenario: Package, symlink, or excluded directory appears
- **WHEN** it is encountered
- **THEN** it may be indexed as an item when allowed but is not enqueued for descendant traversal

### Requirement: Regex uses safe FTS prefiltering
A regular expression with safely extractable literal trigrams MUST query FTS candidates before applying the full case-insensitive regex. The optimization MUST never exclude a valid result.

#### Scenario: Regex has stable literal segments
- **WHEN** the query is `regex:^report.*\.pdf$`
- **THEN** FTS filters by safe literals such as `report` before regex verification

#### Scenario: Regex has no safe literal
- **WHEN** the expression is dominated by classes, branches, or wildcards
- **THEN** it falls back to the correct cancellable rowid scan

### Requirement: Million-row paging remains progressive
The existing 40/100/500 keyset paging, cancellation token, query generation guard, and de-duplication behavior MUST remain intact on the independent search connection.

#### Scenario: Query changes during a million-row search
- **WHEN** a new query supersedes an active page
- **THEN** only that page is interrupted and the newer search is not poisoned

### Requirement: Release identity is 1.0.4
The app and distributable MUST report NextEveryThing 1.0.4.

#### Scenario: DMG is built
- **WHEN** release packaging completes
- **THEN** `NextEveryThing-1.0.4.dmg` contains a signed arm64 app with version 1.0.4

## Error Handling

- Failure to create the independent search connection MUST fall back to the write store for correctness and display a warning.
- FTS rebuild failure MUST leave LIKE/regex fallback search usable and keep the root incomplete.
- A queue directory that disappears MUST be marked done with no descendants; unreadable directories increment skipped count and do not stall the queue forever.
- Queue claims from a stale generation MUST not finish or mutate the current generation.
- Cancellation MUST leave processing queue entries recoverable on the next resume.
- Search correctness takes precedence over regex prefiltering; uncertain expressions must bypass the optimization.

# Design

## Architecture

Version 1.0.4 retains a single SQLite file in WAL mode but gives reading and writing separate actor/connection instances. Full replacement becomes a persistent directory-workflow instead of one recursive enumerator. The writer owns schema, queue, FTS preparation and item mutations; the search actor owns progressive SELECT statements and cancellation.

FTS lifecycle becomes availability-first: a fresh empty bulk scan may defer triggers, but crossing 100,000 committed rows causes one rebuild and enables triggers for the remaining scan. A nonempty incomplete database above the threshold rebuilds before queue resume. An existing valid index remains enabled.

## Module Boundaries

- `SQLiteIndexStore.swift`: schema v4, read-only initialization, readiness reload, early FTS method, path range deletion, queue state, cleanup index, query-plan test hook, post-scan optimization, regex candidate SQL.
- `FileScanner.swift`: retain recursive incremental scan and add bounded queue-driven direct-directory scanning.
- `SearchQuery.swift`: conservative safe-regex literal/trigram extraction.
- `AppModel.swift`: writer/search-store ownership, startup FTS threshold, readiness synchronization, persistent scan orchestration and search routing.
- `Tests/SwiftFindCoreTests`: migration, WAL concurrency, queue, scanner, range, regex and performance coverage.
- `Config/VERSION`, README, OpenSpec and distribution scripts: 1.0.4 release documentation.

## Data Flow

### Startup

1. Open writer; additive schema v4 migration creates queue and indexes.
2. Open a read-only search connection to the same file. In-memory tests fall back to the writer instance.
3. Prune roots/excluded database records and determine replacement roots.
4. If FTS is unready and item count is at least 100,000, writer rebuilds it and search store reloads readiness.
5. Choose FSEvent baseline as in 1.0.3, then start or resume queues.

### Persistent scanning

1. `prepareScanQueue` deletes stale generations, resets processing to pending, and inserts root only if no current queue exists.
2. Each of at most four workers asks the writer for `claimNextScanDirectory`.
3. A worker lists direct children with directory/package/symlink resource keys, emits bounded item batches, and collects only traversable child directories.
4. After all batches commit, `completeScanDirectory` validates current generation, inserts child work with `ON CONFLICT DO NOTHING`, and changes current processing to done in one transaction.
5. A worker seeing no pending but some processing briefly yields; no pending/processing means global completion.
6. Cancellation leaves processing rows. Next startup resets them; done rows remain done.
7. Successful `finishReplacement` removes old item generations and queue state, then performs `PRAGMA optimize` plus a passive/checkpoint operation.

### Search and FTS

1. AppModel sends each `searchPage` to the search connection.
2. Writer batch completion checks early FTS only while readiness is false; crossing threshold rebuilds once.
3. AppModel asks search store to reload readiness immediately after rebuild.
4. Regex parser emits an FTS expression only for mandatory safe literal runs. SQL joins FTS for candidates, then calls `regexp_ci` on original name/path.
5. Cancellation operation IDs remain connection-local, preventing cross-page interruption.

### Range deletion

For normalized `p`, descendants are in `[p + "/", p + "0")` under binary path collation. The SQL uses exact equality OR that range. The primary-key autoindex serves both branches and preserves paths such as `p-other`.

## Key Decisions

- Use a `readOnly` initializer rather than a separate duplicated search class so query parsing/cancellation remains centralized.
- Keep regular `search` methods on the writer for existing in-memory tests, but route production UI reads to the search instance.
- Queue persistence is directory-level; per-file cursor persistence is neither stable nor necessary.
- Queue completion occurs only after item batches succeed. A crash between item write and completion safely replays no-op upserts.
- Packages and symlink directories are indexed but not traversed.
- Only conservative regex fragments become FTS requirements. Missing an optimization is acceptable; missing a result is not.
- Four directory workers balance APFS traversal latency against descriptors and actor contention.

## Risks and Mitigations

- **FTS rebuild pauses the writer:** search uses an independent snapshot and remains cancellable; rebuild occurs once at threshold.
- **Read connection caches stale readiness:** every successful writer rebuild explicitly reloads metadata; startup also initializes from metadata.
- **Queue grows to many directories:** rows are narrow, indexed by claim fields, and removed after successful replacement.
- **Worker thinks queue is empty while peers process:** claim returns `waiting` until processing reaches zero; only then returns `finished`.
- **Directory disappears after parent listing:** missing-directory callback removes its current-generation path/subtree before marking done; FSEvents remains a second reconciliation layer.
- **Unicode range semantics:** stored paths use SQLite's default binary collation; tests cover ASCII boundaries and non-ASCII descendants.
- **Regex extraction false negatives:** unsupported metacharacters/branches disable prefilter; full regex remains authoritative.
- **Extra cleanup index slows writes:** one narrow composite index is justified by generation cleanup and measured separately; no name/path B-trees are added.

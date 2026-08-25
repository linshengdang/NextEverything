# Benchmark Results

Date: 2026-08-21
Machine: current Apple Silicon MacBook
Configuration: Swift release build, SQLite schema v3, 16,384-row batches

## Synthetic

- 100,000 rows (debug regression): write + FTS approximately 0.99–1.88 s; warm selective query 0.15–0.23 ms.
- 1,000,000 rows (release): write + FTS 41.255 s; warm selective query 0.496 ms.
- Result: the one-million-row synthetic target passes the 60-second threshold.

## Current configured roots

Roots:

- `~/Downloads`
- `~/workspace`

Bulk deferred-FTS result:

- Indexed/stored: 1,299,011
- Skipped: 0
- Scan + items write: 109.403 s
- detail-none FTS rebuild: 37.152 s
- Total: 146.555 s
- Database + WAL + SHM: 1,017,282,560 bytes

Incremental-trigger FTS experiment:

- Indexed/stored: 1,299,035
- Scan + write + incremental FTS: 267.441 s
- Result: rejected; bulk rebuild remains substantially faster.

Filesystem lower-bound check:

```text
/usr/bin/find Downloads workspace -xdev -print >/dev/null
real 55.32 s
```

The actual configured-root target does not pass 60 seconds. A path-only filesystem traversal already consumes about 55 seconds before normalization, persistent row writes, generation state, and construction of a searchable substring index. This result must remain visible; task 5.5 is intentionally incomplete.

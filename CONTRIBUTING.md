# Contributing to NextEveryThing

Thank you for helping make filename search on macOS faster and more dependable. Bug reports, reproducible performance results, documentation improvements, and focused pull requests are welcome.

## Before opening an issue

- Search existing issues first.
- Include the NextEveryThing version and macOS version.
- Describe selected index roots, approximate indexed-item count, and whether the index was building or ready.
- For query bugs, include the exact query, expected result, actual result, and a minimal example filename.
- For performance reports, separate cold full indexing from warm or incremental operation.
- Remove private paths, filenames, and database contents before attaching logs.

## Development setup

Requirements are macOS 13 or later and Xcode with Swift 5.10.

```bash
git clone https://github.com/linshengdang/NextEverything.git
cd NextEverything
xcrun swift test
swift build
```

The repository contains two Swift targets:

- `SwiftFindCore`: query parsing, SQLite indexing, scanning, FSEvents, and partitioned search.
- `NextEveryThing`: the SwiftUI application and UI state coordination.

Read `docs/NextEveryThing-Development-Guide.md` before changing indexing or search behavior.

## OpenSpec workflow

Documentation-only corrections can go directly to a pull request. User-visible behavior, architecture, performance policy, or release changes use the local `discovery-driven` OpenSpec schema before application code:

```bash
openspec new change <change-name> --schema discovery-driven
openspec status --change <change-name> --json
openspec change validate <change-name> --strict --json
openspec instructions apply --change <change-name> --json
```

Complete Idea, Discovery, Requirement, Technology Selection, Spec, Design, Acceptance, and Tasks in dependency order. Keep task checkboxes and acceptance evidence synchronized with implementation.

## Correctness and resource invariants

- FTS5 is a candidate accelerator; complete LIKE or regex verification remains authoritative.
- Glob, compound AND, and `regex:` semantics must agree between SQLite search and local result filtering.
- Preserve generation cancellation so stale tasks cannot publish into a newer query.
- Keep the default bounds of one writer, at most three readers, four scan workers, 500 live results, and eight history snapshots unless profiling justifies a reviewed change.
- Use a temporary database for tests and benchmarks. Never use or mutate a user's live index.

## Testing

Run tests proportional to the change:

```bash
xcrun swift test
swift build
swift build -c release
```

Changes to SQLite writes, FTS, paging, query parsing, or concurrency should include a focused regression test and relevant performance evidence. The opt-in million-row benchmark is intentionally excluded from ordinary test runs.

For distribution changes:

```bash
./scripts/build-dmg.sh
./scripts/verify-dist.sh
```

Do not commit `.build/`, `dist/`, local SQLite databases, or private benchmark data.

## Pull requests

Keep each pull request focused. Explain the user-visible outcome, implementation tradeoffs, verification performed, performance or memory impact, and any remaining limitation. A change should not silently broaden indexing into file-content collection or add network access.

By contributing, you agree that your contribution is licensed under the repository's MIT License.

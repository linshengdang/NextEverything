# NextEveryThing

[![CI](https://github.com/linshengdang/NextEverything/actions/workflows/ci.yml/badge.svg)](https://github.com/linshengdang/NextEverything/actions/workflows/ci.yml)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple)](https://www.apple.com/macos/)
[![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![MIT License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="Assets/NextEveryThingIcon-1024.png" width="128" alt="NextEveryThing app icon">
</p>

<p align="center">
  A fast, private, native filename search app for macOS.<br>
  Inspired by Everything on Windows and designed for million-file collections.
</p>

<p align="center">
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="https://github.com/linshengdang/NextEverything/releases">Releases</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

> [!IMPORTANT]
> NextEveryThing indexes file and directory names, paths, and lightweight metadata. It does **not** read or search file contents.

## Why NextEveryThing?

Finder and Spotlight are excellent general-purpose tools, but a filename lookup should feel immediate even when a Mac contains more than a million entries. NextEveryThing keeps a compact local SQLite index, searches independent roots concurrently, and publishes the first result pages while slower partitions are still running.

- Native SwiftUI app for macOS 13 and later
- Local-only indexing: no accounts, network requests, analytics, or uploads
- Literal, glob, compound AND, and regular-expression queries
- Persistent four-worker directory queue with resumable full scans
- FSEvents-based incremental updates for new, changed, moved, and deleted files
- Up to three bounded read-only query workers with progressive results
- Search progress, elapsed time, and estimated time remaining
- In-result filtering and eight temporary query-history pages
- Independent file checkboxes, tri-state select-all, and flat no-overwrite export
- Bounded caches and result counts to keep memory use predictable
- Portable DMG: no daemon or privileged background service

## Install

Prebuilt DMGs are distributed through the repository's [Releases page](https://github.com/linshengdang/NextEverything/releases) when available. If no DMG is listed yet, use the source-build instructions below.

1. Download `NextEveryThing-<version>.dmg` from Releases.
2. Open the DMG and drag `NextEveryThing.app` to `Applications`.
3. Launch the app, open Settings, and select the locations to index.

The current community build is ad-hoc signed and not Apple-notarized. If Gatekeeper blocks the first launch, Control-click the app in Finder, choose **Open**, and confirm. Protected locations remain subject to macOS privacy controls; grant Full Disk Access only if you want those locations indexed.

## Search syntax

Searches match normalized filenames and full paths. Matching is case-, width-, and diacritic-insensitive.

| Goal | Query | Notes |
|---|---|---|
| Literal substring | `architecture` | Matches a name or path containing the term |
| Multiple conditions | `annual report` | Space-separated terms use AND semantics |
| Explicit AND | `*.pdf AND architecture` | `&&`, `并且`, and `并且包含` are also accepted |
| File extension | `*.pdf` or `\*.pdf` | `*` matches any sequence |
| Single-character glob | `report-?.pdf` | `?` matches one character |
| Mixed glob | `architecture\*.pdf` | Fixed text and wildcards can be combined |
| Regular expression | `regex:^report-[0-9]+\.pdf$` | True regex queries require the `regex:` prefix |

Examples:

```text
*.pdf architecture
\*.pdf 并且包含 基础架构
regex:^architecture.*\.pdf$
```

Invalid regular expressions are reported before a search starts. The result-filter field supports the same syntax and filters the currently displayed page without another database query. Press <kbd>⌘</kbd><kbd>F</kbd> to focus it.

## Export checked files

Each regular-file result has an export checkbox. Row focus is independent: Open, Reveal in Finder, and Copy Path act only on the focused row, while export uses the checked files. Directory rows cannot be checked.

Select-all reflects the unchecked, mixed, or checked state of the regular files currently visible after result filtering. It selects only the current snapshot; files arriving later during a progressive search remain unchecked. Changing the main query or history page clears focus and checks, and filtering removes checks that are no longer visible.

**Export checked files…** copies every checked file directly into one selected directory without recreating its source folders. Existing files, directories, and symbolic links are never overwritten or removed. Name collisions use ascending suffixes such as `report.pdf`, `report (1).pdf`, and `report (2).pdf`. Export continues after individual failures and reports the final counts.

## Index locations

Settings offers common locations, the home directory, mounted volumes, and the whole Mac as checkboxes. Nested selections are automatically collapsed so the same subtree is not scanned twice.

Independent roots can be queried concurrently. For example, if a large `Workspace` tree should be its own partition, select it and other sibling locations instead of selecting their common parent.

Index data is stored locally at:

```text
~/Library/Application Support/NextEveryThing/index.sqlite3
```

Existing MyEverything and SwiftFind indexes are discovered for upgrade compatibility. Removing the application does not silently delete user index data.

## How it works

```text
Selected roots
  -> persistent scan queue (up to 4 workers)
  -> one SQLite WAL writer
  -> normalized path table + FTS5 trigram candidates
  -> FSEvents incremental maintenance

Query
  -> parser (literal / glob / AND / regex)
  -> exact root partitions (up to 3 read-only workers)
  -> keyset-paged candidates
  -> authoritative LIKE or regex verification
  -> progressive, deduplicated results (up to 500)
```

FTS5 is only a candidate accelerator: every candidate is verified with the complete glob, literal, or regex expression so acceleration does not change query correctness. One WAL database, bounded worker counts, 8 MiB reader page caches, a 500-result cap, and an `8 × 500` session-history cap keep resource use under control.

For the full architecture and development process, see the [development guide](docs/NextEveryThing-Development-Guide.md).

## Performance

Representative Apple Silicon release measurements for 1.0.6:

| Workload | Result |
|---|---:|
| 1,000,000 synthetic records: build and incremental FTS maintenance | 34.516 s |
| 1,000,000-record warm trigram query | 0.487 ms |
| Local filtering of 500 displayed results | 0.402 ms |
| Real `~/workspace`, 1,326,839 entries: cold scan and index | 189.861 s |

Synthetic database insertion is not a promise that every real disk can be cold-indexed in under one minute. APFS traversal, permissions, package count, and the number of small directories dominate a real scan. Normal launches reuse the ready index; FSEvents then maintains changes incrementally.

## Build from source

Requirements:

- macOS 13 or later
- Xcode with the Swift 5.10 toolchain
- SQLite3 (provided by macOS)

```bash
git clone https://github.com/linshengdang/NextEverything.git
cd NextEverything
swift build
swift run NextEveryThing
```

Run tests and create a release DMG:

```bash
xcrun swift test
swift build -c release
./scripts/build-dmg.sh
./scripts/verify-dist.sh
```

`Config/VERSION` is the single version source. Developer ID signing and notarization are optional release steps configured through the build script; the default local package uses ad-hoc signing.

## Project layout

```text
Sources/NextEveryThing/       SwiftUI application and state coordination
Sources/SwiftFindCore/        Query parser, scanner, FSEvents, SQLite and search engine
Tests/SwiftFindCoreTests/     Correctness, concurrency and regression tests
openspec/                     Discovery-first product specifications
docs/                         Architecture and development guide
scripts/                      App, DMG and distribution verification scripts
```

## Contributing

Issues and pull requests are welcome. User-visible behavior, architecture, or performance-policy changes use the repository's discovery-first OpenSpec workflow before implementation. Read [CONTRIBUTING.md](CONTRIBUTING.md) for setup, test, and proposal guidance.

Please use [GitHub private vulnerability reporting](https://github.com/linshengdang/NextEverything/security/advisories/new) when it is available. See [SECURITY.md](SECURITY.md) for the fallback process.

## License

NextEveryThing is available under the [MIT License](LICENSE).

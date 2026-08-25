# Tasks

## 1. Planning Review

- [x] 1.1 Review idea, discovery, requirement, technology-selection, spec, design, acceptance, and confirm apply is ready.
- [x] 1.2 Validate the project-local `discovery-driven` schema.

## 2. Project Foundation

- [x] 2.1 Create `Package.swift` with SwiftFindCore, SwiftFind executable, and tests for macOS 13+.
- [x] 2.2 Add the source/test directory structure, Info.plist template, `.gitignore`, and Chinese README.
- [x] 2.3 Add application and DMG build/verification scripts with safe temporary staging and non-zero failure behavior.

## 3. Core Index

- [x] 3.1 Implement `IndexedItem`, path normalization, display metadata, and `SearchQuery` folding/escaping.
- [x] 3.2 Implement `SQLiteIndexStore` schema v1, WAL setup, actor ownership, transactions, upsert, delete, count, root states, and ranked parameterized search.
- [x] 3.3 Implement root set normalization/deduplication and injectable UserDefaults persistence.
- [x] 3.4 Implement background `FileScanner` with batching, cancellation, metadata extraction, package/symlink boundaries, and non-fatal error reporting.
- [x] 3.5 Implement FSEvents wrapper and pure event coalescing/full-rescan decision logic.

## 4. Application and UI

- [x] 4.1 Implement `AppModel` startup, database error state, search generation/debounce, roots, scan tasks, watcher lifecycle, incremental calibration, status, and counts.
- [x] 4.2 Implement native system operations: choose directory, open, reveal in Finder, copy path, and stale-result cleanup.
- [x] 4.3 Implement the SwiftUI main window with focused search, onboarding empty state, result table, status/footer, keyboard selection, double-click, toolbar, and context menu.
- [x] 4.4 Implement Settings root management, privacy/Full Disk Access explanation, reindex action, and app menu commands.

## 5. Automated Tests

- [x] 5.1 Add query parsing, normalization, and literal LIKE escaping tests.
- [x] 5.2 Add root normalization, boundary-safe deduplication, and preference persistence tests.
- [x] 5.3 Add SQLite schema, upsert, search semantics/ranking/limit, root deletion, subtree deletion, stale item, and reopen tests.
- [x] 5.4 Add temporary-directory scanner and symlink-boundary tests.
- [x] 5.5 Add event coalescing and full-rescan flag tests.
- [x] 5.6 Add the opt-in/controlled 100,000-row query performance test and record actual timing.

## 6. Build and Distribution

- [x] 6.1 Run `swift test`, fix failures and ensure release compilation has no blocking diagnostics.
- [x] 6.2 Build `dist/SwiftFind.app`, validate Info.plist and verify ad-hoc signature.
- [x] 6.3 Build the versioned DMG and verify its mounted contents and Applications link.

## 7. Manual Acceptance and Review

- [x] 7.1 Launch the built app and verify initial empty state, search focus, directory addition, background progress, results, settings, and system-adaptive layout.
- [x] 7.2 Index a controlled temporary directory and verify FSEvents create, rename, and delete convergence without manual reindex.
- [x] 7.3 Verify keyboard/double-click open, Finder reveal, copy path, and stale-result cleanup without destructive file operations.
- [x] 7.4 Review implementation against spec, design, and every acceptance criterion; document remaining non-blocking limitations in README.
- [x] 7.5 Re-run OpenSpec schema/status validation and mark every completed task.

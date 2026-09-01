# Acceptance Criteria

## Automated Tests

1. A nested regular file is copied directly to the destination basename without source directories.
2. Two same-basename inputs produce the original name and ` (1)` in input order.
3. Existing original and suffixed targets remain unchanged while the next suffix is used.
4. Multi-extension, extensionless and dotfile names follow the documented suffix rule.
5. Existing target directories and symbolic links are preserved and cause suffix allocation.
6. A source already inside the destination produces a suffixed copy without changing itself.
7. Directories are skipped while regular files continue.
8. A missing source records a failure without stopping later valid files.
9. Sources outside the declared root, source links and source-parent links are rejected.
10. An indexed file that has become a directory is not recursively copied.
11. Concurrent exporters publish distinct names without overwriting.
12. Staging directories are removed after success and ordinary failure.
13. Debug and release builds complete without warnings.
14. Version source reports 1.0.8.

## Manual UI Checks

1. Focus rows and verify open, reveal, copy path, toolbar, context menu and application commands still use one focused row.
2. Check several files and focus other rows; checkmarks remain intact.
3. Verify file checkbox, disabled directory checkbox and checked-file count.
4. Verify select-all off, mixed and on states and their click behavior.
5. Select all during progressive search and verify later results are not auto-checked.
6. Filter results and verify hidden checks are removed; switch live/history contexts and verify focus/checks clear.
7. Export nested same-name files and confirm flat output with sequential suffixes.
8. Export twice and confirm later runs add suffixes without changing earlier files.
9. Delete a checked source before export and confirm stale-index reconciliation while remaining files continue.

## Completion Criteria

- OpenSpec strict validation reports zero errors and warnings.
- Focused exporter checks cover flat paths, naming, continuation, links and concurrency.
- Debug/release builds and `git diff --check` pass.
- Full XCTest runs with a complete Xcode toolchain; if only Command Line Tools are installed, the documented `no such module 'XCTest'` limitation is recorded and equivalent smoke checks are run.
- `Config/VERSION` and the generated App report 1.0.8.

## Verification Results (2026-09-01)

- Debug and release SwiftPM builds passed after the final implementation and review fixes.
- The focused smoke runner passed flat output, sequential suffix allocation, existing-content preservation, dotfile naming, missing-source continuation, source/source-parent link rejection, occupied target links and concurrent exclusive publication; 20 repeated iterations passed.
- `FileExporterTests.swift` parsed successfully, but complete XCTest execution remains blocked because the active Command Line Tools installation does not provide the XCTest module (`no such module 'XCTest'`).
- `git diff --check` passed.
- OpenSpec strict validation reported zero errors and zero warnings.
- `dist/NextEveryThing.app` was rebuilt as version 1.0.8, arm64, with valid ad-hoc signing.
- `dist/NextEveryThing-1.0.8.dmg` was built as a 2,152,578-byte UDZO compressed read-only image with SHA-256 `a498419733317fa5f433eaa2e45783ea63f8f890ab4ce7f2db96afb4d8c2ba0e`; mounted-image verification confirmed `NextEveryThing.app`, the `/Applications` link, version 1.0.8, arm64 architecture and valid ad-hoc signing.
- Manual UI scenarios remain to be performed with the built application.

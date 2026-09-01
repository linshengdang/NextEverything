# Acceptance Criteria

## Automated Tests

1. A nested regular file is copied with contents intact under its path relative to `rootPath`.
2. An existing target is not overwritten and is counted as skipped.
3. Selected directories are skipped while regular files continue.
4. A missing source records a failure without stopping later valid files.
5. A source outside its declared root is rejected.
6. Source and target resolving to the same existing item are skipped.
7. A symbolic-link component below the destination is rejected without writing outside.
8. A source symbolic link is rejected without creating an exported link.
9. Two roots mapping to the same relative target preserve the first and skip the second.
10. An indexed file that has become a directory is not recursively copied.
11. Debug and release builds complete without warnings.
12. Version source reports 1.0.7.

## Manual UI Checks

1. Single-select a row and verify open, reveal, copy path, toolbar and application commands still work.
2. Command/Shift-select multiple rows and verify the selection/counts update and global single-item commands disable.
3. Use “全选当前结果” and “清空选择”.
4. Select all during progressive search and verify later results are not auto-selected.
5. Filter results and verify hidden selections are removed; switch live/history contexts and verify selection clears.
6. Export a nested partial selection and confirm relative structure.
7. Export twice and confirm the second run skips existing files without changing them.
8. Delete a selected source before export and confirm stale-index warning/reconciliation while remaining files continue.
9. Mix files/directories and confirm the summary counts.

## Completion Criteria

- OpenSpec strict validation reports zero errors and warnings.
- Focused exporter checks cover path, collision, continuation and link policies.
- Debug/release builds and `git diff --check` pass.
- Full XCTest runs with a complete Xcode toolchain; if only Command Line Tools are installed, the documented `no such module 'XCTest'` limitation is recorded and equivalent smoke checks are run.
- `Config/VERSION` is 1.0.7.

## Verification Results (2026-09-01)

- Debug and release builds passed after final code and version changes.
- Export smoke runner passed structure preservation, no-overwrite, per-item continuation, destination-link rejection, source-link rejection and concurrent exclusive publication; 20 repeated iterations passed.
- `git diff --check` passed after final changes.
- OpenSpec strict validation reported zero errors and zero warnings.
- Full XCTest was blocked because the active developer directory is Command Line Tools and does not provide the XCTest module. The repository guide documents this toolchain limitation.
- Manual UI scenarios remain to be performed with the built application.

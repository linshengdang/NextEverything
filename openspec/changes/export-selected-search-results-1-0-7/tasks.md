# Tasks

## 1. Planning Review

- [x] 1.1 Record stable-version constraints, visible-result selection semantics, relative structure and skip-existing policy.

## 2. Core Exporter

- [x] 2.1 Add Foundation-only export report and serial exporter to SwiftFindCore.
- [x] 2.2 Validate root-relative paths, live source type and static symbolic-link boundaries.
- [x] 2.3 Stage copies on the target volume and publish with exclusive no-overwrite behavior.
- [x] 2.4 Continue after individual failures and return copied/skipped/failed counts.

## 3. Selection and UI

- [x] 3.1 Replace result single-selection state with a Set and retain single-item compatibility.
- [x] 3.2 Reconcile selection across query, history, filtering and progressive search updates.
- [x] 3.3 Add current-result all-select, clear, counts and export controls.
- [x] 3.4 Add directory-only NSOpenPanel orchestration and result summaries.
- [x] 3.5 Reuse existing stale-path validation before export.

## 4. Tests and Version

- [x] 4.1 Add focused temporary-filesystem exporter tests.
- [x] 4.2 Add direct smoke verification for structure, collisions, continuation and links.
- [x] 4.3 Update `Config/VERSION` to 1.0.7.

## 5. Final Verification

- [ ] 5.1 Run complete XCTest with a full Xcode toolchain; current Command Line Tools environment lacks XCTest.
- [x] 5.2 Rerun debug/release builds and `git diff --check` after final changes.
- [ ] 5.3 Run manual UI checks for single/multi selection and directory export.
- [x] 5.4 Strictly validate this OpenSpec change and synchronize acceptance evidence.

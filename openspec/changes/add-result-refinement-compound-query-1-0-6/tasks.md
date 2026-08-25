# Tasks

## 1. Planning Review

- [x] 1.1 Review all discovery-driven artifacts, delta spec and acceptance boundaries before application code changes.

## 2. Compound Query Core

- [x] 2.1 Add guarded standalone AND connector removal to ordinary SearchQuery parsing.
- [x] 2.2 Preserve escaped glob, combined glob, literal and true-regex behavior.
- [x] 2.3 Add parser tests for user examples, all connectors and connector edge cases.

## 3. Bounded Result Matcher

- [x] 3.1 Add a precompiled IndexedItem matcher with ordinary, glob and regex parity.
- [x] 3.2 Add name/path, normalization, wildcard, literal and invalid-regex matcher tests.
- [x] 3.3 Add a 500-value bounded filtering diagnostic.

## 4. Root Completeness Recovery

- [x] 4.1 Require a path/root root-item marker when evaluating ready configured roots.
- [x] 4.2 Add ready-complete, ready-zero, ready-partial and missing-state regression tests.

## 5. App and UI Integration

- [x] 5.1 Add transient filter/matcher/error/base-visible result state to AppModel.
- [x] 5.2 Clear filters on primary query and history transitions while preserving live/history arrays.
- [x] 5.3 Add result filter bar, counts, validation, clear, Command-F and filtered-empty UI.
- [x] 5.4 Ensure table selection and file actions resolve against filtered results.
- [x] 5.5 Update main search/filter syntax guidance.

## 6. Release and Verification

- [x] 6.1 Update version and documentation to NextEveryThing 1.0.6.
- [x] 6.2 Run all non-optional tests and the opt-in million-row benchmark.
- [x] 6.3 Build debug/release and resolve warnings/regressions.
- [x] 6.4 Strictly validate OpenSpec and review acceptance criteria.
- [x] 6.5 Build, mount and inspect `NextEveryThing-1.0.6.dmg` without launching it.
- [x] 6.6 Record package size/SHA-256 and complete the checklist.

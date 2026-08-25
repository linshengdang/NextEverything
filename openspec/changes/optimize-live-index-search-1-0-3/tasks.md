# Tasks

## 1. Planning Review

- [x] 1.1 Review idea, discovery, requirement, spec, technology selection, acceptance, and design artifacts.

## 2. Index Lifecycle

- [x] 2.1 Add resumable scan generations while preserving force-rebuild behavior.
- [x] 2.2 Make identical same-generation conflict upserts no-ops.
- [x] 2.3 Exclude the active database directory from full scans and event plans.
- [x] 2.4 Reorder watcher startup and de-duplicate automatic scan requests, including one critical-event follow-up.
- [x] 2.5 Increase the bounded scanner batch default to 32,768 and retain automatic incremental reconciliation.

## 3. Progressive Search

- [x] 3.1 Add rowid-keyset `SearchPage` support for literal, glob, and regex queries.
- [x] 3.2 Publish a 40-row first page and 100-row continuation pages up to 500.
- [x] 3.3 Add generation guards, interruption, de-duplication, and search-priority status text.

## 4. Login Launch and Release UI

- [x] 4.1 Link ServiceManagement and add login-item registration/state handling.
- [x] 4.2 Add the login-launch checkbox and approval/error feedback to settings.
- [x] 4.3 Update all release metadata and documentation to NextEveryThing 1.0.3.

## 5. Tests

- [x] 5.1 Add resume and unchanged-upsert tests.
- [x] 5.2 Add scanner and event exclusion tests.
- [x] 5.3 Add keyset continuity, matching, cancellation, and optional page-latency tests.
- [x] 5.4 Run the complete debug and release test suites and fix regressions.

## 6. Verification and Packaging

- [x] 6.1 Review behavior against every acceptance criterion without modifying the running installed process or live database.
- [x] 6.2 Build and inspect `NextEveryThing-1.0.3.dmg`.
- [x] 6.3 Record package size and SHA-256, then complete the OpenSpec checklist.

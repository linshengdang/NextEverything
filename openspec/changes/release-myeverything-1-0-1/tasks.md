# Tasks

## 1. Planning Review

- [x] 1.1 Review all artifacts and record glob-vs-regex, legacy migration, directory-list and 60-second performance defaults.

## 2. Version and Product Rename

- [x] 2.1 Add `Config/VERSION=1.0.1` and make every build/verify script consume the single source.
- [x] 2.2 Rename Swift executable target, app scene, bundle identity, icon resource, app/DMG/volume names and README to MyEverything.
- [x] 2.3 Implement legacy root defaults and legacy Application Support database resolution tests.

## 3. Search Modes

- [x] 3.1 Refactor SearchQuery for literal, glob (`*`, `?`, escaped examples) and `regex:` modes.
- [x] 3.2 Add safe bound LIKE conversion, regex validation and exact-three-character required trigram generation.
- [x] 3.3 Register cached ICU regex SQLite function and implement cancellable regex query path.
- [x] 3.4 Migrate schema v2→v3 detail-none FTS and update literal/glob candidate SQL.
- [x] 3.5 Add semantic, invalid-pattern, migration, performance and cancellation tests.

## 4. Directory Selection

- [x] 4.1 Implement IndexLocationCatalog for whole Mac, home, standard folders, workspace, mounted volumes and legacy roots.
- [x] 4.2 Add AppModel selection/coverage APIs and preserve RootSet/FSEvents/index cleanup behavior.
- [x] 4.3 Replace manual-import Settings UI with checkbox list and update onboarding/menu copy.
- [x] 4.4 Add catalog, coverage and selection tests.

## 5. Cold Index Performance

- [x] 5.1 Add path-only IndexedItem construction and 16,384 default FileScanner batches.
- [x] 5.2 Defer empty-database FTS rebuild until all initial root scans finish.
- [x] 5.3 Add fast scanner metadata/boundary tests and multi-root single-rebuild tests.
- [x] 5.4 Run 100k and 1m synthetic release benchmarks, profile and fix regressions.
- [ ] 5.5 Run current configured roots cold release benchmark and prove ≤60 seconds.

## 6. Verification and Distribution

- [ ] 6.1 Run all XCTest and manual UI checks for name/version, location toggles, glob/regex and upgrade state.
- [x] 6.2 Validate OpenSpec and scan distribution inputs for unintended old name/version references.
- [x] 6.3 Build, sign and mount-check `MyEverything-1.0.1.dmg`; record SHA-256.
- [x] 6.4 Update README with syntax, migration, location and measured performance details.

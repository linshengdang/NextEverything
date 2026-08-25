# Tasks

## 1. Planning Review

- [x] 1.1 Review naming, 1.0.2 versioning, dual legacy migration, unchanged features and distribution scope.

## 2. Product Rename

- [x] 2.1 Update Config/VERSION, Package target, source directory/app scene, Info.plist and bundle identity.
- [x] 2.2 Rename icon assets/resources and all app/DMG/volume build script paths.
- [x] 2.3 Update UI copy, logging subsystem, README and distribution verification for NextEveryThing.

## 3. Upgrade Compatibility

- [x] 3.1 Extend RootPreferences to accept ordered MyEverything and SwiftFind legacy defaults.
- [x] 3.2 Extend IndexStorage priority to NextEveryThing, MyEverything, then SwiftFind.
- [x] 3.3 Add preference/database priority and non-overwrite tests.

## 4. Verification and Distribution

- [x] 4.1 Run full XCTest and fix failures.
- [x] 4.2 Scan release inputs for unintended old product name/version residues.
- [x] 4.3 Build release app/DMG and verify plist, arm64, icon, signature and read-only mount contents.
- [x] 4.4 Record review, DMG SHA-256 and OpenSpec completion.

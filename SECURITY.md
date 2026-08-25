# Security Policy

## Reporting a vulnerability

Please do not disclose a suspected vulnerability in a public issue. Use [GitHub private vulnerability reporting](https://github.com/linshengdang/NextEverything/security/advisories/new) when the form is available and include:

- the affected version;
- macOS and hardware details;
- reproduction steps or a minimal proof of concept;
- the expected and observed impact;
- any suggested mitigation.

Do not include unrelated private filenames, filesystem contents, or a user's index database. A maintainer will acknowledge a complete report as soon as practical and coordinate remediation and disclosure through the private advisory.

If private vulnerability reporting is not yet enabled, open a public issue containing no vulnerability details and ask the maintainer to establish a private contact channel.

## Security model

NextEveryThing is a local filename indexer. It does not require an account, send analytics, upload paths, or read file contents. It runs with the permissions of the current macOS user and does not install a privileged daemon.

Index data contains filenames and full paths and should therefore be treated as private user data. It is stored under the user's Application Support directory and is not intended to be shared.

Community DMG builds may be ad-hoc signed and not notarized. Verify release hashes when provided and download artifacts only from this repository's Releases page.

<!-- Release-notes template for RemoteKey versioned releases (vX.Y.Z).
     Filled in automatically by .github/scripts/build-release-notes.py.
     Placeholders: VERSION, REPO, SUMMARY, WHATS_NEW, IMPROVEMENTS,
     BUG_FIXES, CHANGELOG_URL.
     - SUMMARY: "N changes since vPREV." (or "No code changes since
       vPREV." / "First versioned release." when there is no previous
       version tag).
     - The three change sections are filled from the commits between the
       previous version tag and HEAD. This repo has no pull requests, so
       GitHub's --generate-notes would come back empty — the changelog
       comes from commits. Keyword rules: fix/bug/perbaiki -> Bug Fixes;
       add/new/feature/fitur/tambah -> What's New; anything else ->
       Improvements. Empty sections are removed from the final body.
       Every entry links to its commit, so the categorisation is
       checkable.
     - CHANGELOG_URL is the compare link to the previous version tag;
       the whole Full Changelog section is removed for the first
       versioned release (no previous version tag exists).
     - Downloads lists only assets actually attached to the release
       (the IPA). The Mac server is not a release asset; it is
       installed from the tagged tree. -->

{{SUMMARY}}

## What's New

{{WHATS_NEW}}

## Improvements

{{IMPROVEMENTS}}

## Bug Fixes

{{BUG_FIXES}}

## Downloads

- **iPhone / iPad** — `remotekey-unsigned.ipa` (attached below). Unsigned: sideload it with a tool of your choice (e.g. AltStore, Sideloadly) or build it yourself in Xcode — see [BUILDING.md](https://github.com/{{REPO}}/blob/v{{VERSION}}/BUILDING.md).
- **Mac server** — not a release asset. Install from this tag with the one-liner in the [README](https://github.com/{{REPO}}/blob/v{{VERSION}}/README.md#quick-start), or browse the server files at [`server/`](https://github.com/{{REPO}}/tree/v{{VERSION}}/server).

## Compatibility

- iPhone: iOS 16.0 or later
- iPad: iPadOS 16.0 or later
- Mac server: macOS with Python 3 and pyobjc-framework-Quartz

## Installation Notes

- The IPA is **unsigned**: sideload it, or build it yourself in Xcode (see [BUILDING.md](https://github.com/{{REPO}}/blob/v{{VERSION}}/BUILDING.md)).
- Install the Mac server with the one-liner in the [README](https://github.com/{{REPO}}/blob/v{{VERSION}}/README.md#quick-start). The first WiFi connection needs the 6-digit pairing code printed by the server; USB tethering pairs automatically.
- RemoteKey cannot unlock your Mac at the login screen — the server starts after login.

## Full Changelog

{{CHANGELOG_URL}}

<!-- Rolling-release notes for the `latest` pre-release. Refilled on
     every CI run by the "Publish rolling release" step. Placeholders:
     VERSION (MARKETING_VERSION from project.yml), REPO. -->

Rolling build from `main` — rebuilt on every push. This is a pre-release and may contain unreleased changes.

- **Current version:** v{{VERSION}} (from `project.yml`)
- **iPhone / iPad** — `remotekey-unsigned.ipa` (attached below). Unsigned: sideload it with a tool of your choice (e.g. AltStore, Sideloadly) or build it yourself in Xcode — see [BUILDING.md](https://github.com/{{REPO}}/blob/main/BUILDING.md).
- **Mac server** — install from `main` with the one-liner in the [README](https://github.com/{{REPO}}#quick-start).

**Compatibility:** iOS 16.0 or later; iPadOS 16.0 or later; Mac server needs Python 3 and pyobjc-framework-Quartz.

For the latest stable version, see the [v{{VERSION}} release](https://github.com/{{REPO}}/releases/tag/v{{VERSION}}).

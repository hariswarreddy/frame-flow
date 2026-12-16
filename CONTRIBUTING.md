# Contributing to Frameflow

Open an issue for a bug or proposed feature. Include your macOS version, Mac architecture, and steps to reproduce when relevant. Use shareable sample media and remove personal paths or metadata from logs.

1. Follow the build steps in the [README](README.md).
2. Keep changes scoped to the active development phase.
3. Run the shared Frameflow scheme's tests. For UI changes, exercise the affected interaction on macOS.
4. Describe observed results, platform limitations, and any dependency or entitlement changes in the pull request.

Use SwiftUI and AppKit for the interface. Keep filesystem work, playback, and rendering off the main UI path. Send semantic state to SwiftUI and give rendering an independent update path.

Discuss new dependencies before adding them. Record the version, build configuration, and license implications in the pull request.

# Phase 1 implementation plan

1. Create a dependency-free Xcode application and shared scheme targeting macOS 14.
2. Set up SwiftUI scenes, native AppKit pickers, persisted preferences, and a dark library window.
3. Route picker and drop events through the same cancellable local-media intake service. Display the selection and surface unavailable items.
4. Define the playback boundary and document the future libmpv build and distribution strategy.
5. Add focused tests, build the application, and verify launch on the development Mac.

# Phase 4 implementation plan

1. Add an independent, serial FFmpeg thumbnail worker and bounded caches.
2. Connect the worker to timeline hover and visible queue rows. Extend folder navigation within the sandbox grants.
3. Persist local playback history and resume positions with read-only bookmarks.
4. Centralize window-scoped shortcuts and extend the existing libmpv command adapter for frame and subtitle controls.
5. Test the app and compare drop counters with Phase 3. Capture the three requested app states.

## Thumbnail pipeline

An in-process FFmpeg worker processes one request at a time. Timeline requests carry higher queue priority than queue-row requests and debounce pointer movement by 55 ms. Obsolete work is cancelled before opening media and during FFmpeg I/O and frame decoding. The decoder seeks near the requested timestamp using an independent demuxer and codec context and returns a frame at or shortly after that timestamp when available. Small RGBA images are capped at 224 × 126 for the timeline and 144 × 81 for queue rows, including display-aspect and rotation handling. The worker uses codec-supported reduced-resolution decoding when appropriate and scales the result with libswscale. Some codecs require a source-resolution software decode before scaling. [FFmpeg seeking API](https://ffmpeg.org/doxygen/trunk/group__lavf__decoding.html)

The cache key includes path, file system device and inode when reported, file size, modification date, time bucket and requested dimensions. The in-memory LRU accounts for decoded image bytes and has a 24 MiB budget. The disk cache uses JPEG and duration records, a 160 MiB allocation estimate, a 4,096-entry ceiling and least-recently-used eviction. Clearing the setting removes both tiers. Preview work uses separate file handles and sends no seek or pause commands to the playback client.

## Queue, bookmarks and shortcuts

Folder scans run off the main thread. Opening a file attempts its parent; when sandbox access is narrower than the directory, the queue offers the explicit Open Folder grant. Search and sort act on the queue, and queue rows fetch previews and duration as they appear. Shuffle, repeat and autoplay are session controls. App-local history uses an atomic, capped JSON file and read-only bookmarks, with updates at ten-second intervals and on playback and application lifecycle transitions. A renamed item can be resolved when its bookmark tracks it; missing or inaccessible items show a recovery message and can be removed. [Apple sandbox file access](https://developer.apple.com/documentation/Security/accessing-files-from-the-macos-app-sandbox)

The shortcut catalog feeds the live reference, native application menu bindings and a single window-scoped event monitor. Frame stepping and subtitle commands use the existing libmpv queue. Backward frame stepping depends on the file's timestamps and seeking behavior. Subtitle scaling applies to scalable tracks; embedded styling and bitmap subtitles can limit the result. [mpv commands and properties](https://mpv.io/manual/master/)

## Verification and measured performance

The arm64 app was tested on the M2 Pro MacBook Pro with macOS 27.3, Xcode 27.3, libmpv 0.42.0 and FFmpeg 9.1. The live UI test used the native folder picker, rapidly moved across the timeline, checked the preview in fullscreen, filtered the queue with keyboard focus in the search field, and reopened a video at the saved position after relaunch. Hosted tests covered cache reuse and invalidation, cancellation, missing files, frame stepping, external SRT files, subtitle delay and scale, and repeated seeking and temporary rate restoration. App-window screenshots are in `.build/phase4-screenshots`.

| Sample | Observed result |
| --- | --- |
| Directory recommendation scan | 1,401 eligible synthetic entries in 128 ms, including asynchronous intake and natural sorting |
| MP4 and MKV cache misses | 16.5 ms of extraction time combined, with an already running app |
| Two cache misses during 1.5× playback | 63 ms wall, 72 ms process CPU, about 5.7 MiB rise in sampled RSS |
| Two cache misses during 2× playback | 64 ms wall, 71 ms process CPU, about 3.4 MiB rise in sampled RSS |
| libmpv video-output and decoder drops | 0 / 0 at both rates. The Phase 3 baseline also reported 0 / 0 with its short 1080p fixture. |

CPU and RSS are measurements of the entire app and include playback, rendering, and test execution. RSS is sampled before and after each pair of requests. These samples do not establish peak memory use, battery impact, or steady-state behavior on long sessions or other machines.

## Files

| Area | Files |
| --- | --- |
| Xcode configuration and grants | `project.pbxproj`, `Frameflow.entitlements` |
| Application and shortcuts | `FrameflowApp.swift`, `PlayerWindow.swift`, `ShortcutManager.swift`, `SettingsView.swift` |
| Media services | `MediaIntake.swift`, `MediaPicker.swift`, `ThumbnailService.swift`, `Native/FrameflowThumbnail.c`, `Native/FrameflowThumbnail.h`, `PlaybackHistory.swift` |
| Player interface | `LibraryModel.swift`, `LibraryView.swift`, `QueueSidebar.swift`, `HistorySections.swift`, `TimelinePreview.swift`, `PlaybackHUD.swift`, `PlaybackPane.swift`, `PlayerChrome.swift` |
| Existing playback adapter | `PlaybackEngine.swift`, `MPVPlaybackEngine.swift`, `PlaybackModel.swift`, `Native/FrameflowMPV.h` |
| Tests and documentation | `MediaNavigationTests.swift`, `FrameflowUITests.swift`, `README.md`, `dependencies-and-licensing.md`, `phase-4.md` |

The final run passed all 19 tests, including the nine Phase 3 tests. Xcode launched the desktop app for both live UI tests, and the built app was opened again after the suite.

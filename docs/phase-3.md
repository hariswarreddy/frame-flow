# Phase 3 implementation plan

1. Build a windowed player composition with welcome, video and music states around the existing drawable.
2. Add playback chrome, navigation, fine-grained rate selection, and scoped AppKit keyboard and fullscreen handling.
3. Load metadata and artwork only for the active file. Separate timeline updates from the rest of the interface.
4. Run the playback regression suite, exercise the player during interface changes, and capture the three live window states.

## Interface

The welcome window uses a custom Frameflow mark alongside the existing native picker and drop intake. The player mounts one AppKit video view and layers SwiftUI playback controls over it. The control bar fades independently of the video, and queue expansion changes the drawable size without recreating it. The HUD remains visible while paused or pinned by an interaction. Reduced Motion removes its fade.

The playback model publishes time and transport state separately so timeline updates stay local to the scrubber. Music artwork and metadata are fetched for the selected file with asynchronous AVFoundation access and a bounded ImageIO decode. Files outside AVFoundation's metadata support still play through libmpv and can use filename and waveform defaults.

The shortcut monitor is specific to the player window. It yields to editing, focused controls, modal panels, native menu tracking, and VoiceOver. Native fullscreen handles the window transition. Holding R increases the rate up to 4×, and key release or window focus loss restores the previous value.

## Verification

Use the shared Frameflow scheme with Xcode XCTest in a logged-in macOS desktop session. The UI test opens a generated fixture folder through the native picker and attaches app-window PNGs for the welcome, video, and music states. The attached media and cover art are synthetic test fixtures generated locally by the test target.

The hosted suite uses the same 1080p30 H.264 fixture as Phase 2 for the 1×, 1.5×, and 2× comparison. A longer copy continues through 680 × 460 and 1040 × 640 window sizes, queue transitions and native fullscreen entry and exit. The test asserts that the drawable instance survives, the media clock advances, the output presents additional frames, and fine speed changes and a paused seek succeed.

The test machine is an M2 Pro MacBook Pro on macOS 27.3, running Xcode 27.3 and libmpv 0.42.0. Both the Phase 2 baseline and the Phase 3 samples reported zero video-output drops and zero decoder drops. These are short local fixtures, and the counters do not cover compositor misses, power use, or long-session behavior.

All six original tests and two new hosted tests passed. The separate live UI test passed the native folder picker, pause, queue collapse, video double-click into fullscreen, Escape to exit, 1.5× preset and reset, and Next navigation to a tagged MP3. The runtime check observed 7 to 100 cumulative frame presentations with zero drops reported before and after the interface changes. The live test captured the welcome screen, paused video, and playing music. The captured images are exported to `.build/phase3-screenshots` for this verification run.

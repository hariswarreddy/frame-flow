# Frameflow

Frameflow is a native, offline macOS video and music player in development. It plays local audio and video through libmpv, with native transport, rate, volume, and track controls.

## Build and run

Use Xcode with Swift 6 and a macOS 14 or newer SDK. Install libmpv for development:

```sh
brew install mpv
```

The Xcode target defaults to the standard Homebrew prefix for its architecture. For a custom build, set `MPV_PREFIX=/path/to/prefix` with `include/mpv` and `lib/libmpv.dylib` underneath it. Tests also use FFmpeg with `libx264` to generate local media fixtures. Set `FRAMEFLOW_FFMPEG` to an alternate executable when building the test target if needed.

1. Open `Frameflow.xcodeproj` in Xcode.
2. Select the shared **Frameflow** scheme and **My Mac**.
3. Press **⌘R** to build and run.

From the repository root on an Apple Silicon Mac:

```sh
xcodebuild -project Frameflow.xcodeproj -scheme Frameflow \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Frameflow.app
xcodebuild -project Frameflow.xcodeproj -scheme Frameflow \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode test
```

The local app uses ad hoc signing. The app code targets macOS 14, but the tested Homebrew libmpv bottle was built for macOS 27.2. The effective runtime floor is determined by the linked libraries. See the [dependency strategy](docs/dependencies-and-licensing.md) for the future bundle layout.

## Open media

Use **Open File** (⌘O) or **Open Folder** (⇧⌘O), or drag local files and folders into the window. Folder selection lists recognized audio and video files directly inside the folder. Use **Frameflow → Settings** (⌘,) to include hidden files in future folder scans.

Opening a file starts playback. Opening a folder lists its media in the queue. The previous and next buttons follow the queue order. Collapse the queue from the title bar to give the video more space.

Move the pointer to reveal the video controls. They fade during playback and stay visible while paused or while you interact with them. The timeline commits a seek when you release it. The speed popover offers 0.05× steps between 0.25× and 4×, and the track popovers select embedded audio and subtitles. Music view uses embedded titles, artist, album, and cover art when AVFoundation exposes them.

| Shortcut | Action |
| --- | --- |
| Space | Play or pause |
| ← / → | Seek back or forward 10 seconds |
| ↑ / ↓ | Adjust volume by 5 percentage points |
| M | Mute or unmute |
| F or double-click video | Toggle native fullscreen |
| Escape | Exit fullscreen |
| Hold R | Temporarily increase speed, then restore the previous rate when released |

Player shortcuts yield to active controls, sheets, menus, text inputs, and VoiceOver.

See the [Phase 3 verification notes](docs/phase-3.md) for interface tests and the [Phase 2 verification notes](docs/phase-2.md) for the playback baseline.

## Source layout

| Path | Responsibility |
| --- | --- |
| `Frameflow/App` | SwiftUI scenes, lifecycle, and native menu commands |
| `Frameflow/Design` | Visual tokens and reusable controls |
| `Frameflow/Features/Library` | Library view and observable state |
| `Frameflow/Media` | AppKit picker and cancellable local media intake |
| `Frameflow/Playback` | Playback contracts, libmpv client, and native video surface |
| `Frameflow/Settings` | Settings scene and preferences |
| `FrameflowTests` | Media intake, settings, playback, and native window integration tests |
| `FrameflowUITests` | End-to-end native picker tests and app-window screenshots |

See [Contributing](CONTRIBUTING.md) and the [libmpv and licensing strategy](docs/dependencies-and-licensing.md).

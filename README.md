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

Opening a file starts playback. Opening a folder lists its media for you to choose. The timeline commits a seek when you release the slider. Use the speed menu for 0.25×–4× playback and the track menus to select embedded audio and subtitles.

See the [Phase 2 verification notes](docs/phase-2.md) for tested formats and performance measurements.

## Source layout

| Path | Responsibility |
| --- | --- |
| `Frameflow/App` | SwiftUI scenes, lifecycle, and native menu commands |
| `Frameflow/Design` | Visual tokens and reusable controls |
| `Frameflow/Features/Library` | Library view and observable state |
| `Frameflow/Media` | AppKit picker and cancellable local media intake |
| `Frameflow/Playback` | Playback contracts, libmpv client, and native video surface |
| `Frameflow/Settings` | Settings scene and preferences |
| `FrameflowTests` | Media intake, settings, and playback integration tests |

See [Contributing](CONTRIBUTING.md) and the [libmpv and licensing strategy](docs/dependencies-and-licensing.md).

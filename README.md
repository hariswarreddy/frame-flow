# Frameflow

Frameflow is a native, offline macOS video and music player in development. Phase 1 provides the library window, local media selection, and the application foundation.

## Build and run

Use Xcode with Swift 6 and a macOS 14 or newer SDK. The app's deployment target is macOS 14. Phase 1 uses system frameworks and requires no third-party packages.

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

The local app uses ad hoc signing. The deployment target and Intel support need runtime validation on those environments.

## Open media

Use **Open File** (⌘O) or **Open Folder** (⇧⌘O), or drag local files and folders into the window. Folder selection lists recognized audio and video files directly inside the folder. Use **Frameflow → Settings** (⌘,) to include hidden files in future folder scans.

The library identifies candidate media by filename extension and system type. Playback and codec validation are planned for later phases.

## Source layout

| Path | Responsibility |
| --- | --- |
| `Frameflow/App` | SwiftUI scenes, lifecycle, and native menu commands |
| `Frameflow/Design` | Visual tokens and reusable controls |
| `Frameflow/Features/Library` | Library view and observable state |
| `Frameflow/Media` | AppKit picker and cancellable local media intake |
| `Frameflow/Playback` | Playback engine and state contracts |
| `Frameflow/Settings` | Settings scene and preferences |
| `FrameflowTests` | Media intake and settings tests |

See [Contributing](CONTRIBUTING.md) and the [libmpv and licensing strategy](docs/dependencies-and-licensing.md).

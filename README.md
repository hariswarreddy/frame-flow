# Frameflow

Frameflow is a native, offline macOS video and music player in development. It plays local audio and video through libmpv, with native transport, rate, volume, and track controls.

## Build and run

Use Xcode with Swift 6 and a macOS 14 or newer SDK. Install libmpv for development:

```sh
brew install mpv ffmpeg
```

The Xcode target defaults to the standard Homebrew prefix for its architecture. For a custom build, set `MPV_PREFIX=/path/to/prefix` with `include/mpv` and `lib/libmpv.dylib` underneath it. Set `FFMPEG_PREFIX` for a custom FFmpeg installation with libavformat, libavcodec, libavutil, and libswscale. The tests use the FFmpeg executable with `libx264` to generate local fixtures. Set `FRAMEFLOW_FFMPEG` to an alternate executable when building the test target if needed.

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

## Standalone release candidate

Use the Apple Silicon release scripts to build the app, DMG and SHA-256 file. The packaged app includes its playback libraries. The effective macOS minimum is recorded in the packaged app's Info.plist. See the [build and install guide](docs/release.md).

Frameflow is licensed under [GPL-3.0-or-later](LICENSE). The candidate contains its dependency inventory and installed notices. See the [third-party notices](THIRD_PARTY_NOTICES.md) and [source distribution requirements](docs/dependencies-and-licensing.md).

## Open media

Use **Open File** (⌘O) or **Open Folder** (⇧⌘O), drag local files and folders into the window, or choose **Open With → Frameflow** in Finder after installing the app. Folder selection lists recognized audio and video files directly inside the folder. Use **Frameflow → Settings** (⌘,) to include hidden files in future folder scans.

Opening a file starts playback and attempts to list supported media from its parent folder. macOS grants access to the file chosen in the picker. If it restricts access to the rest of the folder, use **Open Folder** to authorize that folder. The queue can filter by filename or media type, sort by name, date or known duration, shuffle, repeat and autoplay. Collapse it from the title bar to give the video more space.

Move the pointer to reveal the video controls. Hover over the timeline for a frame preview. The seek commits when you release the slider. Music view uses embedded titles, artist, album and cover art when AVFoundation exposes them.

The welcome screen shows recent media and videos you can continue watching. Resume uses the last saved position for unfinished videos at least five seconds in and three seconds from the end, when duration is known. Remove individual history entries from the welcome screen or clear all history and the thumbnail cache from Settings.

## Audio Studio

Open **Audio Studio** from the playback bar, the **Playback** menu, or **⌘⇧A**. Choose a factory preset or save your own, adjust the ten-band equalizer, and configure dynamics, dialogue, normalization, tone, and audio delay. **Processing** bypasses the studio effects and caps playback volume at 100% for a neutral comparison. The EQ chart estimates the band settings at 48 kHz.

Volume stays within 0–100% until you explicitly enable amplification in the current output profile. Amplified playback is marked in orange and uses a digital peak limiter. Frameflow can follow the system output or select a device reported by libmpv. Assign each output to a speaker or headphone profile to restore its audio settings.

See the [Phase 5 notes](docs/phase-5.md) for the filter architecture, measurements, and supported output behavior.

## Keyboard shortcuts

Open the in-app reference with **⌘/**. Playback shortcuts yield to editing, focused controls, sheets, native menus, popovers and VoiceOver.

| Shortcut | Action |
| --- | --- |
| Space or K | Play or pause |
| ← or J / → or L | Seek back / forward 10 seconds |
| ⇧← / ⇧→ | Seek back / forward 30 seconds |
| ⌥← / ⌥→ | Seek back / forward 60 seconds |
| ⌘← / ⌘→ | Previous / next media |
| 0 through 9 | Seek to 0% through 90% |
| Comma / period | Previous / next video frame while paused |
| Hold R | Temporarily increase speed, then restore it on release |
| ↑ / ↓ | Adjust volume by five percentage points |
| M | Mute or unmute |
| A / ⇧A | Cycle audio tracks / open the audio selector |
| ⌘⇧A | Open Audio Studio |
| D / N | Toggle dialogue enhancement / Night Listening |
| C / ⇧C | Toggle / cycle subtitles |
| ⌘⇧S | Open an external subtitle file |
| G / H | Decrease / increase subtitle delay by 100 ms |
| ⇧G / ⇧H | Decrease / increase scalable subtitle size |
| [ / ] | Decrease / increase speed by 0.05× |
| ⇧[ / ⇧] | Decrease / increase speed by 0.25× |
| Backslash | Reset speed to 1× |
| F or double-click video | Toggle native fullscreen |
| Escape | Close the popover or exit fullscreen |
| ⌘O / ⌘⇧O | Open a file / folder |
| ⌘B / ⌘F | Toggle the queue / focus queue search |
| ⌘, / ⌘/ | Open settings / the keyboard shortcut reference |

See the [Phase 4 notes](docs/phase-4.md) for pipeline details, sandbox behavior and verification. Earlier comparisons are in the [Phase 2](docs/phase-2.md) and [Phase 3](docs/phase-3.md) notes.

## Source layout

| Path | Responsibility |
| --- | --- |
| `Frameflow/App` | SwiftUI scenes, lifecycle, and native menu commands |
| `Frameflow/Design` | Visual tokens and reusable controls |
| `Frameflow/Features/Library` | Library view and observable state |
| `Frameflow/Audio` | Audio Studio, DSP configuration, and Core Audio route monitoring |
| `Frameflow/Media` | Local media intake, FFmpeg previews, and on-device history |
| `Frameflow/Playback` | Playback contracts, libmpv client, and native video surface |
| `Frameflow/Settings` | Settings scene and preferences |
| `FrameflowTests` | Media intake, settings, playback, and native window integration tests |
| `FrameflowUITests` | End-to-end native picker tests and app-window screenshots |

See [Contributing](CONTRIBUTING.md) and the [libmpv and licensing strategy](docs/dependencies-and-licensing.md).

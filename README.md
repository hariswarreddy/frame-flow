<p align="center">
  <img src="docs/images/frameflow.png" alt="Frameflow blue app icon" width="112">
</p>

<h1 align="center">Frameflow</h1>

<p align="center">A native macOS player for watching local video and listening to music.</p>

<p align="center">
  <a href="https://github.com/hariswarreddy/frame-flow/releases"><img alt="Published GitHub releases" src="https://img.shields.io/github/v/release/hariswarreddy/frame-flow?include_prereleases"></a>
  <a href="LICENSE"><img alt="GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue"></a>
</p>

## Install on macOS

**Requires Apple Silicon and macOS 27.2 or later.** The DMG includes the playback runtime.

**v0.1.1 is unpublished.** The build is ad-hoc signed and has not been notarized by Apple. macOS Gatekeeper may block it on first launch. Public distribution is pending licensing review. [Draft release notes](docs/releases/v0.1.1.md) · [Source status](docs/dependencies-and-licensing.md)

The planned asset is [Frameflow-0.1.1-arm64.dmg (unpublished)](https://github.com/hariswarreddy/frame-flow/releases/download/v0.1.1/Frameflow-0.1.1-arm64.dmg). Once the prerelease is published, open the DMG, drag **Frameflow** to **Applications**, then open it from Applications. Open media with **⌘O**, drag files into the player, or use Finder’s **Open With** menu.

### Homebrew

The tap is staged locally. These commands apply once `hariswarreddy/homebrew-tap` and a supported artifact are published.

```sh
brew tap hariswarreddy/tap
brew trust --cask hariswarreddy/tap/frameflow
brew install --cask hariswarreddy/tap/frameflow
```

Review the cask before granting trust. Homebrew requires explicit trust for third-party casks. macOS still checks the downloaded app independently. [Homebrew tap trust](https://docs.brew.sh/Tap-Trust)

```sh
brew upgrade --cask frameflow
brew uninstall --cask frameflow
```

## Features

- **Video and music.** Watch in native fullscreen, select audio and subtitle tracks, and adjust playback from 0.25× to 4× with pitch correction.
- **Floating playback controls.** Drag the panel to reposition it. Play/Pause and 10-second seek buttons stay centered, with configurable auto-hide and automatic display sleep prevention during video playback.
- **Timeline previews and seeking.** Browse Retina previews without moving playback. The timeline holds the requested position while a seek completes.
- **Custom shortcuts.** Search, reassign and reset playback shortcuts in Settings.
- **Update checks.** Frameflow can check the public GitHub release list at startup. Use **Settings → Updates** to turn off automatic checks or include previews, and **Frameflow → Check for Updates** to check manually. Downloads open on GitHub.
- **Queue and history.** Browse nearby media, search the queue, and resume unfinished videos from local history.
- **Audio Studio.** Tune the ten-band EQ, use presets and dialogue enhancement, and save profiles for different outputs.

![Frameflow Audio Studio with its equalizer and enhancements](docs/images/audio-studio.png)

## Keyboard shortcuts

Open the in-app reference with **⌘/**. Use **Settings → Shortcuts** to search or customize bindings and **Settings → Playback** to change the default seek interval, speed, volume step and auto-hide behavior. Playback shortcuts yield to editing, focused controls, sheets, native menus, popovers and VoiceOver.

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

## Build from source

On an Apple Silicon Mac, install Xcode with Swift 6 and the playback dependencies for development.

```sh
brew install mpv ffmpeg
xcodebuild -project Frameflow.xcodeproj -scheme Frameflow \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Frameflow.app
```

You can also open `Frameflow.xcodeproj`, select the shared **Frameflow** scheme and **My Mac**, then press **⌘R**. For custom installations set `MPV_PREFIX` and `FFMPEG_PREFIX`. Tests that generate fixtures use an FFmpeg executable with libx264. Set `FRAMEFLOW_FFMPEG` to use an alternate executable. [Release build guide](docs/release.md)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for development and pull request guidance. Maintainers can follow the [distribution guide](docs/distribution.md) to review sources and stage tap updates.

## License and acknowledgments

Frameflow is licensed under [GPL-3.0-or-later](LICENSE). Playback and previews build on libmpv and FFmpeg. Their contributors and the other bundled components retain their own licenses and copyrights. [Third-party notices](THIRD_PARTY_NOTICES.md) · [Dependency review and source availability](docs/dependencies-and-licensing.md)

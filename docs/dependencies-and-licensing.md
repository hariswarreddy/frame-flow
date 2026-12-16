# Dependencies and licensing

Phase 1 builds against macOS system frameworks. The app bundle contains no redistributed third-party libraries. The Frameflow source license remains pending. This repository does not yet grant a project-wide open-source license. Select the license and add its full text before public distribution, once the intended native dependency builds have been audited.

## libmpv integration

Use a dedicated Clang module exposing the public `mpv/client.h`, `mpv/render.h`, and `mpv/render_gl.h` headers. Keep the wrapper and native linking settings inside a playback adapter that implements `PlaybackEngine`. Resolve the development library using `pkg-config` and document the chosen library version. Keep machine-specific library paths out of the shared project configuration.

Use libmpv's render API with OpenGL and CGL for the first macOS playback integration. Keep the render context and its callback lifecycle separate from command and state handling. Validate VideoToolbox decoding and Core Audio output with the selected libmpv build.

The app sandbox grants read-only access to user-selected files. Phase 1 holds temporary access during enumeration. The playback adapter will need access for the lifetime of an open file, and persistent history will need its own bookmark design.

## Binary distribution

A distributable build will need reproducible, version-pinned libmpv and FFmpeg configurations and a record of transitive libraries and build flags. Inspect the actual linked libraries and record the applicable licenses, notices, corresponding-source obligations, and relinking requirements before choosing a package configuration. Separate local development instructions from signing, notarization, and distribution instructions as packaging work begins.

FFmpeg can be built under different terms depending on enabled components. The development Mac's Homebrew FFmpeg reports `--enable-gpl` and `--enable-version3`. Treat this build as a development dependency candidate and audit any binary selected for redistribution individually. Library availability through Homebrew does not establish compatibility with the eventual Frameflow license.

Upstream references are [libmpv's render API](https://github.com/mpv-player/mpv/blob/master/include/mpv/render.h), [mpv licensing](https://github.com/mpv-player/mpv/blob/master/Copyright), and [FFmpeg licensing](https://ffmpeg.org/legal.html).

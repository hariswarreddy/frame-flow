# Dependencies and licensing

Frameflow uses the macOS system frameworks, libmpv and the FFmpeg libraries libavformat, libavcodec, libavutil and libswscale. Phase 4 links the FFmpeg libraries directly through the native thumbnail adapter and reads headers and libraries from `FFMPEG_PREFIX`. The repository contains no third-party binaries. The Frameflow source license remains pending. This repository does not yet grant a project-wide open-source license. Select the license and add its full text before public distribution, once the intended native dependency builds have been audited.

## libmpv development integration

The playback adapter imports the public `mpv/client.h`, `mpv/render.h`, and `mpv/render_gl.h` headers through one bridging header. Xcode reads headers and libraries from `MPV_PREFIX`. The Phase 2 integration was tested with mpv 0.42.0. The standard Homebrew bottle is for local development.

The client work queue handles commands, file scopes, events, and state. The AppKit drawable uses libmpv's OpenGL render API with CGL, on a separate serial queue. The queues communicate with libmpv through wake callbacks. Once playback leaves a file, Frameflow releases its sandbox access. Closing the engine unregisters callbacks, frees the render context, and then destroys the mpv handle.

## Future application bundle

The app already has `@executable_path/../Frameworks` in its runtime search paths. Build the distributable libmpv with an `@rpath/libmpv.2.dylib` install ID and link Frameflow against that build via `MPV_PREFIX`. Stage the matching dylib and all non-system dependencies in `Contents/Frameworks`, using bundle-relative load commands for dependencies. Audit every Mach-O with `otool -L` and verify deployment metadata with `vtool -show-build` before signing the nested code and the app. Then run it on a clean Mac without Homebrew. The current development build links to the Homebrew dylib's absolute install name and has not gone through this packaging process.

A distributable build needs reproducible, version-pinned libmpv and FFmpeg configurations and a record of transitive libraries and build flags. Inspect the linked libraries and record the applicable licenses, notices, corresponding-source obligations, and relinking requirements before choosing the release configuration. The installed Homebrew libmpv and FFmpeg builds have not been cleared for redistribution.

Upstream references are the [libmpv client API](https://github.com/mpv-player/mpv/blob/master/include/mpv/client.h), [OpenGL render API](https://github.com/mpv-player/mpv/blob/master/include/mpv/render_gl.h), [mpv manual](https://mpv.io/manual/master/), [mpv licensing](https://github.com/mpv-player/mpv/blob/master/Copyright), and [FFmpeg licensing](https://ffmpeg.org/legal.html).

# Phase 2 implementation plan

1. Link a configurable libmpv development build through the public client and render headers.
2. Drive commands and property events through a serial worker. Keep OpenGL presentation on a separate render queue and scope local file access to playback.
3. Add transport, timeline, rate, volume and track controls to the existing library.
4. Exercise the shipped playback path with local MP4, MKV and audio fixtures. Record timing, decoder and drop counters where available.

## Verified on the development Mac

Xcode 27.3 built the arm64 app and ran six XCTest cases on an M2 Pro MacBook Pro with macOS 27.3. The playback tests use an AppKit window with Frameflow's OpenGL surface and libmpv 0.42.0. Fixtures are generated locally by FFmpeg 9.1.

| Fixture | Result |
| --- | --- |
| 1920×1080, 30 fps H.264/AAC MP4 | VideoToolbox copy-back decoding and Core Audio output. Played at 1×, 1.5×, and 2×. Pause, exact seek, stop, and replay worked. |
| 640×360, 24 fps MPEG-4 MKV | Software decoding. Selected the alternate audio stream and turned the embedded subtitle stream on and off. |
| 48 kHz PCM WAV | Core Audio output. Duration, volume, mute, and natural completion were observed. A valid file played after an invalid MP4 produced a playback error. |

In the MP4 test, the timeline first reported a position beyond 0.15 seconds after about 435 ms. A paused seek to 5 seconds reported the target within 0.2 seconds of media time after about 215 ms of wall time.

| Selected rate | Media time advanced | Wall time sampled | Video-output / decoder drop counters |
| --- | ---: | ---: | ---: |
| 1× | 0.77 s | 0.81 s | 0 / 0 |
| 1.5× | 1.10 s | 0.84 s | 0 / 0 |
| 2× | 1.50 s | 0.83 s | 0 / 0 |

The MKV also reported 0 video-output and 0 decoder drops when sampled. The MP4 and MKV both submitted frames through the CGL drawable. The audio fixture submitted none. The rate boundary settings (0.25× and 4×) and libmpv's pitch-correction flag were verified. Audio was muted for automated playback, so pitch quality was not evaluated by listening.

These are short synthetic-fixture observations. Drop counters report libmpv's counters and do not measure compositor misses, power use, or behavior under sustained workloads. The deployment target remains macOS 14 in the project, while the development libmpv bottle declares macOS 27.2. Older macOS versions and Intel Macs remain unverified.

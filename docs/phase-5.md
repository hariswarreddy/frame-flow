# Phase 5 implementation plan

1. Verify the linked FFmpeg filters and libmpv runtime commands.
2. Define bounded audio settings, a labeled filter graph, and safe volume handling on the existing command queue.
3. Add local presets, output routing, device profiles, and a SwiftUI Audio Studio window.
4. Validate audio and video continuity, sample peaks, device behavior, and the live interface.

## Architecture

The Studio translates bounded settings into one labeled libmpv `lavfi` audio graph. It uses the existing serial command queue and the FFmpeg libraries already linked by libmpv. Flat playback uses no Studio graph. When enabled, the graph runs pre-gain, tonal shaping, one shared compressor, optional dynamic normalization, and a final lookahead sample-peak limiter. Stage changes replace that label only. Compatible gain, threshold and ratio changes use `af-command`; a short ramp interpolates edits and the controller coalesces rapid slider changes. The original file continues playing while parameters change. A rejected graph falls back to neutral playback and the normal volume ceiling. [mpv filter commands](https://mpv.io/manual/master/) · [FFmpeg audio filters](https://ffmpeg.org/ffmpeg-filters.html)

Logical volume is separate from libmpv's native 0–100% volume. Above 100%, pre-gain supplies the extra level before the peak limiter; native volume stays at or below unity. The limiter has a 0.89 sample-peak threshold with automatic makeup disabled and latency compensation enabled. EQ boosts, normalization and extra amplification engage it even when the optional limiter toggle is off. The Processing switch bypasses the Studio stages and audio-delay adjustment. Output or profile changes cancel active extra amplification. These protections apply to the digital filter path, and listening level and speaker limits depend on the hardware and system volume.

The EQ plot is an analytical estimate of the ten peaking filters at 48 kHz. It represents the band controls and dialogue tone changes. Bass and treble shelves and dynamic stages operate separately. The graph keeps common music sample rates and converts other rates before applying all ten bands. Dialogue enhancement uses presence EQ and mild compression. Normalization is short-window RMS leveling with capped gain. Night Listening uses a stronger compressor curve. libmpv continues to provide its configured playback-speed pitch correction.

Saved presets and per-device speaker/headphone assignments are local preferences. Auto follows the macOS default and reads its Core Audio name. Explicit routing offers devices identified by libmpv's Core Audio driver. macOS may use one identifier for multiple physical ports, so the profiles use user assignment. Losing an explicit output falls back to Auto. [libmpv audio-device properties](https://mpv.io/manual/master/#properties)

## Observed results

The arm64 app built and launched on the M2 Pro with libmpv 0.42.0 and FFmpeg 9.1. The complete development run passed all 26 tests, including the 19 Phase 4 tests and the live Studio capture. The final arm64 build passed the two targeted tests for repeated bypass and audio-delay reset, and for cancelling extra gain before switching to the built-in Core Audio output. The full run is in `.build/phase5-live.log`. The targeted run is in `.build/phase5-targeted.log`.

| Sample | Result |
| --- | --- |
| Neutral 1 kHz sine | PCM peak 0.7000, about −3.1 dBFS, with 0 full-scale samples |
| Same sine at 200% | PCM peak 0.8900, about −1.0 dBFS, with 0 full-scale samples in 48,000 captured samples |
| Synthetic music after Music preset | PCM peak 0.3292, with 0 full-scale samples |
| Local synthesized speech through Voice and normalization | PCM peak 0.4001, with 0 full-scale samples |
| 1080p video at 1× | Neutral used 209 ms of process CPU over 485 ms. Cinema used 246 ms over 502 ms and reported about 10.2 ms absolute A/V offset. |
| 1080p video at 1.5× and 2× | Music and Night reported below 1 ms absolute A/V offset in their samples. |
| Video continuity | 0 libmpv video-output and decoder drops in the sampled preset runs, and the video drawable kept its identity. |
| Device route | Selected MacBook Pro Speakers on Core Audio and returned to Auto. Tried an unavailable route through the adapter and saw recovery feedback. |

PCM was captured using the real libmpv PCM output on synthetic fixtures. Speech used an original test sentence rendered by a local macOS voice. CPU figures include decode, rendering and test execution. The samples are short, and the PCM limiter caps digital sample peaks rather than measuring true peaks. The environment exposed digital output but did not provide audio input to complete an independent listening assessment. External headphones and physical hot-unplug behavior remain unverified.

The [Audio Studio window capture](../.build/phase5-screenshots/audio-studio.png) shows the Cinema preset during the passing live run.

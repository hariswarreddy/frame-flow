# Dependencies, licensing and source availability

Frameflow is offered under GPL-3.0-or-later. The v0.1.0 DMG contains 50 ARM64 dylibs from 42 Homebrew packages. The main playback libraries are mpv 0.42.0_1 (the recipe uses the default GPL build) and FFmpeg 9.1_1 (shared, GPL enabled, version 3 enabled and nonfree disabled). mpv’s bottle was built against FFmpeg 9.0.2 headers and loads the packaged FFmpeg 9.1 libraries at runtime. Component terms include GPL, LGPL, Apache, BSD, MIT, and other package-specific terms. [mpv copyright](https://github.com/mpv-player/mpv/blob/master/Copyright) · [FFmpeg licensing](https://ffmpeg.org/legal.html)

## v0.1.1 source review

The v0.1.1 companion source and notices candidate is under `dist/v0.1.1`. The audit ties the 50 shipped dylibs to 42 verified Homebrew bottles and the packaged app to its captured build inputs. A source-modified mpg123 replacement loaded in a locally signed copy and played an MP3. The DMG and app are unchanged.

Keep v0.1.1 unpublished while component-level attribution applicability and the LGPL replacement or relinking path for the existing ad-hoc build are reviewed. [v0.1.1 audit](releases/v0.1.1-licensing.md) · [LGPL replacement instructions](releases/lgpl-replacement.md)

## v0.1.0 source review

Maintain the local `dist/source-review/Frameflow-v0.1.0-source-review.tar.gz` candidate and its checksum. The archive contains the source of the tagged Frameflow revision, 58 declared upstream archives, patches and recipe resources across 42 packages, the shipped dependency inventory, and the installed notices and exact bundled recipes. Literal source downloads were checked against recipe SHA-256 values. Four Git snapshots were matched to recipe revisions and recorded with their download hashes. The review also includes the FFmpeg build-time input, Vulkan headers, and the historical fast_float source candidate. [Frameflow tag source](https://github.com/hariswarreddy/frame-flow/tree/v0.1.0)

`source-collection.json` records the acquisition result for each input. The installed notice and recipe hashes match the packaged inventory. Every inventoried package has at least one installed notice. Check component-level completeness against the upstream texts, particularly the bundled Shaderc inputs, GLib’s included sources and OpenSSL’s notices. The review found GLib, gobject-introspection and libbluray submodule contents in their source archives. Some libplacebo and zimg submodules are omitted upstream. The recipe supplies several libplacebo build inputs separately. The exact fast_float build input and the status of the remaining optional, test or generated components still require confirmation.

The published preview currently has a binary and checksum. The review archive is local and still needs final provenance, notice, and LGPL replacement review before public source distribution. Temporarily withdraw the published binary while that work is open. [GitHub preview assets](https://github.com/hariswarreddy/frame-flow/releases/tag/v0.1.0)

## Complete the public source offer

1. Reconcile bottle and header provenance against the source review, including installed and generated code, all applied patches, and any missing component notices. Confirm the rights to redistribute project contributions and review any distribution-specific codec patent questions. [FFmpeg legal considerations](https://ffmpeg.org/legal.html#Patent-Mini_002dFAQ)
2. Verify the retained build and installation scripts reproduce the covered components. Review the ability to use compatible modified LGPL dylibs, including LGPL-2.1-only mpg123. Keep the matching interface material and instructions for rebuilding or replacing the dylib, preserving its install ID and bundle-relative linkage, and independently signing the modified bundle. [LGPL 2.1, section 6](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html#SEC6)
3. Make the reviewed archive available as `Frameflow-VERSION-corresponding-source.tar.gz` beside the binary, with equivalent access. Keep the source offer available as the applicable licenses require. [GPL 3, section 6](https://www.gnu.org/licenses/gpl-3.0.html#section6)

For a new review, use `scripts/collect-release-sources.py` with the matching packaged app, release commit, and a new output directory. It collects declared inputs without evaluating the Ruby recipes. Compare its output with the real build inputs before making an offer.

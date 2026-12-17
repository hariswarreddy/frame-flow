# Dependencies and licensing

New Frameflow source is offered under GPL-3.0-or-later. Confirm rights to pre-existing contributions before public distribution. The project links libmpv and FFmpeg with the macOS system frameworks. The Homebrew recipes for the candidate identify mpv 0.42.0_1 (default GPL build, libmpv, JavaScript, LuaJIT, libarchive and Vulkan) and FFmpeg 9.1_1 (shared libraries, GPL, version 3, VideoToolbox and AudioToolbox, without nonfree). GPL version 3 is the intended combination for these builds. Review the exact dependencies and their terms before publishing a binary. [mpv copyright](https://github.com/mpv-player/mpv/blob/master/Copyright) · [FFmpeg licensing](https://ffmpeg.org/legal.html)

The packaging script records the actual library closure in `Frameflow.app/Contents/Resources/Licenses/dependencies.json`. It copies installed notices and available recipes into the same directory. The original binary SHA-256 values help identify the exact build inputs. A recipe points to source and patches and can help reconstruct a build.

The verified v0.1.0 candidate contains 50 dylibs from 42 Homebrew packages. Each package contributed at least one installed notice. This inventory includes Apache-2.0 components such as OpenSSL and LGPL-2.1-only mpg123, whose dynamic replacement requirements still need release review. The Mach-O deployment floor is macOS 27.2 on arm64.

## Public distribution

1. Freeze the input binaries and build toolchain. Reconcile every package in the inventory, including static components incorporated by the recipes and dependencies with absent or incomplete notices. Confirm license compatibility, copyright notices and attribution.
2. Prepare a matching corresponding-source archive for Frameflow and all covered components. Include exact sources, patches, configuration and compilation/installation scripts. Include the dependency inventory and document how to reproduce and replace the LGPL libraries. Keep interface headers and any other material needed by recipients to rebuild or relink. Review the bundled notices against that archive.
3. Where a recipient needs to run with a modified LGPL dylib, allow a supported replacement path using an independently rebuilt or re-signed copy. On a developer machine, a replacement must match the architecture and ABI, use the same relative load commands and IDs, and be signed before re-signing the app with its entitlements. Review the applicable LGPL requirements for the chosen distribution method.
4. Publish the reviewed source archive with equivalent access beside the DMG and keep it available for the term required by the applicable licenses. Homebrew links or build recipes alone are insufficient. The current DMG is for local testing pending those steps.

For why source access must accompany distribution, see [GPL version 3, section 6](https://www.gnu.org/licenses/gpl-3.0.html#section6).

# Build and install a release candidate

Use an Apple Silicon Mac, Xcode and its command-line tools, Python 3.10 or newer, and compatible libmpv and FFmpeg development installs. For the local build, Homebrew supplied mpv 0.42.0_1 and FFmpeg 9.1_1. CI installs the current compatible formulae. The inventory records the selected versions, recipes and input hashes. Retain those exact inputs and the Xcode version when reproducing a candidate.

```sh
brew install mpv ffmpeg
scripts/build-release.sh "$PWD/dist"
scripts/package-dmg.sh "$PWD/dist"
(cd dist && shasum -a 256 -c Frameflow-0.1.0-arm64.dmg.sha256)
```

Use a fresh output directory for a new candidate. For custom installs, set `MPV_PREFIX`, `FFMPEG_PREFIX` and the colon-delimited `FRAMEFLOW_LIBRARY_ROOTS`. The bundler rewrites load commands, checks the complete ARM64 dylib closure, and records the highest macOS deployment target in the app's Info.plist. Inspect that value for each candidate.

Open the DMG and drag Frameflow to Applications. The packaged app includes its media libraries. For an ad-hoc candidate, use the locally built copy for testing. Public delivery requires a reviewed source and license package plus the normal Developer ID and Gatekeeper workflow.

Set `FRAMEFLOW_SIGN_IDENTITY` to a full Developer ID Application identity for both commands. Optional notarization uses `FRAMEFLOW_NOTARY_PROFILE` from a keychain or the team API key variables `FRAMEFLOW_NOTARY_KEY`, `FRAMEFLOW_NOTARY_KEY_ID` and `FRAMEFLOW_NOTARY_ISSUER`. The DMG is submitted, stapled and validated before checksumming. Do not place credentials in the checkout. [Apple distribution signing](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac) · [Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

The GitHub workflow builds for version tags or manual dispatch. It retains the inventory, notices and checksum for review. It leaves publication and corresponding source delivery to the release owner. Optional credentials belong in Actions secrets with the names listed in the workflow. [GitHub-hosted runner labels](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)

## v0.1.0 release notes

- Apple Silicon release candidate with a standalone media runtime and a macOS 27.2 minimum for the verified build.
- Native playback, queue, timeline previews, history and Audio Studio.
- Finder Open With, media document associations, and a new blue application icon.
- The local candidate uses ad-hoc signing. Public distribution is pending dependency source and notice review, Developer ID signing and notarization.

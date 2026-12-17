# Distribution and Homebrew

## v0.1.0 preview

GitHub lists v0.1.0 as a published prerelease. Its public ARM64 DMG is 33,750,751 bytes. The digest below matches GitHub, the public checksum asset, and the locally verified Phase 6 DMG. The bundle declares macOS 27.2 and uses an ad-hoc signature. [Release](https://github.com/hariswarreddy/frame-flow/releases/tag/v0.1.0) · [DMG](https://github.com/hariswarreddy/frame-flow/releases/download/v0.1.0/Frameflow-0.1.0-arm64.dmg) · [SHA-256](https://github.com/hariswarreddy/frame-flow/releases/download/v0.1.0/Frameflow-0.1.0-arm64.dmg.sha256)

```text
acd82b647d3e32c3de27aa8b8203f6f108a9858ba9ddec995954d3e171ba2b37
```

Temporarily withdraw the preview binary while the corresponding-source review is open. Use Developer ID signing and notarization for normal installation of a future public build. Homebrew trust covers the tap code. Gatekeeper independently assesses the app at launch. [Source review](dependencies-and-licensing.md) · [Apple Gatekeeper](https://support.apple.com/guide/security/gatekeeper-and-runtime-protection-sec5599b66df/web)

## Prepare the separate tap

The [tap seed](../homebrew-tap) holds the two files for `hariswarreddy/homebrew-tap`. From Frameflow’s checkout, put them in an empty local directory and initialize the tap history.

```sh
mkdir -p /path/to/homebrew-tap/Casks
cp homebrew-tap/Casks/frameflow.rb /path/to/homebrew-tap/Casks/
cp homebrew-tap/README.md /path/to/homebrew-tap/
git -C /path/to/homebrew-tap init -b main
git -C /path/to/homebrew-tap add Casks/frameflow.rb README.md
git -C /path/to/homebrew-tap commit -m "Add Frameflow cask"
```

After maintainers approve publication and the binary clears release review, create the separate GitHub repository and push the reviewed tap files there. Homebrew’s dependency syntax supports macOS major releases. The cask declares Apple Silicon and macOS 27, its caveat specifies 27.2, and the application bundle enforces the precise launch minimum. [Homebrew Cask Cookbook](https://docs.brew.sh/Cask-Cookbook) · [Create and maintain a tap](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)

## Update the cask for a new release

Publish the new stable tag with `Frameflow-VERSION-arm64.dmg`, its `.sha256` file and the reviewed `Frameflow-VERSION-corresponding-source.tar.gz`. Use a Mac with Xcode command-line tools, Python 3.10+ and GitHub CLI. First update a local tap checkout for review:

```sh
python3 scripts/update-homebrew-cask.py /path/to/homebrew-tap
git -C /path/to/homebrew-tap diff -- Casks/frameflow.rb
```

On a clean checkout of the tap’s current default branch, use the explicit `--open-pr` option to commit the update, push a branch and open a draft PR. Use `--tag vVERSION` to select a published stable tag. Authenticate Git and GitHub CLI through their normal credential storage.

```sh
python3 scripts/update-homebrew-cask.py /path/to/clean-homebrew-tap --open-pr
```

The updater requires the source asset and validates the downloaded DMG against the published checksum and any GitHub digest. It checks the stapled notarization ticket, app identity, signature, architecture and exact macOS requirement before editing the cask. Review the matching source archive and notices before merging. Previews, missing assets, changed minimum requirements, and same-version replacements require maintainer review.

## In-app update compatibility

Include a compatibility marker on its own line in the GitHub release body. Use the final app bundle's `LSMinimumSystemVersion` and actual architecture. For the current candidate, use:

```html
<!-- frameflow-update: minimumMacOS=27.2; architectures=arm64 -->
```

Upload the matching versioned installer, such as `Frameflow-0.1.1-arm64.dmg`. A universal release uses `-universal.dmg` and lists both architectures, separated by a comma. The checker skips releases without valid metadata and a matching uploaded DMG. Select **This is a pre-release** on GitHub for preview builds.

Frameflow makes an unauthenticated HTTPS request to GitHub. Startup checks respect the release channel, the 24-hour interval, reminders, and skipped versions. Manual checks let users review a previously skipped version. Update actions open the official release page for manual installation. [GitHub Releases API](https://docs.github.com/en/rest/releases/releases#list-releases)

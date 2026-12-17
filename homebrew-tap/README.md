# Frameflow Homebrew tap

Staged for `hariswarreddy/homebrew-tap`. Frameflow requires an Apple Silicon Mac with macOS 27.2 or later. The v0.1.1 cask is staged for an unpublished, ad-hoc signed and unnotarized candidate. Public tap installation is pending a signed, notarized distribution and reviewed corresponding sources.

Once the tap and a supported artifact are published, review the cask and run:

```sh
brew tap hariswarreddy/tap
brew trust --cask hariswarreddy/tap/frameflow
brew install --cask hariswarreddy/tap/frameflow
```

Homebrew requires explicit trust before loading this third-party cask. Trusting the single cask limits what Homebrew can load from the tap. Gatekeeper independently assesses the downloaded app. [Homebrew tap trust](https://docs.brew.sh/Tap-Trust)

```sh
brew upgrade --cask frameflow
brew uninstall --cask frameflow
```

See [Frameflow releases](https://github.com/hariswarreddy/frame-flow/releases) for binaries, checksums, and source availability.

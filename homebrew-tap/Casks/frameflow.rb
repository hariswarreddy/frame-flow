cask "frameflow" do
  version "0.1.0"
  sha256 "acd82b647d3e32c3de27aa8b8203f6f108a9858ba9ddec995954d3e171ba2b37"

  url "https://github.com/hariswarreddy/frame-flow/releases/download/v#{version}/Frameflow-#{version}-arm64.dmg"
  name "Frameflow"
  desc "Native media player with timeline previews and an audio studio"
  homepage "https://github.com/hariswarreddy/frame-flow"

  depends_on arch: :arm64, macos: :golden_gate

  app "Frameflow.app"

  caveats "Frameflow requires macOS 27.2 or later."
end

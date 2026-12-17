cask "frameflow" do
  version "0.1.1"
  sha256 "b66564fae142f494767d00e243136498592fac0df368f45ac879278d134a6cbe"

  url "https://github.com/hariswarreddy/frame-flow/releases/download/v#{version}/Frameflow-#{version}-arm64.dmg"
  name "Frameflow"
  desc "Native media player with timeline previews and an audio studio"
  homepage "https://github.com/hariswarreddy/frame-flow"

  depends_on arch: :arm64, macos: :golden_gate

  app "Frameflow.app"

  caveats "Frameflow requires macOS 27.2 or later."
end

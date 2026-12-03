cask "retroslim" do
  version "6.0.0"
  sha256 :no_check

  url "https://github.com/fitouriclaude/retroslim/releases/download/v#{version}/RetroSlim-#{version}.dmg"
  name "RetroSlim"
  desc "Native launcher for retro console emulators"
  homepage "https://github.com/fitouriclaude/retroslim"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "RetroSlim.app"

  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/RetroSlim.app"]
  end

  zap trash: [
    "~/Library/Application Support/RetroSlim",
    "~/Library/Caches/RetroSlim",
  ]
end

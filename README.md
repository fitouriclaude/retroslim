# RetroSlim 6

A native macOS launcher for retro consoles (SwiftUI, macOS 14+, Apple Silicon). Pick your ROM folders – RetroSlim finds your games, sets up the emulators and gets out of the way.

RetroSlim is a **frontend**: games run in the real emulators (RetroArch, PCSX2, Dolphin, PPSSPP, melonDS, mGBA …), which RetroSlim downloads from their official sites and configures for you.

> **Built with AI.** RetroSlim is a one-person project developed together with Claude (Anthropic). Every build runs a self-test suite, but please report anything that looks off.

## Install

1. Download the DMG from [Releases](https://github.com/fitouriclaude/retroslim/releases) and drag **RetroSlim.app** into Applications.
2. RetroSlim is free and not notarized by Apple, so macOS asks once on first launch:
   - **macOS 14:** right-click RetroSlim.app → **Open** → **Open**.
   - **macOS 15 and later:** open the app once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.
   - Or in Terminal: `xattr -dr com.apple.quarantine /Applications/RetroSlim.app`
3. Choose your ROM folders and click **Set up everything**.

Homebrew (tap in preparation): see `packaging/homebrew/retroslim.rb`.

## What it does for you

| Step | What happens |
|---|---|
| Detect systems | Any folder structure. Systems are recognized by folder names (“PS2”, “Playstation”, “Nintendo - Super Nintendo Entertainment System” …) or unique file extensions. BIOS, texture and DAT folders are skipped. |
| Emulators | Installed ones are found (Applications, Spotlight). Missing ones are downloaded from the official sources into `~/Applications`, plus RetroArch cores, controller profiles and shaders. |
| BIOS check | BIOS files are verified against known MD5 checksums (PlayStation, Saturn, Dreamcast, GBA, DS, PC Engine CD; PS2 by folder). |
| Covers | your own pick → local file → libretro thumbnails → LaunchBox Games DB → Hasheous (hash match) → SteamGridDB (optional key); title screen/screenshot as last resort. Images are only cached on your Mac, never shipped. Arcade short names are translated via the FBNeo database. |
| Game info | Description and trivia from Wikipedia, year, developer, publisher, genre from Wikidata – no API key needed. |
| Controller | Full navigation with a gamepad (PlayStation, Xbox, Switch Pro, MFi). PS button or Share + Options quits a game. |
| Resume | RetroArch and PCSX2 save on quit and load on the next launch. |
| HD | Higher internal resolution for 3D systems, CRT and LCD shaders for 2D, one-click HD texture packs. |

## Playing

- Games open in a framed window; fullscreen via the game bar.
- The **game bar** appears when you move the mouse (like VLC): pause, **rewind** (8/16-bit systems), fast forward, save/load with slots, cheats, shader, internal resolution, volume, screenshot, fullscreen and quit. Shader and resolution changes are remembered **per game**.
- **Save states** show a preview screenshot in the game details; saves can be exported, imported and **synced via iCloud Drive**.
- **Cheats** from the libretro database, sorted into categories and switchable in game.

## Library

- Language versions of the same game (“(USA)”, “(Germany)”, “[T+Ger]” …) are merged into one entry; pick the version in the details.
- Home page with “Continue playing”, Top 100, favorites, systems and daily picks; sections can be reordered and hidden.
- Themes change the whole layout, not just colors: Classic, Showcase, TV Mode (Apple TV style), Glass, Darkmeta, Midnight, Vaporwave. Custom themes are JSON files (`Support/Skins`).
- **Import** favorites, play counts and last-played dates from **ES-DE** and **OpenEmu** (Settings → General).

## Extras

- **Retro news** from Time Extension, Retro Dodo, RetroRGB, Hackaday, Nicole Express, Indie Retro News and Libretro – no ads, no trackers.
- **Homebrew**: free new games for Game Boy, GBC, GBA and NES from Homebrew Hub, installed with one click.
- **HD textures**: verified packs for PCSX2, Dolphin, PPSSPP and N64, downloaded, extracted and placed automatically.
- **Updates in one place** (Settings → Updates): RetroSlim updates itself quietly (Sparkle, signed) – the new version moves in when you quit, “What’s new” greets you next time. Emulators, RetroArch cores and the built-in lists stay current too, never during a game. An update went wrong? **Back to …** brings the previous RetroSlim, **Previous version** or **Repair** in the emulator’s ⋯ menu the previous emulator.

## Controls

| | Controller | Keyboard / mouse |
|---|---|---|
| Move | D-pad / left stick (hold to repeat) | Arrow keys, mouse |
| Play | Cross / A | Return, double-click |
| Details | Triangle / Y | Space, click |
| Favorite | Square / X | Heart in details |
| Back | Circle / B | Esc |
| Switch page | L1 / R1 | Sidebar |
| Quit game | PS button, Share + Options | ⌘. |

## Build

Double-click **Build.command** (once beforehand: `xcode-select --install`). For self-updates run `scripts/fetch-sparkle.sh` once (Sparkle 2.10.1, checksum-pinned); without it the app builds without them. Result: `build/RetroSlim.app` and `build/RetroSlim-<version>.dmg`. The self-test runs automatically; the log is in `build.log`.

## Configuration

Everything lives in `~/Library/Application Support/RetroSlim/config.json` (Settings → General → “Open in editor”); the template is `Support/default-config.json`. A new system is a new entry – no code changes needed.

## Legal

RetroSlim contains no games, disc images, BIOS files or keys. It only uses paths you choose yourself.

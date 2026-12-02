# RetroLauncher – Übergabe für neue Chats

Stand: 2. Dezember 2026, Version 5.0.0, Konfiguration v11.
Im neuen Chat: „Lies Retro-Emulator/RetroLauncher/PROJEKT.md und mach weiter.“

## Arbeitsweise des Nutzers
- Selbstständig arbeiten, kurze Antworten, keine Optionslisten. Bei echten Entscheidungen alles vorbereiten und nur fragen: „So würde ich es machen – umsetzen, ja oder nein?“
- Sauber und geordnet arbeiten, „mach keine Fehler“. Vor Abschluss bauen und testen.
- **Alte Projektdaten immer löschen, keine Backups.**
- **SteamGridDB-Schlüssel nie ausgeben oder committen.** Er steht nur in `Support/local-secrets.json` (gitignored), daraus wird `Core/LocalSecrets.swift` erzeugt (ebenfalls gitignored).
- **Keine ROMs, BIOS oder Keys kopieren** (auch nicht aus dem Ordner „ryu“). Die App liest die vom Nutzer gewählten Ordner direkt.
- Commit-Nachrichten enden mit den Zeilen `Co-Authored-By:` und `Claude-Session:` (aus der jeweiligen Sitzung).

## Orte
- Repo: GitHub `fitouriclaude/retroslim` (öffentlich), Branch `main`. Im Cloud-Container unter `/home/claude/retroslim`.
- Projekt auf dem Mac: `~/Desktop/Retro-Emulator/RetroLauncher` (Quellen + `build/RetroLauncher.app` + DMG).
- Weitere Ordner: `~/Desktop/Retro-Emulator/BIOS/<system>` (dreamcast, gba, pcengine, ps2, psp, psx, saturn), `Keys`, `ROMs`, `Skins` (eigene Themes, z. B. ozean.json).
- Spielesammlung des Nutzers: liegt außerhalb von Retro-Emulator (z. B. `~/Desktop/Spielesammlung`), über die Einstellungen gewählt.
- Monitore: MacBook (Retina) und DELL S2721HSX; die App öffnet meist auf dem DELL.

## Bauen und Testen (Bau-Helfer)
- LaunchAgent `local.retrolauncher.buildhelper` beobachtet `~/RetroLauncherDev/requests`.
- Ablauf: Projekt als tar.gz nach `~/RetroLauncherDev/` legen, nach `~/RetroLauncherDev/project` entpacken (vorher `Support/local-secrets.json` sichern und danach zurücklegen), dann `touch ~/RetroLauncherDev/requests/build`. Nach ca. 2–3 Minuten stehen in `build-status` „success/failed …“ und in `build.log` die Selbsttests (✔︎/✘).
- Danach `build/RetroLauncher.app` und das DMG nach `~/Desktop/Retro-Emulator/RetroLauncher/build` kopieren (alte Version vorher löschen). Die App vorher über das Menü „RetroLauncher beenden“ schließen (bei offenem Sheet greift das nicht).
- Löschen in verbundenen Ordnern braucht pro Sitzung `device_request_delete_permission` (Desktop und `~/RetroLauncherDev`).
- Bauen: `scripts/build-app.sh` (direkt mit swiftc, weil SwiftPM in den CLT des Nutzers defekt ist), `scripts/gen-resources.py` bettet Konfiguration, Skins, Texturkatalog und LocalSecrets ein, `scripts/make-dmg.sh`, Selbsttest mit `RetroLauncher --selftest`.
- Signatur: lokales Zertifikat „RetroLauncher Local“ (`scripts/setup-signing.sh`, vom Nutzer freigegeben). Dadurch fragt macOS nach Neubauten nicht erneut nach Ordnerzugriff.
- GitHub Actions (`.github/workflows/build.yml`): macOS-Runner sind oft nicht verfügbar, deshalb ist der Bau-Helfer der Hauptweg.
- UI-Tests über Computer use (RetroLauncher, RetroArch, PCSX2-v2.9.162 freigeben). Systemfenster (UserNotificationCenter) muss der Nutzer selbst beantworten. Kein Zugriff auf `~/Library/Application Support` (von macOS gesperrt).

## Technik in Kürze
- SwiftUI, macOS 14+, Apple Silicon, `@Observable` mit `@MainActor`, Abhängigkeiten über die Environment.
- Konfiguration: `Support/default-config.json`, Version in `Core/Config.swift` (`currentVersion`). **Bei Änderungen an Emulator- oder Systemvorgaben die Version erhöhen**, sonst greift die Migration (`ConfigStore`) nicht. Übernommen werden Ordner, BIOS, Erscheinungsbild, Emulatorpfade, Einstellungen pro System, Spielfenster und Controller.
- `LaunchPlanner`: Platzhalter ({rom} {core} {bios} {winX/Y/W/H} {qtGeometry} …), INI-Patcher mit `create` und `remove`, `basePatches` je Emulator und System.
- Emulatoren: RetroArch (Cores, Steuerung über UDP-Port 55355), PCSX2, Dolphin, PPSSPP, melonDS, mGBA, optional RPCS3. Fehlende RetroArch-Cores werden beim Start automatisch geladen.
- N64: Mupen64Plus-Next mit `mupen64plus-rdp-plugin = "parallel"` (Vulkan). GLideN64 mit OpenGL (glcore und gl) zeigt auf dem Mac nur ein schwarzes Bild.
- Fenstergröße: RetroArch über appendconfig, PCSX2 über `[UI] DisplayWindowGeometry` (Qt-Format), Dolphin über `RenderWindow*`, PPSSPP über `Window*`.
- Daten werden einmal geladen und dauerhaft gecacht (Cover, Infos, Speedruns, News, Homebrew). Neu laden nur auf Wunsch, News automatisch, wenn älter als 6 Stunden oder eine Quelle neu ist.

## Funktionen (Stand)
- **Themes mit eigenem Aufbau** (`Support/Skins/*.json`: layout classic/showcase/tv/compact, effect none/vaporwave/arcade/paper/aurora): Klassisch, Showcase (Cover-Karussell), TV-Modus, Kompakt (Liste), Vaporwave, Arcade-Automat, Retro-Magazin sowie die Farbvarianten Mitternacht, Graphit, Game Boy und Famicom.
- Überall System-Logos statt Gerätefotos (Wikidata P154). Seitenleiste ohne Symbole vor den Konsolen. Nintendo DS standardmäßig aus.
- Pfeil-Navigation (`PagedRow`, `RowArrow`) für alle Reihen und Titelbilder.
- Spielfenster mit Rahmen. Die Spielleiste (NSPanel) erscheint bei Mausbewegung, verschwindet nach ca. 2 Sekunden Ruhe, lässt sich am Griff verschieben (Position gemerkt) und erscheint auf dem Bildschirm unter der Maus.
- **Gaming-News**: eigene Seite mit Kategorien (inkl. Homebrew) und Artikelansicht; Teaser am Ende der Startseite; Eintrag unten in der Seitenleiste. Quellen in der Konfiguration unter `news`.
- **Homebrew**: Seite mit Spielen aus Homebrew Hub (API `hh3.gbdev.io/api/search`, Dateien über raw.githubusercontent der gbdev- und nesdev-Datenbanken) für GB, GBC, GBA und NES. Highlights in der Konfiguration (`homebrew.highlights`). „Holen“ legt das Spiel unter `<ROM-Ordner>/<system>/Homebrew` ab. Darunter Homebrew-News (u. a. Indie Retro News).
- **HD-Texturen** (`Support/textures.json`, 12 Pakete): Spiel-ID aus der ISO (SYSTEM.CNF, UMD_DATA.BIN), sonst aus der Region im Dateinamen. Download mit Fortschritt, MediaFire-Links werden aufgelöst, Entpacken mit ditto/bsdtar (zip, 7z, rar, tar), danach Rechte setzen. Ablage im richtigen Zielordner, Textur-Laden im Emulator wird eingeschaltet.
  - Getestet: WipEout Fusion (SLUS-20462) und GTA San Andreas (SLUS-20946) für PCSX2.
  - N64 (Super Mario 64 Reloaded, liegt in `BIOS/Mupen64plus/hires_texture`) als „derzeit nicht nutzbar“ markiert.
- Weitere Funktionen: Top 100, Favoriten, Zufallsspiel (Würfel), Detailseite mit Wissenswertem, Speedruns und Bildern, Shader (CRT), Controller (PS4 voreingestellt).

## Offen
- GTA San Andreas: HD-Texturen im eigentlichen Spiel mit dem PS4-Controller prüfen (der Nutzer).
- N64-HD-Texturen auf dem Mac: nur mit einer anderen Lösung möglich (z. B. eigenständiger Emulator).
- Status-Knopf „Beenden“ in der App und die Spielleiste reagieren bei inaktivem Fenster erst auf den zweiten Klick.

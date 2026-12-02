# RetroSlim 5

macOS-Launcher für Retro-Konsolen (SwiftUI, macOS 14+, Apple Silicon). ROM-Ordner wählen – fertig.

## Bauen

Doppelklick auf **Bauen.command** (einmalig vorher: `xcode-select --install`).
Ergebnis: `build/RetroSlim.app` und `build/RetroSlim-<Version>.dmg`. Der Selbsttest läuft automatisch mit, das Protokoll steht in `build.log`.

## Was die App automatisch macht

| Schritt | Ablauf |
|---|---|
| Systeme erkennen | Beliebige Ordnerstruktur. Erkennung über Ordnernamen (z. B. „PS2“, „Playstation“, „Nintendo - Super Nintendo Entertainment System“) oder eindeutige Endungen (.gba, .cdi …). BIOS-, Textur- und DAT-Ordner werden übersprungen. |
| Emulatoren | Vorhandene werden gefunden (Programme-Ordner, Spotlight). Fehlende lädt „Alles einrichten“ von den offiziellen Quellen nach `~/Applications`: RetroArch (libretro-Buildbot), PCSX2 (GitHub), Dolphin (dolphin-emu.org), PPSSPP (ppsspp.org) u. a. Dazu RetroArch-Cores, Controller-Profile und Shader. |
| Cover | lokal → libretro-Thumbnail-Archiv auf GitHub (tolerante Namenssuche über Region und Version hinweg) → SteamGridDB → ScreenScraper. Arcade-Kurznamen werden über die FBNeo-Datenbank in echte Titel übersetzt. |
| Infos | Beschreibung (Wikipedia), Jahr, Entwickler, Publisher, Genre, Spielmodus (Wikidata), ohne API-Key |
| Controller | PS4-Profil für alle Systeme: RetroArch-Autoconfig, PCSX2- und Dolphin-Belegung beim Start. PS-Taste oder Share + Options beendet das Spiel. |
| Weiterspielen | RetroArch und PCSX2 speichern beim Beenden und laden beim nächsten Start. |
| HD | interne Auflösung 3× (PCSX2, Dolphin, PPSSPP, N64, PS1, Dreamcast), ScaleFX-Shader für 2D |

## Sprachfassungen

Fassungen desselben Spiels (z. B. „Super Mario Kart (Germany)“ und „(USA)“) werden zu einem Eintrag zusammengefasst. Die Sprache wird aus dem Dateinamen erkannt (No-Intro-Regionen und Sprachlisten wie „(En,Fr,De)“, GoodTools-Kürzel wie „(U)“, „(G)“, Übersetzungs-Patches wie „[T+Ger]“). In den Details wählt man die Sprache; gibt es nur eine, wird sie angezeigt. Bevorzugt wird die Systemsprache des Macs. Neue Dateien werden beim Scannen automatisch der passenden Gruppe zugeordnet; Discs bleiben getrennt.

## Startseite

Titelbild mit Weiterspielen, „Die 100 besten Spiele aller Zeiten“ (redaktionelle Bestenliste mit Abgleich gegen die eigene Sammlung, nach Konsole filterbar), Favoriten, Systeme (offizielle Logos) und täglich wechselnde Vorschläge. Der Aufbau hängt vom Theme ab. Die Rubriken unter dem Titelbild (Zuletzt gespielt, Top 100, Favoriten, Systeme, Entdecken, Homebrew, Retronews) lassen sich unter Einstellungen → Startseite per Drag & Drop sortieren und ausblenden. Der Würfel oben rechts schlägt ein zufälliges Spiel vor.

## Spielen

- Spiele öffnen sich in einem normalen Fenster mit Rahmen. Vollbild über die Spielleiste oder in den Einstellungen.
- Die **Spielleiste** erscheint, sobald sich die Maus bewegt, und verschwindet nach kurzer Ruhe (wie bei VLC). Am Griff links lässt sie sich frei verschieben, die Position bleibt gespeichert. Die PS-Taste öffnet sie ebenfalls. Sie bietet Pause, Speichern/Laden mit Slots, Vorspulen, Shader, interne Auflösung, Lautstärke, FPS, Bildschirmfoto, Vollbild und Beenden. Gesteuert wird RetroArch über seine Netzwerkbefehle (nur lokal).
- **Shader**: CRT Guest Advanced (Standard), CRT Royale, CRT Geom, CRT Lottes, CRT Easymode, zfast CRT, LCD-Raster, Game Boy Pocket, GBA- und DS-Display, ScaleFX und xBRZ. Lassen sich pro System einstellen und im Spiel live wechseln.

## Themes

Einstellungen → Themes. Ein Theme bestimmt den Aufbau der Oberfläche, nicht nur Farben:

| Theme | Aufbau | Besonderheit |
|---|---|---|
| Klassisch | Titelbild, Regale, Kacheln | hell und ruhig wie apple.com |
| Showcase | Cover-Karussell als Bühne | dunkel, Polarlicht-Hintergrund, Spiegelungen |
| TV-Modus | Kinobühne mit Screenshot und Konsolenlogo, Reihen pro System | wie Apple TV: Kamerazoom, Seitenpunkte, Kacheln mit Lichtreflex |
| Vaporwave | Showcase | Sonnenuntergang mit bewegtem Neon-Gitter |
| Mitternacht | Klassisch | tiefes Schwarz, kühles Blau, dezentes Polarlicht |
| Liquid | Klassisch | hell, gläserne Karten und Knöpfe (echtes Liquid Glass ab macOS 26), große Glas-Titel, Akzentfarbe frei wählbar (Einstellungen → Themes) |
| Darkmeta | Klassisch | Serifen-Überschriften, gläserne Flächen ohne Weichzeichner, Filmkorn, Rasterlinien, zwei langsam kreisende Punktkugeln (pausiert im Hintergrund) |

Eigene Themes sind JSON-Dateien mit `layout` (classic, showcase, tv), `effect` (none, vaporwave, aurora, meta), optional `headlineFont` (serif, rounded, monospaced) und `colors`, siehe `Support/Skins`.

## Retronews

Eigene Seite nur mit Retro-Themen: Szene (Time Extension, Retro Dodo), Hardware & Mods (RetroRGB, Hackaday Retro, Nicole Express), Homebrew (Indie Retro News) und Emulation (Libretro). Aufmacher, Rubriken mit Anzahl und Artikelansicht. Vorschaubilder werden durch die größte verfügbare Fassung ersetzt; zu kleine Bilder werden nicht hochgezogen, sondern in Originalgröße auf einem ruhigen Farbgrund gezeigt. „Aktualisieren“ meldet, wie viele Meldungen neu sind. Quellen in `config.json` unter `news`.

## Homebrew

Eigene Seite mit neuen, kostenlosen Spielen für Game Boy, Game Boy Color, GBA und NES aus Homebrew Hub (gbdev.io, nesdev.org): großes Titelbild mit Highlights, Reihen „Neu erschienen“ und pro Konsole, Details mit Screenshots, Lizenz und Webseite. „Holen“ lädt das Spiel in den ROM-Ordner des Systems (Unterordner „Homebrew“), danach erscheint es in der Bibliothek. Darunter Neuigkeiten aus der Homebrew-Szene. Der Katalog wird einmal geladen; „Aktualisieren“ prüft auf neue Spiele (mit Fortschritt), meldet „x neue Spiele“ oder „Alles aktuell“ und zeigt Neues in einer eigenen Reihe.

Alle Reihen und Titelbilder lassen sich mit den Pfeilen links und rechts blättern.

## HD-Texturen

Einstellungen → Texturen oder direkt in den Spieldetails. Ein Klick lädt das Paket, entpackt es (zip, 7z, rar, tar), sucht im Archiv den richtigen Ordner und legt ihn dort ab, wo der Emulator ihn erwartet. Das Laden eigener Texturen wird im Emulator eingeschaltet.

| Emulator | Zielordner | Spiel-ID |
|---|---|---|
| PCSX2 | `~/Library/Application Support/PCSX2/textures/<Serial>/replacements` | aus SYSTEM.CNF im ISO, sonst Region im Dateinamen |
| Dolphin | `~/Library/Application Support/Dolphin/Load/Textures/<ID>` | feste Spiel-ID |
| PPSSPP | `~/.config/ppsspp/PSP/TEXTURES/<ID>` | aus UMD_DATA.BIN im ISO, sonst Region im Dateinamen |
| RetroArch (N64) | `<BIOS-Ordner>/Mupen64plus/hires_texture/<Name>` | interner Spielname |

N64: Der offizielle Mupen64Plus-Next zeigt mit GLideN64 auf dem Mac nur ein schwarzes Bild. RetroSlim bringt deshalb einen korrigierten Core mit (libretro/mupen64plus-libretro-nx PR #664, einmalig gebaut mit „N64-Core bauen.command“) und startet N64-Spiele mit installiertem Paket automatisch damit (GLideN64, OpenGL). Beim ersten Start wird das Paket einmalig in eine .hts-Datei umgewandelt (`<BIOS>/Mupen64plus/cache`), danach lädt es sofort.

Ist die Fassung nicht erkennbar, wird das Paket einmal gespeichert und für die anderen Regionen verlinkt. Der Katalog liegt in `Support/textures.json`; eigene Einträge gehören in `~/Library/Application Support/RetroSlim/textures.json`.

## Detailseite

Die Reiter heißen Übersicht, Wissenswertes (Wikipedia-Abschnitte und Mitwirkende aus Wikidata), Speedruns (Weltrekorde von speedrun.com) und Bilder. Jeder Reiter hat einen eigenen Knopf „Aktualisieren“, der nur dieses Spiel neu von den Quellen lädt.

## Bedienung

| | Controller | Tastatur / Maus |
|---|---|---|
| Starten | Kreuz / Options | Return, Doppelklick, ▶︎ auf dem Cover |
| Details | Dreieck | Leertaste, Klick |
| Favorit | Quadrat | Herz in den Details |
| Zurück | Kreis | Esc |
| System wechseln | L1 / R1 | Seitenleiste |
| Spiel beenden | PS-Taste, Share + Options | ⌘. |
| RetroArch-Menü | L3 + R3 | – |

## Konfiguration

Alles steht in `~/Library/Application Support/RetroSlim/config.json` (Einstellungen → Allgemein → „Im Editor öffnen“). Die Vorlage liegt in `Support/default-config.json`.

- **systems**: Aliase, Endungen, Emulator/Core, Alternativen (`options`), BIOS-Prüfung, Upscaling-Patches
- **emulators**: Pfad, Suchnamen, Startparameter mit Platzhaltern, `basePatches`, `iniPatches` (Upscaling), `controllerPatches` (pro Profil), `appendConfig` (RetroArch), `install` (Download-Quelle)
- Ein neues System ist ein neuer Eintrag. Code muss dafür nicht geändert werden.

Daten der App: `userdata.json` (Favoriten, Spielzeit) und `metadata/` in Application Support. Cover und Konsolenbilder liegen in `~/Library/Caches/RetroSlim`.

## Rechtliches

Das Projekt enthält keine ROMs, Images, BIOS-Dateien oder Schlüssel. Es verwendet nur Pfade, die du selbst auswählst.

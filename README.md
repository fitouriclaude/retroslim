# RetroLauncher 4

macOS-Launcher für Retro-Konsolen (SwiftUI, macOS 14+, Apple Silicon). ROM-Ordner wählen – fertig.

## Bauen

Doppelklick auf **Bauen.command** (einmalig vorher: `xcode-select --install`).
Ergebnis: `build/RetroLauncher.app` und `build/RetroLauncher-<Version>.dmg`. Der Selbsttest läuft automatisch mit, das Protokoll steht in `build.log`.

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

## Startseite

Titelbild mit Weiterspielen, „Die 100 besten Spiele aller Zeiten“ (redaktionelle Bestenliste mit Abgleich gegen die eigene Sammlung, nach Konsole filterbar), Favoriten, Systeme (wahlweise Gerätefotos oder Logos) und täglich wechselnde Vorschläge.

## Spielen

- Spiele öffnen sich in einem randlosen Fenster. Vollbild über die Spielleiste oder in den Einstellungen.
- Die **Spielleiste** erscheint am unteren Bildschirmrand (Maus nach unten oder PS-Taste). Sie bietet Pause, Speichern/Laden mit Slots, Vorspulen, Shader, interne Auflösung, Lautstärke, FPS, Bildschirmfoto, Vollbild und Beenden. Gesteuert wird RetroArch über seine Netzwerkbefehle (nur lokal).
- **Shader**: CRT Guest Advanced (Standard), CRT Royale, CRT Geom, CRT Lottes, CRT Easymode, zfast CRT, LCD-Raster, Game Boy Pocket, GBA- und DS-Display, ScaleFX und xBRZ. Lassen sich pro System einstellen und im Spiel live wechseln.

## Skins

Einstellungen → Skins. Eingebaut sind Klassisch, Mitternacht, Neon Arcade, Game Boy, Famicom und Graphit. Eigene Skins sind JSON-Dateien, siehe `Support/Skins` und den Ordner `Skins` neben dem ROM-Ordner.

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

Alles steht in `~/Library/Application Support/RetroLauncher/config.json` (Einstellungen → Allgemein → „Im Editor öffnen“). Die Vorlage liegt in `Support/default-config.json`.

- **systems**: Aliase, Endungen, Emulator/Core, Alternativen (`options`), BIOS-Prüfung, Upscaling-Patches
- **emulators**: Pfad, Suchnamen, Startparameter mit Platzhaltern, `basePatches`, `iniPatches` (Upscaling), `controllerPatches` (pro Profil), `appendConfig` (RetroArch), `install` (Download-Quelle)
- Ein neues System ist ein neuer Eintrag. Code muss dafür nicht geändert werden.

Daten der App: `userdata.json` (Favoriten, Spielzeit) und `metadata/` in Application Support. Cover und Konsolenbilder liegen in `~/Library/Caches/RetroLauncher`.

## Rechtliches

Das Projekt enthält keine ROMs, Images, BIOS-Dateien oder Schlüssel. Es verwendet nur Pfade, die du selbst auswählst.

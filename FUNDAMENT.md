# Fundament (Dezember 2026) – Aufbau für Updates, Theme-Kit, TV-Modus

Ziel: Grundlagen ohne sichtbare Änderung. Alles läuft wie vorher; neue Dinge setzen hier an.

## Speichern (`Core/JSONFileStore.swift`)
- Ein Weg für eigene JSON-Dateien: `JSONFileStore<T>.support("name.json")` (Nutzerdaten, im Backup) bzw. `.cache(...)` (jederzeit neu ladbar).
  `load()` → nil bei fehlender/kaputter Datei, `save()` im Hintergrund (`BackgroundWriter`, Flush beim Beenden), `saveNow()` synchron, `remove()` wartet auf offene Schreibvorgänge.
- Datumsformat gehört zum Dateiformat: `userdata`, `saved-news`, `news`, `homebrew` = ISO 8601, alle anderen Foundation-Standard – unverändert übernommen, keine Datei ändert ihre Bedeutung.
- Umgestellt: userdata, enrichment-attempted, saved-news, news, homebrew, smspower, retrobrews, archive-games, ratings, translations, scummvm-detect, cheats-enabled, cheat-index, retroachievements (matches/profile), thumbnail-index, fbneo-names, metadata/speedruns/gallery je Spiel, textures.json, LaunchBox-Index.
- Bewusst eigen: `config.json` (`ConfigStore`) – vom Nutzer editierbar, formatiert, wird beim Zurückkehren in die App neu gelesen.
- Neu: `game-settings.json` (`Services/GameSettingsStore.swift`) – Shader/Auflösung pro Spiel, Sprachfassung pro Spiel, Sprache der Free-Adventures. Vorher in UserDefaults (`gameOverrides`, `romLanguages`, `adventureLang.<id>`). Einmalige Migration: alte Werte werden übernommen, erst nach erfolgreichem Schreiben gelöscht. Werkseinstellungen löschen die Datei (wie vorher die Einstellungen).
- In UserDefaults bleiben nur Oberflächen-Vorlieben (Tabs, Filter, Sortierung, Theme-Wahl, Controller, Leistenposition) und kleine Caches (Downloadgrößen) – `@AppStorage` ist dafür der SwiftUI-Weg, und das Backup sichert sie mit.
- Backup/Restore/Reset warten jetzt auf offene Hintergrund-Schreibvorgänge (nichts Altes landet auf wiederhergestellten Dateien).

## Navigation (`Features/Library/AppRouter.swift`, `Features/Launch/LaunchCoordinator.swift`)
- `AppRouter`: Seite, Spielseite, Suche, Bildschirmtastatur, Popups, Seitenreihenfolge, Controller-/Pfeiltasten-Logik. Jedes Layout (Classic, LayLow, später TV/Couch) zeichnet nur, was der Router sagt.
- `LaunchCoordinator`: Play (Sprachfassung, Spiel-Einstellungen, BIOS-Ersatz, fehlender Core), Bonus Round, einmalige Verdrahtung beim Start. Ein eigener libretro-Player oder „Eigenen Emulator hinzufügen“ setzt hier und in `EmulatorLauncher` an, nicht in den Ansichten.
- `RootView` (1004 → ~760 Zeilen) ist nur noch Fenster und Layout.

## Themes (`THEME-FORMAT.md`)
- Format 2: eine JSON-Datei mit Gruppen `colors`, `fonts`, `shape`, `layout`, `effects`, `assets`. Format 1 (flach) wird weiter gelesen; die eingebauten Themes sind umgestellt (verlustfrei geprüft).
- `assets` werden gelesen und geprüft, aber noch nicht gezeichnet → Grundlage für das Theme-Kit (KI erzeugt eine Datei + Bilder).

## Kataloge (`Core/CatalogStore.swift`, `Support/Catalogs/*.json`)
- `news-feeds`, `top-games`, `shaders`, `free-curated` sind Daten statt Code: `{ "catalog", "version", "updated", "items" }`, beim Bau eingebettet (`gen-resources.py`).
- Eine neuere, lesbare Kopie in `Application Support/RetroSlim/Catalogs/` gewinnt; ältere/kaputte/fremde werden ignoriert. `CatalogStore.list()` (Versionen, Herkunft), `install(_:validate:)`, `removeUpdate(_:)` (Rollback) für den späteren Updates-Bereich.
- Systeme und Emulatoren waren schon Daten (`default-config.json`, Versionsnummer + Migration).
- `emulator-history.json` (`Services/EmulatorHistory.swift`): jede Emulator-Installation mit Version, Pfad, Quelle, Datum – Grundlage für Update-Prüfung und Rollback.

## Nächste Schritte, die hierauf aufbauen
- ✅ Updates-Bereich (6.21.0): Sparkle für die App, Katalog-Updates über `CatalogStore.install`, Emulator-Updates/Rollback über `EmulatorHistory` + `EmulatorRollback` (alte .app unter `Emulators/Previous/<key>`), Code in `Services/Updates/`.
- Theme-Kit: `assets.background`/`logo`/`fonts` in `Theme` auswerten.
- TV/Couch-Modus: eigenes Layout, das `AppRouter` und `LaunchCoordinator` nutzt.
- Emulator-Fähigkeiten als Flags statt `control == "retroarch"` (Aufräumliste Punkt 4) – noch offen.

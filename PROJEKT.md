# RetroSlim – Übergabe für neue Chats

Stand: 2. Dezember 2026, 22:55 Uhr, Version 5.5.0 (gebaut, getestet), Konfiguration v13.
Im neuen Chat: „Lies Retro-Emulator/RetroSlim/PROJEKT.md und mach weiter.“

## Arbeitsweise des Nutzers
- Selbstständig arbeiten, kurze Antworten, keine Optionslisten. Bei echten Entscheidungen alles vorbereiten und nur fragen: „So würde ich es machen – umsetzen, ja oder nein?“
- Sauber und geordnet arbeiten, „mach keine Fehler“. Vor Abschluss bauen und testen.
- **Alte Projektdaten immer löschen, keine Backups.**
- **SteamGridDB-Schlüssel nie ausgeben oder committen.** Er steht nur in `Support/local-secrets.json` (gitignored), daraus wird `Core/LocalSecrets.swift` erzeugt (ebenfalls gitignored).
- **Keine ROMs, BIOS oder Keys kopieren** (auch nicht aus dem Ordner „ryu“). Die App liest die vom Nutzer gewählten Ordner direkt.
- **Effizient arbeiten** (Wunsch des Nutzers): wenig Fehler, sparsam mit Tokens, trotzdem Qualität. Konkret:
  - Nur die nötigen Dateiausschnitte lesen (grep/sed -n), nicht ganze Dateien; Änderungen gebündelt per Skript.
  - Vor dem Bauen Code gründlich prüfen (exhaustive switch, Optional-Bindings), damit ein Bau reicht.
  - **Compiler-Bremse vermeiden** (5.4.0 kostete das 14 statt 2 Minuten): keine mehrdeutigen Ausdrücke wie `[.white.opacity(…), .clear]` oder lange Modifier-Ketten mit Verläufen; Farben als `Color.white.opacity(…)`, Verläufe als typisierte `static let` (siehe `enum Glass`), große Ansichten in kleine Unteransichten mit typisierten `let` zerlegen. `build-app.sh` bricht nach 40 s pro Ausdruck ab und warnt ab 1,5 s – ein Bau dauert normal ~2:10 Min. Nie das Projekt während eines laufenden Baus austauschen (Absturz/hängende Prozesse).
  - Beim Ändern von Skripten per sed: danach `chmod +x` prüfen (sed -i entfernt das Ausführungsrecht).
  - Vor UI-Tests auf dem MacBook-Display kurz im Chat um Erlaubnis fragen.
  - Bauen: Am besten direkt auf dem Mac arbeiten (device_bash in `~/mnt/Retro-Emulator/RetroSlim`, neue Dateien per device_commit_files). Dann `tar czf ~/mnt/RetroLauncherDev/src.tgz --exclude=build --exclude=.DS_Store .`, in `~/mnt/RetroLauncherDev` die Schritte aus `redeploy.sh` von Hand ausführen (redeploy.sh selbst scheitert in der VM an /tmp; local-secrets.json über `$HOME` sichern), `touch requests/build`, ~160 s warten, `build-status`/`build.log` lesen.
  - Den Bau-Helfer (`auto-build.sh`, LaunchAgent) und `build-app.sh` nicht für beliebige Befehle erweitern – das wird blockiert. Zusätzliche Bau-Schritte auf dem Mac als `.command` vorbereiten und den Nutzer bitten, sie per Doppelklick auszuführen.
  - UI-Tests sparsam: Screenshots mit scale 0.4–0.5, Aktionen bündeln (computer_batch). Das App-Fenster liegt oft auf dem Retina-Display. Spielleiste bei hängendem RetroArch per Accessibility (app_click mit element_index im Leisten-Fenster) bedienen. Das RetroArch-Menü reagiert träge auf Tasten – möglichst vermeiden.
  - Antworten kurz, keine Zwischenberichte.
- Commit-Nachrichten enden mit den Zeilen `Co-Authored-By:` und `Claude-Session:` (aus der jeweiligen Sitzung).

## Orte
- Repo: GitHub `fitouriclaude/retroslim` (öffentlich), Branch `main`. Im Cloud-Container unter `/home/claude/retroslim`.
- Projekt auf dem Mac: `~/Desktop/Retro-Emulator/RetroSlim` (Quellen + `build/RetroSlim.app` + DMG).
- Weitere Ordner: `~/Desktop/Retro-Emulator/BIOS/<system>` (dreamcast, gba, pcengine, ps2, psp, psx, saturn), `Keys`, `ROMs`, `Skins` (eigene Themes, z. B. ozean.json).
- Spielesammlung des Nutzers: liegt außerhalb von Retro-Emulator (z. B. `~/Desktop/Spielesammlung`), über die Einstellungen gewählt.
- Monitore: MacBook (Retina) und DELL S2721HSX; die App öffnet meist auf dem DELL.

## Bauen und Testen (Bau-Helfer)
- LaunchAgent `local.retrolauncher.buildhelper` beobachtet `~/RetroLauncherDev/requests`.
- Ablauf: Projekt als tar.gz nach `~/RetroLauncherDev/` legen, nach `~/RetroLauncherDev/project` entpacken (vorher `Support/local-secrets.json` sichern und danach zurücklegen), dann `touch ~/RetroLauncherDev/requests/build`. Nach ca. 2–3 Minuten stehen in `build-status` „success/failed …“ und in `build.log` die Selbsttests (✔︎/✘).
- Danach `build/RetroSlim.app` und das DMG nach `~/Desktop/Retro-Emulator/RetroSlim/build` kopieren (alte Version vorher löschen). Die App vorher über das Menü „RetroSlim beenden“ schließen (bei offenem Sheet greift das nicht).
- Löschen in verbundenen Ordnern braucht pro Sitzung `device_request_delete_permission` (Desktop und `~/RetroLauncherDev`).
- Bauen: `scripts/build-app.sh` (direkt mit swiftc, weil SwiftPM in den CLT des Nutzers defekt ist), `scripts/gen-resources.py` bettet Konfiguration, Skins, Texturkatalog und LocalSecrets ein, `scripts/make-dmg.sh`, Selbsttest mit `RetroSlim --selftest`.
- Signatur: lokales Zertifikat „RetroLauncher Local“ (`scripts/setup-signing.sh`, vom Nutzer freigegeben). Dadurch fragt macOS nach Neubauten nicht erneut nach Ordnerzugriff.
- GitHub Actions (`.github/workflows/build.yml`): macOS-Runner sind oft nicht verfügbar, deshalb ist der Bau-Helfer der Hauptweg.
- UI-Tests über Computer use (RetroSlim, RetroArch, PCSX2-v2.9.162 freigeben). Systemfenster (UserNotificationCenter) muss der Nutzer selbst beantworten. Kein Zugriff auf `~/Library/Application Support` (von macOS gesperrt).

## Technik in Kürze
- SwiftUI, macOS 14+, Apple Silicon, `@Observable` mit `@MainActor`, Abhängigkeiten über die Environment.
- Konfiguration: `Support/default-config.json`, Version in `Core/Config.swift` (`currentVersion`). **Bei Änderungen an Emulator- oder Systemvorgaben die Version erhöhen**, sonst greift die Migration (`ConfigStore`) nicht. Übernommen werden Ordner, BIOS, Erscheinungsbild, Emulatorpfade, Einstellungen pro System, Spielfenster und Controller.
- `LaunchPlanner`: Platzhalter ({rom} {core} {bios} {winX/Y/W/H} {qtGeometry} …), INI-Patcher mit `create` und `remove`, `basePatches` je Emulator und System.
- Emulatoren: RetroArch (Cores, Steuerung über UDP-Port 55355), PCSX2, Dolphin, PPSSPP, melonDS, mGBA, optional RPCS3. Fehlende RetroArch-Cores werden beim Start automatisch geladen.
- N64: Mupen64Plus-Next mit `mupen64plus-rdp-plugin = "parallel"` (Vulkan). GLideN64 mit OpenGL (glcore und gl) zeigt auf dem Mac nur ein schwarzes Bild.
- Fenstergröße: RetroArch über appendconfig, PCSX2 über `[UI] DisplayWindowGeometry` (Qt-Format), Dolphin über `RenderWindow*`, PPSSPP über `Window*`.
- Daten werden einmal geladen und dauerhaft gecacht (Cover, Infos, News, Homebrew). Jedes Spiel wird nur einmal automatisch versucht (`enrichment-attempted.json`), ein laufender Durchgang wird nach einem Scan nicht neu gestartet. Speedruns erst beim Öffnen der Details. Neu laden nur auf Wunsch („Fehlendes ergänzen“, „Alles neu laden“), News automatisch, wenn älter als 6 Stunden oder eine Quelle neu ist.
- Flüssiges Scrollen (5.1.0): keine `blur()`-Filter in Listen und Titelbildern (stattdessen winzige, weich hochskalierte Bilder, `CoverArt`-Stil `.glow`), Kachel-Schatten nur bei Hover, Platzhalter nur ohne Cover, Polarlicht ruhend, Startseite als `LazyVStack`, fehlende Infos im Speicher gemerkt.

## Funktionen (Stand)
- **Themes** (`Support/Skins/*.json`: layout classic/showcase/tv, effect none/vaporwave/aurora/meta, `headlineFont`): Klassisch, Showcase, TV-Modus, Vaporwave, Mitternacht, Darkmeta.
- **Sprachfassungen** (5.5.0, `Services/RomLanguage.swift`): `RomLanguage.detect` (No-Intro, GoodTools, [T+Ger]), `GroupedLibrary.build` fasst je System + bereinigtem Titel zusammen (Discs getrennt), Haupteintrag = beste Datei in bevorzugter Sprache (`quality`: [!], Rev, Beta/Proto/Hack abgewertet). `LibraryStore.games` enthält nur Haupteinträge; `variants(for:)`, `chosenLanguage`, `choose(language:)` (UserDefaults `romLanguages`), `effective(_:)` = gestartete Datei. Spielzeit zählt auf den Haupteintrag (`primaryId`), alte Einzel-Statistiken werden beim Scan übertragen (`UserDataStore.merge`). Detail-Popup: `LanguagePicker` unter dem Titel; Cheats/Spielstände gelten für die gewählte Fassung.
- **Liquid** (5.5.0): helles Glas-Theme, `effect: liquid`, `accentAdjustable` → Farbregler + 8 Vorschläge in Einstellungen → Themes (UserDefaults `customAccent`, `ActiveSkin.accent`). `LiquidBackdrop` (treibende Farbfelder, 15 fps, pausiert inaktiv), `LiquidCardShape` (milchiges Glas ohne Blur), `LiquidPill` (echtes `glassEffect` ab macOS 26, sonst Ersatz), `.glassTitle()` für große Überschriften. Eigener Typ heißt `GlassStyle` (SwiftUI hat ab macOS 26 selbst `Glass`).
- **Cover nie beschnitten** (5.5.0): `CoverArt(style: .card)` – Karte schmiegt sich ans Seitenverhältnis (Titelbild, Details, Showcase-Karussell, Galerie). `.plain` nur noch für Hintergründe.
- **Popup-Hintergrund** (5.5.0): `NSVisualEffectView` (withinWindow) + 42 % Schwarz.
- **App-Icon** (5.5.0): `Support/AppIcon.svg` (fette kursive Helvetica „Retro“/„Slim“, Schwarz-Weiß) → `AppIcon.iconset` (mit rsvg-convert erzeugt).
- **Titelbild (Klassisch)** pausiert den Auto-Wechsel, solange die Maus darauf ist. **Cheats** werden erst per Klick oder Suche aufgeklappt.
- **Darkmeta** (5.4.0, Stil nach oberhaeuser.info): Fast-Schwarz, Elfenbein-Akzent, Serifen-Überschriften (`headlineFont: serif`, New York medium), `Theme.glass`: Karten/Knöpfe/Titelbild als Glas ohne Blur (`enum Glass`, `GlassCardShape`, `HeroGlassEdge`), gedämpftes Titelbild. Hintergrund `MetaBackdrop`: Lichtfelder, Rasterlinien, Filmkorn (gekachelte Textur), zwei Fibonacci-Punktkugeln (`MetaDotField`, einmal gezeichnet, nur gedreht, TimelineView 30 fps, pausiert wenn die App inaktiv ist). Aktiv beim Nutzer. (Gelöscht in 5.3.0: Kompakt, Arcade-Automat, Retro-Magazin, Graphit, Game Boy, Famicom, Sammlerregal samt Verpackungs-Code.)
- **TV-Modus** (`Features/Home/TVHome.swift`): Kinobühne (68 % der Fensterhöhe) mit Screenshot rechts (pixelgenau, langsamer Kamerazoom), Konsolenlogo, Titel, Info-Chips, Spielen/Details/Favorit, Seitenpunkte, Auto-Wechsel alle 9 s. Reihen: Weiterspielen als breite Screenshot-Karten, Hochformat-Kacheln mit tvOS-Fokus und Lichtreflex, Konsolen-Kacheln, je System eine Reihe.
- **Startseiten-Rubriken** (`Features/Home/HomeSections.swift`): Reihenfolge/Sichtbarkeit in UserDefaults `homeSections` („recent,-top100,…“), Einstellungen → Startseite mit Drag & Drop (List.onMove) und Schaltern. Gilt für alle drei Aufbauten.
- Überall System-Logos statt Gerätefotos (Wikidata P154), einfarbig freigestellt (`Services/LogoProcessor.swift`, Cache `logo-<system>-mono6.png`, Verläufe werden voll deckend): hell auf dunklem, dunkel auf hellem Erscheinungsbild. Pro System in der Konfiguration: `logoFiles` (eigene Dateien, über en.wikipedia `Special:FilePath`, z. B. PlayStation-Schriftzug 1994–2009) und `logoScale` (32X: 0.78). Konfiguration v12. Seitenleiste ohne Symbole vor den Konsolen. Nintendo DS standardmäßig aus.
- Pfeil-Navigation (`PagedRow`, `RowArrow`) für alle Reihen und Titelbilder.
- Spielfenster mit Rahmen. Die Spielleiste (NSPanel, ohne Konsolenlogo, „Beenden“ in Weiß) erscheint bei Mausbewegung, verschwindet nach ca. 2 Sekunden Ruhe, lässt sich am Griff verschieben (Position gemerkt) und erscheint auf dem Bildschirm unter der Maus.
- **Retronews** (früher Gaming-News): nur Retro-Quellen – Szene (Time Extension, Retro Dodo), Hardware & Mods (RetroRGB, Hackaday Retro, Nicole Express), Homebrew (Indie Retro News), Emulation (Libretro). `HTMLText.largerImage` holt größere Bildfassungen (Hookshot small→large, WordPress -WxH, Ghost size/wN, Blogger s1600); `NewsImage` zieht kleine Bilder nicht hoch (Originalgröße auf Farbgrund). Alte Quellen werden aus dem Cache entfernt. „Aktualisieren“ meldet neue Meldungen.
- **Aktualisieren-Knöpfe**: Bilder mit `.fill` haben `.contentShape(Rectangle())` bzw. `allowsHitTesting(false)` (vorher fing das überstehende Titelbild auf der Homebrew-Seite die Klicks auf „Aktualisieren“ ab). Homebrew prüft mit Fortschritt, meldet „x neue Spiele“/„Alles aktuell“, Reihe „Neu hinzugekommen“, holt dabei auch die Homebrew-News.
- **Homebrew**: Seite mit Spielen aus Homebrew Hub (API `hh3.gbdev.io/api/search`, Dateien über raw.githubusercontent der gbdev- und nesdev-Datenbanken) für GB, GBC, GBA und NES. Highlights in der Konfiguration (`homebrew.highlights`). „Holen“ legt das Spiel unter `<ROM-Ordner>/<system>/Homebrew` ab. Darunter Homebrew-News (u. a. Indie Retro News).
- **N64-HD-Texturen funktionieren** (5.3.0, getestet mit SM64 Reloaded, 60 FPS): Ursache für Schwarzbild war ein GLideN64-Fehler im offiziellen Core auf macOS (PR libretro/mupen64plus-libretro-nx#664, offen). Der Nutzer hat den Core mit „N64-Core bauen.command“ gebaut → `~/RetroLauncherDev/n64core/mupen64plus_next_hd_libretro.dylib`; `build-app.sh` legt ihn nach `Contents/Resources/cores/`. `EmulatorLauncher` startet N64 mit installiertem Paket mit diesem Core (`-L` ersetzt), GLideN64, glcore, `EnableEnhancedHighResStorage` (einmalige .hts-Umwandlung, ~1 Min., danach sofort). Normale Starts stellen über basePatches wieder ParaLLEl-RDP ein.
- **HD-Texturen** (`Support/textures.json`, 12 Pakete): Spiel-ID aus der ISO (SYSTEM.CNF, UMD_DATA.BIN), sonst aus der Region im Dateinamen. Download mit Fortschritt, MediaFire-Links werden aufgelöst, Entpacken mit ditto/bsdtar (zip, 7z, rar, tar), danach Rechte setzen. Ablage im richtigen Zielordner, Textur-Laden im Emulator wird eingeschaltet.
  - Getestet: WipEout Fusion (SLUS-20462) und GTA San Andreas (SLUS-20946) für PCSX2.
- **Erster Klick** (5.0.1): `App/FirstMouse.swift` lässt Klicks in inaktive Fenster sofort wirken. Das Fenster der Spielleiste ist größer als die Leiste (Hinweise, Schatten) und nimmt Klicks nur an, wenn die Maus auf der Leiste ist (`updateMouseThrough`), damit der „Beenden“-Knopf darunter erreichbar bleibt. Getestet mit 720° (NES).
- **Umbenennung (5.2.0)**: RetroSlim; Bundle-ID `local.retrolauncher.app`, Zertifikat „RetroLauncher Local“, LaunchAgent und `~/RetroLauncherDev` bewusst unverändert. Daten wandern beim Start von `Application Support/RetroLauncher` nach `…/RetroSlim` (Symlink am alten Ort).
- **Popups statt Sheets** (`DesignSystem/Popup.swift`): X oben rechts, Esc, Klick daneben schließt. `OutsideClickWatcher` (NSEvent-Monitor) prüft innen/außen an einer unsichtbaren AppKit-Fläche unter dem Popup (`PopupFrameAnchor`), Titelleiste ausgenommen. Die dunkle Fläche dahinter fängt Klicks nur ab und schließt nicht selbst (sonst schlossen Bildflächen im Popup es).
- **Cheats** (`Services/CheatService.swift`, libretro-database): Rubriken per Stichwort (`CheatCategory`: Leben & Energie, Items & Waffen, Geld & Punkte, Aussehen & Figuren, Level & Freischalten, Spielwerte, Master-Codes, Sonstiges). Detailseite: Suche, Filter-Chips mit Anzahl, „Aktiv“, Liste mit fester Höhe (LazyVStack, angeheftete Rubrik-Köpfe), Laden im Hintergrund – flüssig auch bei 1.700+ Cheats (SM64). Spielleiste: aktive oben, Rest in Untermenüs je Rubrik. Übersicht mit Häkchen, Spielleiste „Cheats“, Umschalten per CHEAT_INDEX_PLUS/MINUS + CHEAT_TOGGLE, eingeschaltet ~6 s nach Start. Datei pro Start in `Application Support/RetroSlim/cheats-active/<Core>/<ROM>.cht`.
- **Spielleiste** gruppiert (Spiel / Spielstand / Cheats / Bild / Ton / „Mehr“).
- **Spielstände** importieren/exportieren (`Services/SaveStateService.swift`) für RetroArch-Systeme; PS2/Dolphin: Hinweis auf Memory-Card-Manager.
- Arcade-Schriftzug als Vektor (`DesignSystem/ArcadeWordmark.swift`).
- Weitere Funktionen: Top 100, Favoriten, Zufallsspiel (Würfel), Detailseite mit Wissenswertem, Speedruns und Bildern, Shader (CRT), Controller (PS4 voreingestellt).

## Offen
- GTA San Andreas: HD-Texturen im eigentlichen Spiel mit dem PS4-Controller prüfen (der Nutzer).
- Wenn PR #664 im offiziellen Core landet, kann der mitgelieferte N64-Core entfallen.

## Aktueller Arbeitsstand (2.12.2026, 23:20 Uhr)
5.5.0 gebaut, Selbsttests grün, liegt in `build/`, auf GitHub gepusht. Aktives Theme beim Nutzer: Liquid (wird gelöscht, siehe unten) – danach auf Klassisch/„Glas hell“ umstellen.

## NÄCHSTE AUFGABEN (5.6.0) – im neuen Chat der Reihe nach umsetzen
Arbeitsweise wie oben: erst alles umsetzen, bauen (~2 Min.), dann testen. Vor UI-Tests auf dem MacBook-Display NICHT mehr fragen (Nutzer hat es freigegeben). Sauber und geordnet, Aufgabenliste führen.

1. **Nur Deutsch.** Keine Mehrsprachigkeit (der frühere Auftrag „Deutsch/Englisch umschaltbar“ entfällt). Alle Texte der Oberfläche prüfen, dass sie deutsch sind.
2. **Retronews auf Deutsch.** Die besten deutschsprachigen Seiten der Retro- und Homebrew-Szene recherchieren (RSS-Feeds prüfen, z. B. per WebFetch) und die englischen Quellen ersetzen; Rubriken (Szene, Hardware & Mods, Homebrew, Emulation) beibehalten.
3. **Retronews: mehr Medien im Artikel.** Im Artikel mehr Bilder aus dem Beitrag zeigen (alle `<img>` aus content:encoded, größte Fassung über `HTMLText.largerImage`), Videos einbetten, wenn möglich (YouTube/Vimeo-Links aus dem Inhalt erkennen und als Vorschau mit Wiedergabe ohne Werbung, z. B. youtube-nocookie/Embed in WKWebView mit Inhaltsblocker). **Werbung ist verboten** – keine Werbebilder, keine Tracker, im Zweifel weglassen.
4. **Darkmeta überarbeiten** (Referenz: `Referenzen/darkmeta-glas-referenz.png`):
   - Punktkugeln raus (nicht spannend genug). Hintergrund wie in der Referenz: dunkles Grau/Schwarz mit geriffeltem, verzerrtem Glas-Raster (Lichtstreifen in Schwarz-Weiß), ruhig und hochwertig, performant (einmal gezeichnet).
   - Glaseffekt viel präsenter, „wie ein Tropfen“: Flächen und Knöpfe deutlich erhaben, innen ein weicher Lichtpunkt, kräftige helle Kante oben, tiefere Schatten darunter (wie die Kapsel und der runde X-Knopf in der Referenz). Ab macOS 26 echtes `glassEffect` nutzen, wo es passt.
   - Farbgebung Schwarz/Grau/Weiß wie die Referenz.
   - Serifenschrift raus. Stattdessen fette Helvetica-Optik wie im App-Icon (macOS: `Helvetica Neue` Bold bzw. SF; keine Mono-/Pixelschrift).
5. **Neues helles Theme „Glas“** statt Liquid: Liquid und den Farbregler komplett entfernen (Skin, `LiquidBackdrop`, `LiquidCardShape`, `LiquidPill`, `GlassTitle`, `AccentColorSection`, `accentAdjustable`, `customAccent`). Stattdessen eine Variante des klassischen hellen Apple-Themes mit mehr Fokus auf Glas: edel, ruhig, gläserne Karten/Knöpfe/Seitenleiste, Apple-Blau.
6. **Cover überall vollständig.** Jedes ROM-Titelbild komplett zeigen (auch Kacheln in Reihen/Rastern, Top 100, Favoriten, TV-Kacheln, Suche). Die Kärtchen darunter (Titel/Untertitel) bleiben gleich groß und bündig. `CoverArt(style: .card)` als Grundlage; Kachelhöhe einheitlich, Cover darin unten bündig.
7. **Rubriken auf jeder Seite verschiebbar.** Wie bei der Startseite (Einstellungen → Startseite) für alle Seiten mit Rubriken: Homebrew, Retronews, Top 100, Systemseiten, Detail-Popup (Übersicht-Abschnitte). In den Einstellungen übersichtlich: ein Reiter „Seiten“ mit Auswahl der Seite und Drag-&-Drop-Liste darunter.
8. **Mehr Bilder in den Spieldetails** („Bilder“): bis zu 5 Bilder, vor allem Ingame-Screenshots, keine doppelten (Bild-Hash vergleichen). Quellen: libretro-thumbnails (Snaps, Titles), SteamGridDB, Wikimedia Commons; Titel- und Boxbild nur, wenn sonst nichts da ist.
9. **Prüfen: startet die gewählte Sprachfassung wirklich?** `RootView.play` → `library.effective(game)`; testen mit einem Spiel, das mehrere Fassungen hat (Sprache wählen, starten, im Emulatorfenster bzw. `launcher.running?.game.fileName` prüfen). Auch Start aus Spielleiste/Zufallsspiel/Kontextmenü prüfen.


# RetroSlim – Übergabe für neue Chats

## Arbeitsregeln für Claude (immer zuerst lesen)

### Bildschirm (fest, Nutzer 5.12.)
- UI-Tests und App-Fenster **nur auf dem Retina-Display**. Der DELL gehört dem Nutzer – dort nichts öffnen, verschieben oder anklicken.
- Test-Starts immer mit `scripts/test-launch.sh [App-Pfad]` (beendet RetroSlim, startet mit `RETROSLIM_SCREEN=builtin` → Fenster auf dem eingebauten Display, und `RETROSLIM_FRAMELOG=1` → 3D-Box-Framezeiten in `$TMPDIR/retroslim-frames.log`). Normale Starts des Nutzers behalten die gemerkte Position.
- Bildschirmfotos für den Nutzer: `screencapture` hat keine Freigabe → `computer_batch` zoom mit `save_to_disk` (vorher `app_release`).

### Token-Effizienz
- Ein Chat = ein Aufgabenpaket. Ist das Paket fertig: PROJEKT.md aktualisieren und mir sagen: „Paket erledigt – bitte neuen Chat starten.“
- Wird ein Chat lang (ca. 40+ Schritte, viele Screenshots oder ein Themenwechsel), melde dich: „Chat wird lang – Übergabe vorbereiten?“ Dann den Stand in PROJEKT.md schreiben.
- Screenshots nur, wenn wirklich nötig.
- Dateien gezielt lesen, nicht das ganze Projekt.

### Modellwahl
Prüfe zu Beginn jedes Pakets, ob das Modell passt, und sag es mir in einem Satz:
- Sonnet: kleine Fixes, CSS, Texte, Abstände, Farben, einfache Bugs.
- Opus: neue Features, Architektur, Logik über mehrere Dateien, knifflige Bugs.

### Logik mitdenken
- Jedes Feature komplett bauen, inklusive Logik (Speichern, Anzeigen, Leerzustände, Fehlerfälle).
- Erledigte Punkte immer mit ✅/⬜ abhaken.

### Diese Datei schlank halten
- Nur aktueller Stand, Entscheidungen, Struktur und offene Punkte. Kein Verlauf.
- Am Ende jedes Pakets Erledigtes zu einer Zeile kürzen.

### Aufgaben
- Offene Aufgaben stehen in AUFGABEN.md. Abgeschlossene Pakete dort mit ✅ abhaken.


Stand: 7. Dezember 2026, Version 6.22.0 (Ersteinrichtung „One Button“, Aufgabe 10), Konfiguration v30. GitHub-Stand 6.21.0 (main 76460f7, Release v6.21.0) – Push nur nach Rückfrage, über Bundle + Cloud-Thread.
Verlauf (alte „Neu in …“-Abschnitte) liegt in den Backups (`Backups/src-*.tgz`, PROJEKT.md bis 6.12.2026 01:43).
Im neuen Chat: „Lies Retro-Emulator/RetroSlim/PROJEKT.md und mach weiter.“

## Quelle der Wahrheit
- **Nur `~/Desktop/Retro-Emulator/RetroSlim`.** `~/RetroLauncherDev/project` ist nur Bauordner (enthält eine veraltete PROJEKT.md-Kopie bis zum nächsten Einspielen): nie dort bearbeiten, vor jedem Bau neu aus dem Desktop-Ordner per tar einspielen. Neue Chats: Ordner `~/Desktop/Retro-Emulator` anfragen, nicht RetroLauncherDev zuerst.


## Fahrplan
- Reihenfolge und offene Pakete: `AUFGABEN.md` (Paket 8 „DOS & eXo-Import“ ✅ → Fundament ✅ (7.12., Details `FUNDAMENT.md`) → GitHub-Push nach Rückfrage).
- Aufräum-Empfehlungen aus der Architektur-Prüfung: `PRUEFUNG.md` Abschnitt 4.

## Arbeitsweise des Nutzers
- Selbstständig arbeiten, kurze Antworten, keine Optionslisten. Bei echten Entscheidungen alles vorbereiten und nur fragen: „So würde ich es machen – umsetzen, ja oder nein?“
- Sauber und geordnet arbeiten, „mach keine Fehler“. Vor Abschluss bauen und testen.
- **Kurze Backups (Wunsch 4.12.):** vor jedem größeren Umbau und nach jedem Paket **nur** `scripts/backup.sh` ausführen. Es rotiert selbst: ab 5 Backups wird das älteste umbenannt und überschrieben, es wird nie gelöscht. Deshalb braucht es keine Löschfreigabe (Wunsch des Nutzers 5.12.: keine Freigaben dafür). Sonst gilt: alte Projektdaten löschen.
- **SteamGridDB-Schlüssel nie ausgeben oder committen.** Er steht nur in `Support/local-secrets.json` (gitignored), daraus wird `Core/LocalSecrets.swift` erzeugt (ebenfalls gitignored).
- **Keine ROMs, BIOS oder Keys kopieren** (auch nicht aus dem Ordner „ryu“). Die App liest die vom Nutzer gewählten Ordner direkt.
- **Effizient arbeiten** (Wunsch des Nutzers): wenig Fehler, sparsam mit Tokens, trotzdem Qualität. Konkret:
  - Nur die nötigen Dateiausschnitte lesen (grep/sed -n), nicht ganze Dateien; Änderungen gebündelt per Skript.
  - Vor dem Bauen Code gründlich prüfen (exhaustive switch, Optional-Bindings), damit ein Bau reicht.
  - **Compiler-Bremse vermeiden** (5.4.0 kostete das 14 statt 2 Minuten): keine mehrdeutigen Ausdrücke wie `[.white.opacity(…), .clear]` oder lange Modifier-Ketten mit Verläufen; Farben als `Color.white.opacity(…)`, Verläufe als typisierte `static let` (siehe `enum Glass`), große Ansichten in kleine Unteransichten mit typisierten `let` zerlegen. `build-app.sh` bricht nach 40 s pro Ausdruck ab und warnt ab 1,5 s – ein Bau dauert normal ~2:10 Min. Nie das Projekt während eines laufenden Baus austauschen (Absturz/hängende Prozesse).
  - Beim Ändern von Skripten per sed: danach `chmod +x` prüfen (sed -i entfernt das Ausführungsrecht).
  - UI-Tests auf dem Retina-Display sind grundsätzlich erlaubt (Nutzer, 4.12.) – nicht mehr im Chat nachfragen. Nur die Mac-Freigabe der Apps pro Sitzung bleibt.
  - Den Bau-Helfer (`auto-build.sh`, LaunchAgent) und `build-app.sh` nicht für beliebige Befehle erweitern – das wird blockiert. Zusätzliche Bau-Schritte auf dem Mac als `.command` vorbereiten und den Nutzer bitten, sie per Doppelklick auszuführen.
  - UI-Tests sparsam: Screenshots mit scale 0.4–0.5, Aktionen bündeln (computer_batch). Das App-Fenster liegt oft auf dem Retina-Display. Spielleiste bei hängendem RetroArch per Accessibility (app_click mit element_index im Leisten-Fenster) bedienen. Das RetroArch-Menü reagiert träge auf Tasten – möglichst vermeiden.
  - Antworten kurz, keine Zwischenberichte.
- **Modellwahl**: Vor jedem Paket kurz empfehlen, welches Modell passt (Opus für Umbauten/Fehlersuche/Design, Sonnet für normale Funktionen, Haiku für Notizen, kleine Edits, Warten auf Baus). Umstellen macht der Nutzer selbst (/model).
- **Arbeiten in Paketen**: Liste in Gruppen von 3–5 zusammenhängenden Punkten abarbeiten, je Gruppe ein Bau + ein Test am Ende (Bildschirm nur am Anfang und Ende). Optik-Änderungen in einer Gruppe bündeln und dem Nutzer einmal zeigen.
- **Logik hinter Aufgaben mitdenken** (Wunsch des Nutzers): zu jeder Funktion auch das Drumherum bauen, z. B. gespeicherte Artikel brauchen eine Anzeige („Saved“-Filter/-Reihe), Zähler, Entfernen, Speichern über Neustarts.
- Commit-Nachrichten enden mit den Zeilen `Co-Authored-By:` und `Claude-Session:` (aus der jeweiligen Sitzung).

## Wording-Stil (Nutzer 5.12., gilt für alle UI-Texte, Englisch)
- Ton: wie ein guter Freund, der sich mit Spielen auskennt – sympathisch, direkt, kurz, ab und zu ein trockener Seitenhieb. Nie albern, nie Memes, keine Wortspiele, die man erklären muss.
- Seitenhiebe gegen Backlog, Sammelwut, BIOS-Ärger, andere Launcher – nie gegen den Geschmack des Nutzers. Höchstens ein Witz pro Ansicht.
- Persönlichkeit gehört in Leerzustände, Laden, Erfolgsmeldungen, Hinweise, Tooltips, Einrichtung. Knöpfe und Menüs bleiben schlicht und klar (Play, Get, Save).
- Fehler: erst was passiert ist, dann was hilft (am besten ein Klick); höchstens ein leichter Ton, nie Schuld zuweisen.
- Form: Kurzformen ok (you’re, it’s), typografische Zeichen ’ “ ” –, Auslassung „ …“, kaum Ausrufezeichen, keine Emojis (außer 🏆 bei Erfolgen).
- Beispiele: „Still up?“ (Gruß nachts), „That backlog won’t play itself.“, „No cheats for this one. Looks like you’ll have to get good.“, „Wikipedia has nothing on this one. A true deep cut.“

## Zugänge / API-Schlüssel (nur kostenlos, schnelle Registrierung)
- Alle Schlüssel nur in `Support/local-secrets.json` (gitignored) → `Core/LocalSecrets.swift` (`SECRET_KEYS` in `gen-resources.py`). Nie ausgeben oder committen.
- Vorhanden: `steamGridDBKey`.
- Platzhalter (leer, Nutzer trägt selbst ein): `igdbClientId`/`igdbClientSecret` (IGDB über Twitch: dev.twitch.tv/console/apps, 2FA nötig; Screenshots, Artworks, Videos-IDs), `retroAchievementsUser`/`retroAchievementsKey` (retroachievements.org/settings → Keys; Erfolge pro Spiel).
- Bewusst NICHT: ScreenScraper (API braucht Entwickler-Zugang per Forum-Anfrage).
- MobyGames: API inzwischen kostenpflichtig (Nutzer 5.12.) → nicht verwenden.
- Schlüsselfrei, selbst einbaubar: libretro-thumbnails, Wikidata/Commons, dt. Wikipedia, Homebrew Hub, LaunchBox Games DB (`Metadata.zip`, Screenshots/Fanart).
- Neue Funktionen mit Schlüssel nur aktivieren, wenn der Schlüssel nicht leer ist.


## Orte
- Projekt auf dem Mac: `~/Desktop/Retro-Emulator/RetroSlim` (Quellen + `build/RetroSlim.app` + DMG).
- Weitere Ordner: `~/Desktop/Retro-Emulator/BIOS/<system>` (dreamcast, gba, pcengine, ps2, psp, psx, saturn), `Keys`, `ROMs`, `Skins` (eigene Themes, z. B. ozean.json).
- Spielesammlung des Nutzers: liegt außerhalb von Retro-Emulator (z. B. `~/Desktop/Spielesammlung`), über die Einstellungen gewählt.
- Monitore: MacBook (Retina) und DELL S2721HSX; die App öffnet meist auf dem DELL.


## Bauen und Testen
- Claude arbeitet direkt auf dem Mac (Bash). Bau: `tar czf ~/RetroLauncherDev/src.tgz --exclude=build --exclude=.DS_Store .` im Projektordner, dann `~/RetroLauncherDev/redeploy.sh` (spielt ein, sichert local-secrets.json, startet den Bau-Helfer). Ergebnis nach ~3 Min. in `~/RetroLauncherDev/build-status` und `build.log` (Selbsttests ✔︎/✘). Warten per Hintergrund-Befehl (`until grep … build-status`), nie das Projekt austauschen, solange „running“.
- Schneller Vorab-Check ohne Bau: `swiftc -typecheck` mit denselben Flags wie `scripts/build-app.sh` (plus `-D PRIVATE_FEATURES`), ~1 Min.
- Bau-Helfer: LaunchAgent `local.retrolauncher.buildhelper` beobachtet `~/RetroLauncherDev/requests` (`auto-build.sh`: build-app.sh → `--selftest` → make-dmg.sh). Nicht für beliebige Befehle erweitern.
- `scripts/build-app.sh` baut direkt mit swiftc (SwiftPM ist in den CLT des Nutzers defekt), bricht nach 40 s pro Ausdruck ab. `scripts/gen-resources.py` bettet Konfiguration, Skins, Texturkatalog und LocalSecrets ein. `scripts/make-dmg.sh` packt das DMG (Hintergrund `Support/dmg-background.png` aus `scripts/make-dmg-background.swift`, Layout `Support/dmg-DS_Store` einmalig über „DMG-Fenster einrichten.command“).
- App-Icon: `Support/AppIcon-1024.png` (finales Kassetten-Icon „RS“) → `Support/AppIcon.iconset` (per sips), `build-app.sh` macht daraus die .icns.
- Signatur: lokales Zertifikat „RetroLauncher Local“ (`scripts/setup-signing.sh`), dadurch keine erneuten Ordnerfreigaben nach Neubauten.
- Test-Start: `scripts/test-launch.sh [App]` – alle App-Fenster (auch Einstellungen, Spielleiste, Spielfenster) landen auf dem Retina (`BuiltInScreenPin`).
- App-Updates (Sparkle 2.10.1, MIT): `scripts/fetch-sparkle.sh` legt `Vendor/Sparkle.framework` ab (gitignored), Werkzeuge in `~/RetroLauncherDev/tools/sparkle/bin`. Release: nach dem Bau `scripts/make-release.sh` → `build/release/` (DMG + signierter `appcast.xml`, Notizen aus `Support/Catalogs/whats-new.json`), beides an das GitHub-Release `v<Version>` hängen (als „latest“). Privater EdDSA-Schlüssel nur in `Support/local-secrets.json` (`sparklePrivateKey`), öffentlicher in `Support/Info.plist`. Stilprüfung ohne Release: `RETROSLIM_UPDATE_DEMO=offer|whatsnew scripts/test-launch.sh`. Ganzer Ablauf ohne GitHub: zweite Version bauen, als .zip signieren, lokalen Appcast per `python3 -m http.server` anbieten und `RETROSLIM_FEED_URL=http://localhost:8765/appcast.xml` setzen (`SULastCheckTime` löschen erzwingt den stillen Check). Ablauf (Entscheidung 7.12., Entwurf C): still laden → beim Beenden installieren → „What’s new“; die ersetzte Version liegt in `Application Support/RetroSlim/Previous` („Back to …“), danach wird die neuere nur noch von Hand geholt (`updates.heldBack`). Karte A nur, wenn „Update everything by itself“ aus ist.
- Veröffentlichen ohne den Nutzer (ab 7.12.): Bundle mit Branch `release/<version>` (Ordner `release/<version>/` mit DMG per `git add -f`, appcast.xml, notes.md) → Koordinator pusht aus der Cloud → `.github/workflows/release.yml` legt das GitHub-Release an. Details `docs/RELEASE.md`. Lokaler Klon `retroslim-github` steht auf 76460f7; vor dem Sync per rsync daran denken: `.github` und `docs` liegen auch in RetroSlim.
- GitHub Actions (`.github/workflows/build.yml`): macOS-Runner oft nicht verfügbar, Bau-Helfer ist der Hauptweg.

## Technik in Kürze
- SwiftUI, macOS 14+, Apple Silicon, `@Observable` mit `@MainActor`, Abhängigkeiten über die Environment.
- Konfiguration: `Support/default-config.json`, Version in `Core/Config.swift` (`currentVersion`). **Bei Änderungen an Emulator- oder Systemvorgaben die Version erhöhen**, sonst greift die Migration (`ConfigStore`) nicht. Übernommen werden Ordner, BIOS, Erscheinungsbild, Emulatorpfade, Einstellungen pro System, Spielfenster und Controller.
- `LaunchPlanner`: Platzhalter ({rom} {core} {bios} {winX/Y/W/H} {qtGeometry} …), INI-Patcher mit `create` und `remove`, `basePatches` je Emulator und System.
- Emulatoren: RetroArch (Cores, Steuerung über UDP-Port 55355), PCSX2, Dolphin, PPSSPP, melonDS, mGBA, optional RPCS3. Fehlende RetroArch-Cores werden beim Start automatisch geladen.
- N64: Mupen64Plus-Next mit `mupen64plus-rdp-plugin = "parallel"` (Vulkan). GLideN64 mit OpenGL (glcore und gl) zeigt auf dem Mac nur ein schwarzes Bild.
- Fenstergröße: RetroArch über appendconfig, PCSX2 über `[UI] DisplayWindowGeometry` (Qt-Format), Dolphin über `RenderWindow*`, PPSSPP über `Window*`.
- Daten werden einmal geladen und dauerhaft gecacht (Cover, Infos, News, Homebrew). Jedes Spiel wird nur einmal automatisch versucht (`enrichment-attempted.json`), ein laufender Durchgang wird nach einem Scan nicht neu gestartet. Speedruns erst beim Öffnen der Details. Neu laden nur auf Wunsch („Fehlendes ergänzen“, „Alles neu laden“), News automatisch, wenn älter als 6 Stunden oder eine Quelle neu ist.
- Flüssiges Scrollen (5.1.0): keine `blur()`-Filter in Listen und Titelbildern (stattdessen winzige, weich hochskalierte Bilder, `CoverArt`-Stil `.glow`), Kachel-Schatten nur bei Hover, Platzhalter nur ohne Cover, Polarlicht ruhend, Startseite als `LazyVStack`, fehlende Infos im Speicher gemerkt.
- **Persistenz (Fundament 7.12.)**: alle JSON-Dateien über `Core/JSONFileStore<T>` (`.support(name)`/`.cache(name)`, Schreiben off-main über `BackgroundWriter`, `flush()` vor Restore/Reset/Beenden). Spiel-Einstellungen (Shader-Overrides, ROM-Sprache, Adventure-Sprache) in `game-settings.json` (`Services/GameSettingsStore`), einmalige Migration aus UserDefaults – alte Keys werden erst nach erfolgreichem Zurücklesen gelöscht. UserDefaults nur noch für UI-Vorlieben.
- **Routing/Start**: `Features/Library/AppRouter` (Route, Auswahl, Suche, Detail, Controller-Ereignisse) und `Features/Launch/LaunchCoordinator` (Play, Surprise/Bonus Round, Start-Verdrahtung). `RootView` ist nur noch Fenster + Layout.
- **Themes**: Format 2 (eine JSON-Datei: Farben, `fonts`, `shape`, `layout`, `effects`, `assets`), Format 1 wird weiter gelesen. Spezifikation für ein späteres KI-Theme-Kit: `THEME-FORMAT.md`. Assets werden importiert, aber noch nicht gezeichnet.
- **Kataloge**: `Support/Catalogs/*.json` (news-feeds, top-games, shaders, free-curated) mit Version; `Core/CatalogStore` nimmt eine neuere, gültige Kopie aus `Application Support/RetroSlim/Catalogs/` (Grundlage für Updates ohne neue App). Eingebettet von `scripts/gen-resources.py` → `Core/BuiltInCatalogs.swift`.
- **Emulator-Verlauf**: `emulator-history.json` (`Services/EmulatorHistory`, letzte 10 Installationen je Emulator) – Grundlage für späteren Rollback.
- Leerlauf: Dauer-Animationen (Vaporwave-Gitter, Header-Pager, Auto-Wechsel, Home-3D-Box) pausieren, wenn die App nicht vorn ist (`AppActivity.shared.live`) oder eine Seite darüber liegt (Environment `pageCovered`). Gemessen 0 % CPU im Hintergrund.

## Funktionen & Code-Landkarte (Stand 6.20.0)
- **DOS & eXo** (Paket 8, Plan/Stand in `PAKET8.md`): `Services/DOS/` – eXo-Sammlungen werden beim Scan erkannt und an Ort und Stelle gelesen (Layout als Daten in `systems[].exo`), Spiele beim ersten Play entpackt, eXo-Konfigs für DOSBox Staging übersetzt (`DOSConfig`). Nie eXo-Downloads; Gratis-DOS-Spiele nur als Links (`systems[].freeElsewhere`).
- **Bibliothek**: `LibraryScanner` (Systeme über Ordnernamen/Endungen, Sprachfassungen `RomLanguage`, Sofortstart per Snapshot), Seiten in `Features/Library` (`RootView` = Fenster/Layout, `AppRouter` = Routing/Controller, `Features/Launch/LaunchCoordinator` = Start), Alphabet-Leiste ab 40 Spielen.
- **Start/Emulatoren**: `LaunchPlanner` (Platzhalter, INI-Patches), `EmulatorLauncher` (Sitzung, Spielzeit), `EmulatorInstaller` (Downloads aus offiziellen Quellen nach ~/Applications), `BiosFallback` (BIOS-frei wo möglich), `ScummVMDetect`, Spielleiste `Features/GameBar` (NSPanel, RetroArch-Steuerung über UDP 55355, Rewind über `RetroArchHold`).
- **N64**: Mupen64Plus-Next mit Vulkan (parallel); für HD-Texturen mitgelieferter GLideN64-Core aus „Build N64 Core.command“ (PR #664) in `~/RetroLauncherDev/n64core` – entfällt, wenn der PR offiziell landet.
- **Spielseite** (`Features/Detail`): 3D-Box (`BoxArt3D.swift`, SceneKit, Box-Persönlichkeit, pausiert bei inaktivem Fenster), Sterne (`RatingService`: Wikidata → LaunchBox), Backstory/Trivia, Cheats (`CheatService`, libretro-database), Save States, Erfolge (`AchievementService`), Speedruns, CRT-Header.
- **Box-Rückseite ohne Scan** (`BoxTextures.back`, Regel des Nutzers): Boxfarbe, Ingame-Bild oben wie aufgedruckt, darunter Kurztext 3–4 Sätze (Wikipedia bzw. Homebrew-Beschreibung), Systemname klein unten. Ohne Text kein Bild (Rückseite nur mit Farbe + Systemname). Bild bei Homebrew: das zweitbeste Screenshot (`HomebrewCoverMaker.shots`). Bilder, die die Box nutzt, müssen auch im Overview der Spielseite erscheinen (gilt für alle heruntergeladenen Spiele).
- **Cover & Infos**: `ArtworkProvider`-Kette (manuelles Cover → libretro → LaunchBox → Hasheous), `MetadataService` (en.wikipedia/Wikidata), `EnrichmentService` (einmal pro Spiel), Texte immer Englisch (`EnglishText`).
- **Home** (`Features/Home`): LayLow v3 mit `BoxHero` (Kopf mit 3D-Box + Pager), Rubriken per Einstellungen → Seiten; weitere Layouts Classic/Showcase/TV.
- **Free games** (`Features/Homebrew`, `Services/FreeCatalog`): ein Katalog über Homebrew Hub, SMS Power!, Retrobrews, ScummVM-Adventures, kuratiertes Internet Archive; nur legal freigegebene Spiele. Privat (gitignored): `Sources/RetroSlim/Private/` mit `-D PRIVATE_FEATURES`.
- **Retronews** (`Features/News`, `NewsService.builtInFeeds`, 19 Feeds): kompakte Liste, Artikel-Popup mit Medienbühne, Speichern per Herz (`saved-news.json`). Quellen werden nur unter Einstellungen → About genannt.
- **Bonus Round** (`RandomReveal.swift` + `BonusGames.swift`): Hütchenspiel, Türen, Karten (mit „was in den anderen war“) und Mini-Spiele Schere-Stein-Papier, Tic Tac Toe, Trickmünze, Erkennst-du-das-Spiel (verpixelter Screenshot aus Top 100, im Hintergrund vorbereitet), Glücksrad, Würfelduell, Memory, Fake-Absturz. Verlieren = schlechtestbewertetes Spiel (E.T. Atari, falls vorhanden). Überspringen nur mit Esc/Controller-Zurück.
- **Controller**: `ControllerManager` + `HIDGamepads`, räumlicher Fokus `FocusEngine`, Controller-Modus, Bildschirmtastatur.
- **Einstellungen** (`Features/Settings`, 11 Reiter inkl. Backup und About), Themes `Support/Skins/*.json`.
- **Ersteinrichtung** (Aufgabe 10, Entwurf „A · One Button“ + Regal-Finale, Artifact B2H9C7SB2uQospEDuxVF7w): `Features/Onboarding/OnboardingView` (Willkommen → „Set me up“ → Live-Liste → Regal mit Zahlen; leer: „Show me where“ / „Get free games“ → `~/ROMs` + Free games), Ablauf in `FirstRunSetup` (Spiele → BIOS → Emulatoren über `EmulatorInstaller` laufen parallel weiter → Cover → Import OpenEmu/ES-DE, einmal pro Mac). Suchorte als updatebarer Katalog `Support/Catalogs/setup-places.json` (`SetupPlaces`); Reihenfolge Home-Standardorte → Desktop/Dokumente/Downloads → externe Laufwerke (nur als Fallback). Spiel mit noch ladendem Emulator startet automatisch, sobald er da ist (`LaunchCoordinator.play`). Controller: Hauptknopf ist sofort fokussiert. Stilprüfung offscreen: `--snapshot <dir> --page setup-welcome|setup-running|setup-done|setup-empty 1100`.
- **Selbsttests**: `App/SelfTest.swift` (`RetroSlim --selftest`, 210 Prüfungen; Fundament-Tests in `App/SelfTestFoundation.swift`).

## Offen
- Ergebnisse und offene Punkte der Gesamtprüfung: `PRUEFUNG.md`.
- API-Schlüssel IGDB + RetroAchievements trägt der Nutzer selbst in `local-secrets.json` ein.
- GTA San Andreas: HD-Texturen im Spiel mit PS4-Controller prüfen (Nutzer).

## Hinweise für die Zusammenarbeit (gelernt)
- **GitHub-Push**: Repo zuerst per `add_repo` (fitouriclaude/retroslim, access "push") zur Sitzung hinzufügen, dann im Container `/home/claude/retroslim` committen und `git -c push.negotiate=true push origin main`. Nutzer vorher fragen (öffentliche Ablage). Projektstand ohne local-secrets.json/LocalSecrets.swift.
- **Lange Wartebefehle** (sleep > 1 Min.) vermeiden bzw. kurz halten – der Nutzer unterbricht sonst. Bau starten, dann in kurzen Abfragen `build-status` prüfen. Nie das Projekt austauschen, solange `build-status` „running“ zeigt.
- **UI-Tests**: App öffnet oft auf dem DELL – dann mit den Hintergrund-Werkzeugen (`app_*`, element_index) arbeiten. Nicht ins Suchfeld tippen (Eingaben kamen verstümmelt an). Beenden über Menü „„RetroSlim“ beenden“.
- Der Nutzer entscheidet Optik gern nach Ansicht – Änderungen klein halten und vor großen Umbauten kurz fragen.

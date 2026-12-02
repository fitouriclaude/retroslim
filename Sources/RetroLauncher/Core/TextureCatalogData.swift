// Automatisch erzeugt aus Support/textures.json – nicht von Hand bearbeiten.
enum TextureCatalogData {
    static let json = ###"""
{
  "hinweise": [
    "HD-Texturen-Katalog. Jeder Eintrag: Spiel (match = Titel ohne Sonderzeichen), Spiel-IDs je Region, Download, Inhalt im Archiv, Ziel.",
    "contentFolder = Ordnername im Archiv, contentMarker = Datei, deren Ordner der Inhalt ist; sonst Archivwurzel (Hüllordner werden übersprungen).",
    "target wird relativ zum Texturordner des Emulators angelegt; {id} = erkannte Spiel-ID.",
    "Eigene Einträge: Datei textures.json in ~/Library/Application Support/RetroLauncher/ anlegen (gleiches Format), sie ergänzt diesen Katalog."
  ],
  "emulators": {
    "pcsx2": {
      "name": "PCSX2",
      "root": "~/Library/Application Support/PCSX2/textures",
      "systems": [
        "ps2"
      ],
      "emulator": "pcsx2",
      "enable": [
        {
          "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
          "section": "EmuCore/GS",
          "key": "LoadTextureReplacements",
          "value": "true",
          "create": true
        },
        {
          "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
          "section": "EmuCore/GS",
          "key": "LoadTextureReplacementsAsync",
          "value": "true",
          "create": true
        },
        {
          "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
          "section": "EmuCore/GS",
          "key": "PrecacheTextureReplacements",
          "value": "true",
          "create": true
        }
      ]
    },
    "dolphin": {
      "name": "Dolphin",
      "root": "~/Library/Application Support/Dolphin/Load/Textures",
      "systems": [
        "gc",
        "wii"
      ],
      "emulator": "dolphin",
      "enable": [
        {
          "file": "~/Library/Application Support/Dolphin/Config/GFX.ini",
          "section": "Settings",
          "key": "HiresTextures",
          "value": "True",
          "create": true
        },
        {
          "file": "~/Library/Application Support/Dolphin/Config/GFX.ini",
          "section": "Settings",
          "key": "CacheHiresTextures",
          "value": "True",
          "create": true
        }
      ]
    },
    "ppsspp": {
      "name": "PPSSPP",
      "root": "~/.config/ppsspp/PSP/TEXTURES",
      "systems": [
        "psp"
      ],
      "emulator": "ppsspp",
      "enable": [
        {
          "file": "~/.config/ppsspp/PSP/SYSTEM/ppsspp.ini",
          "section": "Graphics",
          "key": "ReplaceTextures",
          "value": "True",
          "create": true
        }
      ]
    },
    "mupen64plus": {
      "name": "RetroArch · Mupen64Plus-Next",
      "root": "{bios}/Mupen64plus/hires_texture",
      "systems": [
        "n64"
      ],
      "emulator": "retroarch",
      "core": "mupen64plus_next",
      "enable": [
        {
          "file": "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next/Mupen64Plus-Next.opt",
          "section": "",
          "key": "mupen64plus-txHiresEnable",
          "value": "\"True\"",
          "create": true
        },
        {
          "file": "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next/Mupen64Plus-Next.opt",
          "section": "",
          "key": "mupen64plus-txHiresFullAlphaChannel",
          "value": "\"True\"",
          "create": true
        }
      ],
      "unavailable": "Auf dem Mac zeigt der N64-Emulator mit HD-Texturen (GLideN64/OpenGL) nur ein schwarzes Bild. Das Spiel läuft deshalb mit ParaLLEl-RDP, das keine HD-Texturen lädt."
    }
  },
  "packs": [
    {
      "id": "wipeout-fusion",
      "title": "WipEout Fusion HD",
      "system": "ps2",
      "emulator": "pcsx2",
      "match": [
        "wipeoutfusion"
      ],
      "ids": {
        "USA": "SLUS-20462",
        "Europe": "SCES-50005"
      },
      "author": "sethvm",
      "page": "https://github.com/sethvm/WipEout-Fusion-HD-Texture-Pack",
      "download": "https://github.com/sethvm/WipEout-Fusion-HD-Texture-Pack/archive/refs/heads/master.zip",
      "contentFolder": "replacements",
      "target": "{id}/replacements",
      "note": "Schriften, Menüs, Schiffe und Werbetafeln in HD."
    },
    {
      "id": "mgs2-hd-ui",
      "title": "Metal Gear Solid 2 – HD-Oberfläche",
      "system": "ps2",
      "emulator": "pcsx2",
      "match": [
        "metalgearsolid2substance"
      ],
      "ids": {
        "USA": "SLUS-20554"
      },
      "author": "NathanHigley",
      "page": "https://github.com/NathanHigley/MGS2-HD-UI",
      "download": "https://github.com/NathanHigley/MGS2-HD-UI/archive/refs/heads/main.zip",
      "target": "{id}/replacements",
      "note": "Menüs, Codec, Radar und Anzeigen aus der HD Collection. Für die US-Fassung (SLUS-20554)."
    },
    {
      "id": "gta-sa-hd",
      "title": "GTA San Andreas HD",
      "system": "ps2",
      "emulator": "pcsx2",
      "match": [
        "grandtheftautosanandreas",
        "gtasanandreas"
      ],
      "ids": {
        "USA": "SLUS-20946"
      },
      "author": "nunyaofc",
      "page": "https://gbatemp.net/threads/slus-20946-gta-sa-hd-texture-pack.680000/",
      "download": "https://www.mediafire.com/file/fuxwb25ybvgvcbk/replacements.7z/file",
      "sizeMB": 513,
      "contentFolder": "replacements",
      "target": "{id}/replacements",
      "note": "Über 6000 Texturen hochskaliert: Landschaft, Figuren, CJ. Für die US-Fassung (SLUS-20946)."
    },
    {
      "id": "sms-uhd",
      "title": "Super Mario Sunshine UHD (1080p)",
      "system": "gc",
      "emulator": "dolphin",
      "match": [
        "supermariosunshine"
      ],
      "ids": {
        "*": "GMS"
      },
      "author": "qashto & razius",
      "page": "https://github.com/qashto/Super_Mario_Sunshine_UHD_Texture_Pack",
      "download": "https://github.com/qashto/Super_Mario_Sunshine_UHD_Texture_Pack/releases/download/2.1.1/GMS_1080.zip",
      "sizeMB": 149,
      "target": "{id}",
      "note": "Komplettes Spiel neu texturiert, 1080p-Fassung."
    },
    {
      "id": "kirby-air-ride",
      "title": "Kirby Air Ride UHD (City Trial)",
      "system": "gc",
      "emulator": "dolphin",
      "match": [
        "kirbyairride"
      ],
      "ids": {
        "*": "GKY"
      },
      "author": "qashto",
      "page": "https://github.com/qashto/Kirby_Air_Ride_UHD_Texture_Pack",
      "download": "https://github.com/qashto/Kirby_Air_Ride_UHD_Texture_Pack/archive/refs/heads/main.zip",
      "contentFolder": "GKY",
      "target": "{id}",
      "note": "Stadt, HUD und Menüs des City-Trial-Modus."
    },
    {
      "id": "mkwii-reloaded",
      "title": "Mario Kart Wii Reloaded",
      "system": "wii",
      "emulator": "dolphin",
      "match": [
        "mariokartwii"
      ],
      "ids": {
        "*": "RMC"
      },
      "author": "GhostlyDark",
      "page": "https://github.com/GhostlyDark/MKWii-Reloaded",
      "download": "https://github.com/GhostlyDark/MKWii-Reloaded/archive/refs/heads/master.zip",
      "contentFolder": "MKWii Reloaded (PNG)",
      "target": "{id}",
      "note": "Figuren, Strecken und Menüs in HD."
    },
    {
      "id": "sm64-reloaded",
      "title": "Super Mario 64 Reloaded",
      "system": "n64",
      "emulator": "mupen64plus",
      "match": [
        "supermario64"
      ],
      "ids": {
        "*": "SUPER MARIO 64"
      },
      "author": "GhostlyDark",
      "page": "https://github.com/GhostlyDark/SM64-Reloaded",
      "download": "https://github.com/GhostlyDark/SM64-Reloaded/archive/refs/heads/master.zip",
      "contentFolder": "SUPER MARIO 64",
      "target": "{id}",
      "note": "Das ganze Spiel in HD (GLideN64). Großer Download."
    },
    {
      "id": "tekken6-hd",
      "title": "Tekken 6 HD",
      "system": "psp",
      "emulator": "ppsspp",
      "match": [
        "tekken6"
      ],
      "ids": {
        "USA": "ULUS10466"
      },
      "author": "Kharij",
      "page": "https://github.com/kharij/Tekken-6-HD-Texture-Pack",
      "download": "https://github.com/kharij/Tekken-6-HD-Texture-Pack/archive/refs/heads/master.zip",
      "contentMarker": "textures.ini",
      "target": "{id}",
      "note": "Alle Stages in HD. Für die US-Fassung."
    },
    {
      "id": "patapon3-hd",
      "title": "Patapon 3 HD",
      "system": "psp",
      "emulator": "ppsspp",
      "match": [
        "patapon3"
      ],
      "ids": {
        "Europe": "UCES01421",
        "USA": "UCUS98751",
        "Japan": "NPJG00122",
        "Asia": "UCAS40318"
      },
      "author": "Lin-zl522",
      "page": "https://github.com/Lin-zl522/Patapon-3-HD-Texture-Pack",
      "download": "https://github.com/Lin-zl522/Patapon-3-HD-Texture-Pack/archive/refs/heads/main.zip",
      "contentMarker": "textures.ini",
      "target": "{id}",
      "note": "Fast alle Texturen des Spiels, viele von Hand überarbeitet."
    },
    {
      "id": "fft-wotl",
      "title": "Final Fantasy Tactics: The War of the Lions",
      "system": "psp",
      "emulator": "ppsspp",
      "match": [
        "finalfantasytacticsthewarofthelions",
        "finalfantasytacticswaroflions"
      ],
      "ids": {
        "USA": "ULUS10297",
        "Europe": "ULES00850"
      },
      "author": "Zodi-ark",
      "page": "https://github.com/Zodi-ark/Final-Fantasy-Tactics-The-War-of-the-Lions-Texture-Pack",
      "download": "https://github.com/Zodi-ark/Final-Fantasy-Tactics-The-War-of-the-Lions-Texture-Pack/archive/refs/heads/main.zip",
      "contentMarker": "textures.ini",
      "target": "{id}",
      "note": "Menüs, Symbole, Weltkarte und Kampf-Oberfläche neu gezeichnet. Großer Download."
    },
    {
      "id": "mgs-peacewalker",
      "title": "Metal Gear Solid: Peace Walker – Titel & Menüs",
      "system": "psp",
      "emulator": "ppsspp",
      "match": [
        "metalgearsolidpeacewalker"
      ],
      "ids": {
        "USA": "ULUS10509",
        "Europe": "ULES01372"
      },
      "author": "AkiraJkr",
      "page": "https://github.com/AkiraJkr/Metal-Gear-Solid-Peace-Walker-HD-Textures",
      "download": "https://github.com/AkiraJkr/Metal-Gear-Solid-Peace-Walker-HD-Textures/archive/refs/heads/master.zip",
      "contentMarker": "textures.ini",
      "target": "{id}",
      "note": "Kleines Paket: Titelbild und einige Menüs."
    },
    {
      "id": "wipeout-pure",
      "title": "WipEout Pure HD",
      "system": "psp",
      "emulator": "ppsspp",
      "match": [
        "wipeoutpure"
      ],
      "ids": {
        "Europe": "UCES00001",
        "USA": "UCUS98612",
        "Japan": "UCJS10007"
      },
      "author": "reTokyo",
      "page": "https://github.com/reTokyo/WipEout-Pure-HD-Texture-Pack",
      "download": "https://github.com/reTokyo/WipEout-Pure-HD-Texture-Pack/archive/refs/heads/master.zip",
      "contentMarker": "textures.ini",
      "target": "{id}",
      "note": "Schriften, Menüs, Werbetafeln und Strecken."
    }
  ]
}
"""###
}

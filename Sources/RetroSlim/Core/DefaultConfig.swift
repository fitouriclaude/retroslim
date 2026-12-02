// Automatisch erzeugt aus Support/default-config.json – nicht von Hand bearbeiten.
import Foundation

enum DefaultConfig {
    static let json = ###"""
{
    "version": 14,
    "hinweise": [
        "RetroSlim-Konfiguration. Liegt unter ~/Library/Application Support/RetroSlim/config.json.",
        "Neue Systeme: Eintrag in 'systems' ergänzen und auf einen Emulator aus 'emulators' verweisen. Kein Code nötig.",
        "Systemerkennung: Ordnername passt zu 'aliases' ODER die Dateiendung gehört eindeutig zu einem System.",
        "Platzhalter: {rom} {romDir} {romName} {core} {coresDir} {bios} {factor} {shader} {w4x3} {h4x3} {appendconfig} {fullscreen} {Fullscreen} {winX} {winY} {winW} {winH} {port} {fps} {resume}; ganze Elemente {upscale}, {shaderArgs}, {fullscreenArgs} und {extra}.",
        "Shader pro System: 'shader' mit einer ID (z. B. crt-guest, crt-royale, crt-geom, lcd-grid, scalefx, none).",
        "Änderungen werden übernommen, sobald die App wieder im Vordergrund ist."
    ],
    "libraryFolders": [],
    "ignoreFolders": [
        "bios",
        "textures",
        "dats",
        "dat",
        "saves",
        "savestates",
        "states",
        "screenshots",
        "cheats",
        "shaders",
        "patches",
        "updates",
        "dlc",
        "____padding_file",
        "sdcard",
        "media",
        "downloaded_media",
        "manuals"
    ],
    "biosDir": "~/Library/Application Support/RetroSlim/BIOS",
    "appearance": "light",
    "resume": true,
    "upscaling": {
        "enabled": true,
        "factor": 3,
        "retroarchShader": "~/Library/Application Support/RetroArch/shaders/shaders_slang/edge-smoothing/scalefx/scalefx.slangp"
    },
    "game": {
        "mode": "window",
        "showGameBar": true,
        "defaultShader": "crt-guest",
        "showFPS": false,
        "retroarchPort": 55355
    },
    "controller": {
        "profile": "ps4",
        "quitWithHomeButton": false,
        "quitWithShareOptions": true
    },
    "covers": {
        "sources": [
            "local",
            "libretro",
            "steamgriddb",
            "screenscraper"
        ],
        "steamGridDBKey": "",
        "screenScraper": {
            "devId": "",
            "devPassword": "",
            "user": "",
            "password": ""
        }
    },
    "metadata": {
        "enabled": true,
        "language": "de"
    },
    "textures": {
        "enabled": true,
        "packs": []
    },
    "news": {
        "enabled": true,
        "refreshHours": 6,
        "feeds": [
            {
                "id": "cb-retrogaming",
                "name": "ComputerBase Retro-Gaming",
                "url": "https://www.computerbase.de/news/retro-gaming/index.atom",
                "category": "retro"
            },
            {
                "id": "commodore-info-de",
                "name": "Commodore Info Page",
                "url": "https://commodore-news.com/rss/rss-de.xml",
                "category": "mods"
            },
            {
                "id": "cb-commodore",
                "name": "ComputerBase Commodore",
                "url": "https://www.computerbase.de/news/commodore/index.atom",
                "category": "mods"
            },
            {
                "id": "wiidatabase",
                "name": "WiiDatabase",
                "url": "https://wiidatabase.de/feed/",
                "category": "homebrew"
            },
            {
                "id": "cb-retrogames",
                "name": "ComputerBase Retro Games",
                "url": "https://www.computerbase.de/news/retro-games/index.atom",
                "category": "emulation"
            }
        ]
    },
    "homebrew": {
        "enabled": true,
        "api": "https://hh3.gbdev.io/api/search",
        "pageSize": 10,
        "platforms": {
            "GB": "gb",
            "GBC": "gbc",
            "GBA": "gba",
            "NES": "nes"
        },
        "highlights": [
            "tobutobugirldeluxe",
            "deadeus",
            "dangan",
            "geometrix",
            "shock-lobster",
            "ucity",
            "sir-diesalot",
            "novascape",
            "back-to-space",
            "atop-the-witchs-tower-gb",
            "libbet",
            "annalog",
            "novathesquirrel",
            "thwaite",
            "tactus",
            "2048gb"
        ]
    },
    "emulators": {
        "retroarch": {
            "name": "RetroArch",
            "path": "/Applications/RetroArch.app",
            "appNames": [
                "RetroArch.app",
                "RetroArch_Metal.app"
            ],
            "bundleIds": [
                "com.libretro.dist.RetroArch",
                "com.libretro.RetroArch"
            ],
            "coresDir": "~/Library/Application Support/RetroArch/cores",
            "coreUrlTemplate": "https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/{core}_libretro.dylib.zip",
            "args": [
                "--appendconfig",
                "{appendconfig}",
                "-L",
                "{core}",
                "{shaderArgs}",
                "{extra}",
                "{rom}"
            ],
            "appendConfig": {
                "video_fullscreen": "{fullscreen}",
                "video_windowed_fullscreen": "false",
                "video_window_show_decorations": "true",
                "video_window_save_positions": "true",
                "video_windowed_position_x": "{winX}",
                "video_windowed_position_y": "{winY}",
                "video_windowed_position_width": "{winW}",
                "video_windowed_position_height": "{winH}",
                "video_window_custom_size_enable": "true",
                "video_window_width": "{winW}",
                "video_window_height": "{winH}",
                "ui_menubar_enable": "false",
                "pause_nonactive": "false",
                "config_save_on_exit": "false",
                "quit_press_twice": "false",
                "network_cmd_enable": "true",
                "network_cmd_port": "{port}",
                "fps_show": "{fps}",
                "input_autodetect_enable": "true",
                "input_menu_toggle_gamepad_combo": "2",
                "system_directory": "{bios}",
                "libretro_directory": "{coresDir}",
                "joypad_autoconfig_dir": "~/Library/Application Support/RetroArch/autoconfig",
                "video_shader_dir": "~/Library/Application Support/RetroArch/shaders",
                "savestate_auto_save": "{resume}",
                "savestate_auto_load": "{resume}",
                "savestate_thumbnail_enable": "true",
                "notification_show_remap_load": "false",
                "notification_show_config_override_load": "false",
                "notification_show_autoconfig": "false"
            },
            "assets": [
                {
                    "name": "Controller-Profile",
                    "url": "https://buildbot.libretro.com/assets/frontend/autoconfig.zip",
                    "targetDir": "~/Library/Application Support/RetroArch/autoconfig"
                },
                {
                    "name": "Shader",
                    "url": "https://buildbot.libretro.com/assets/frontend/shaders_slang.zip",
                    "targetDir": "~/Library/Application Support/RetroArch/shaders/shaders_slang"
                }
            ],
            "install": {
                "type": "versioned",
                "versionsUrl": "https://buildbot.libretro.com/stable/",
                "versionPattern": "stable/(\\d+\\.\\d+\\.\\d+)/",
                "urlTemplate": "https://buildbot.libretro.com/stable/{version}/apple/osx/universal/RetroArch_Metal.dmg",
                "fallbackUrl": "https://buildbot.libretro.com/nightly/apple/osx/universal/RetroArch_Metal.dmg"
            },
            "shaderArgs": [
                "--set-shader",
                "{shader}"
            ],
            "control": "retroarch"
        },
        "pcsx2": {
            "name": "PCSX2",
            "path": "/Applications/PCSX2.app",
            "appNames": [
                "PCSX2.app",
                "PCSX2*.app"
            ],
            "bundleIds": [
                "net.pcsx2.pcsx2"
            ],
            "args": [
                "-batch",
                "-nogui",
                "{fullscreenArgs}",
                "{extra}",
                "--",
                "{rom}"
            ],
            "iniPatches": [
                {
                    "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                    "section": "EmuCore/GS",
                    "key": "upscale_multiplier",
                    "value": "{factor}",
                    "create": true
                }
            ],
            "basePatches": [
                {
                    "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                    "section": "UI",
                    "key": "SetupWizardIncomplete",
                    "value": "false",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                    "section": "UI",
                    "key": "ConfirmShutdown",
                    "value": "false",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                    "section": "Folders",
                    "key": "Bios",
                    "value": "{bios}",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                    "section": "EmuCore",
                    "key": "SaveStateOnShutdown",
                    "value": "{resume}",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                    "section": "UI",
                    "key": "DisplayWindowGeometry",
                    "value": "{qtGeometry}",
                    "create": true
                }
            ],
            "controllerPatches": {
                "ps4": [
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "InputSources",
                        "key": "SDL",
                        "value": "true",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "InputSources",
                        "key": "SDLControllerEnhancedMode",
                        "value": "true",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Type",
                        "value": "DualShock2",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Up",
                        "value": "SDL-0/DPadUp",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Right",
                        "value": "SDL-0/DPadRight",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Down",
                        "value": "SDL-0/DPadDown",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Left",
                        "value": "SDL-0/DPadLeft",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Triangle",
                        "value": "SDL-0/FaceNorth",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Circle",
                        "value": "SDL-0/FaceEast",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Cross",
                        "value": "SDL-0/FaceSouth",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Square",
                        "value": "SDL-0/FaceWest",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Select",
                        "value": "SDL-0/Back",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "Start",
                        "value": "SDL-0/Start",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "L1",
                        "value": "SDL-0/LeftShoulder",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "R1",
                        "value": "SDL-0/RightShoulder",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "L2",
                        "value": "SDL-0/+LeftTrigger",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "R2",
                        "value": "SDL-0/+RightTrigger",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "L3",
                        "value": "SDL-0/LeftStick",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "R3",
                        "value": "SDL-0/RightStick",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "LUp",
                        "value": "SDL-0/-LeftY",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "LRight",
                        "value": "SDL-0/+LeftX",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "LDown",
                        "value": "SDL-0/+LeftY",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "LLeft",
                        "value": "SDL-0/-LeftX",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "RUp",
                        "value": "SDL-0/-RightY",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "RRight",
                        "value": "SDL-0/+RightX",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "RDown",
                        "value": "SDL-0/+RightY",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "RLeft",
                        "value": "SDL-0/-RightX",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "LargeMotor",
                        "value": "SDL-0/LargeMotor",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/PCSX2/inis/PCSX2.ini",
                        "section": "Pad1",
                        "key": "SmallMotor",
                        "value": "SDL-0/SmallMotor",
                        "create": true
                    }
                ]
            },
            "install": {
                "type": "github",
                "repo": "PCSX2/pcsx2",
                "assetPattern": "macos.*\\.tar\\.xz$"
            },
            "fullscreenArgs": [
                "-fullscreen"
            ]
        },
        "dolphin": {
            "name": "Dolphin",
            "path": "/Applications/Dolphin.app",
            "appNames": [
                "Dolphin.app"
            ],
            "bundleIds": [
                "org.dolphin-emu.dolphin"
            ],
            "args": [
                "-b",
                "-C",
                "Dolphin.Display.Fullscreen={Fullscreen}",
                "-C",
                "Dolphin.Interface.ConfirmStop=False",
                "{upscale}",
                "{extra}",
                "-e",
                "{rom}"
            ],
            "upscaleArgs": [
                "-C",
                "GFX.Settings.InternalResolution={factor}"
            ],
            "controllerPatches": {
                "ps4": [
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Device",
                        "value": "SDL/0/PS4 Controller",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Buttons/A",
                        "value": "`Button S`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Buttons/B",
                        "value": "`Button W`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Buttons/X",
                        "value": "`Button E`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Buttons/Y",
                        "value": "`Button N`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Buttons/Z",
                        "value": "`Shoulder R`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Buttons/Start",
                        "value": "Start",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Main Stick/Up",
                        "value": "`Left Y-`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Main Stick/Down",
                        "value": "`Left Y+`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Main Stick/Left",
                        "value": "`Left X-`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Main Stick/Right",
                        "value": "`Left X+`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "C-Stick/Up",
                        "value": "`Right Y-`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "C-Stick/Down",
                        "value": "`Right Y+`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "C-Stick/Left",
                        "value": "`Right X-`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "C-Stick/Right",
                        "value": "`Right X+`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Triggers/L",
                        "value": "`Trigger L`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Triggers/R",
                        "value": "`Trigger R`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Triggers/L-Analog",
                        "value": "`Trigger L`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "Triggers/R-Analog",
                        "value": "`Trigger R`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "D-Pad/Up",
                        "value": "`Pad N`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "D-Pad/Down",
                        "value": "`Pad S`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "D-Pad/Left",
                        "value": "`Pad W`",
                        "create": true
                    },
                    {
                        "file": "~/Library/Application Support/Dolphin/Config/GCPadNew.ini",
                        "section": "GCPad1",
                        "key": "D-Pad/Right",
                        "value": "`Pad E`",
                        "create": true
                    }
                ]
            },
            "install": {
                "type": "page",
                "url": "https://dolphin-emu.org/download/",
                "linkPattern": "https://dl\\.dolphin-emu\\.org/releases/[^\"'<> ]+-universal\\.dmg"
            },
            "basePatches": [
                {
                    "file": "~/Library/Application Support/Dolphin/Config/Dolphin.ini",
                    "section": "Display",
                    "key": "RenderWindowXPos",
                    "value": "{winX}",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/Dolphin/Config/Dolphin.ini",
                    "section": "Display",
                    "key": "RenderWindowYPos",
                    "value": "{winY}",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/Dolphin/Config/Dolphin.ini",
                    "section": "Display",
                    "key": "RenderWindowWidth",
                    "value": "{winW}",
                    "create": true
                },
                {
                    "file": "~/Library/Application Support/Dolphin/Config/Dolphin.ini",
                    "section": "Display",
                    "key": "RenderWindowHeight",
                    "value": "{winH}",
                    "create": true
                }
            ]
        },
        "ppsspp": {
            "name": "PPSSPP",
            "path": "/Applications/PPSSPPSDL.app",
            "appNames": [
                "PPSSPPSDL.app",
                "PPSSPP.app"
            ],
            "bundleIds": [
                "org.ppsspp.ppsspp"
            ],
            "args": [
                "{fullscreenArgs}",
                "{extra}",
                "{rom}"
            ],
            "iniPatches": [
                {
                    "file": "~/.config/ppsspp/PSP/SYSTEM/ppsspp.ini",
                    "section": "Graphics",
                    "key": "InternalResolution",
                    "value": "{factor}"
                }
            ],
            "install": {
                "type": "page",
                "url": "https://www.ppsspp.org/download/",
                "linkPattern": "/files/[0-9_]+/PPSSPP_macOS\\.dmg"
            },
            "fullscreenArgs": [
                "--fullscreen"
            ],
            "basePatches": [
                {
                    "file": "~/.config/ppsspp/PSP/SYSTEM/ppsspp.ini",
                    "section": "Graphics",
                    "key": "WindowX",
                    "value": "{winX}",
                    "create": true
                },
                {
                    "file": "~/.config/ppsspp/PSP/SYSTEM/ppsspp.ini",
                    "section": "Graphics",
                    "key": "WindowY",
                    "value": "{winY}",
                    "create": true
                },
                {
                    "file": "~/.config/ppsspp/PSP/SYSTEM/ppsspp.ini",
                    "section": "Graphics",
                    "key": "WindowWidth",
                    "value": "{winW}",
                    "create": true
                },
                {
                    "file": "~/.config/ppsspp/PSP/SYSTEM/ppsspp.ini",
                    "section": "Graphics",
                    "key": "WindowHeight",
                    "value": "{winH}",
                    "create": true
                }
            ]
        },
        "melonds": {
            "name": "melonDS",
            "path": "/Applications/melonDS.app",
            "appNames": [
                "melonDS.app"
            ],
            "bundleIds": [
                "net.kuribo64.melonDS"
            ],
            "args": [
                "{fullscreenArgs}",
                "{extra}",
                "{rom}"
            ],
            "install": {
                "type": "github",
                "repo": "melonDS-emu/melonDS",
                "assetPattern": "mac.*\\.(zip|dmg)$"
            },
            "fullscreenArgs": [
                "-f"
            ]
        },
        "mgba": {
            "name": "mGBA",
            "path": "/Applications/mGBA.app",
            "appNames": [
                "mGBA.app"
            ],
            "bundleIds": [
                "com.endrift.mgba"
            ],
            "args": [
                "{fullscreenArgs}",
                "{extra}",
                "{rom}"
            ],
            "install": {
                "type": "github",
                "repo": "mgba-emu/mgba",
                "assetPattern": "macos.*\\.dmg$"
            },
            "fullscreenArgs": [
                "-f"
            ]
        },
        "rpcs3": {
            "name": "RPCS3",
            "path": "/Applications/RPCS3.app",
            "appNames": [
                "RPCS3.app",
                "rpcs3.app"
            ],
            "bundleIds": [
                "net.rpcs3.rpcs3"
            ],
            "args": [
                "--no-gui",
                "{extra}",
                "{rom}"
            ],
            "experimental": true,
            "warning": "PS3-Emulation auf Apple Silicon ist nur eingeschränkt nutzbar. Viele Spiele laufen langsam oder gar nicht. Die PS3-Firmware wird in RPCS3 selbst installiert.",
            "install": {
                "type": "github",
                "repo": "RPCS3/rpcs3-binaries-mac-arm64",
                "assetPattern": "\\.(7z|dmg|zip)$"
            }
        },
        "azahar": {
            "name": "Azahar",
            "path": "/Applications/Azahar.app",
            "appNames": [
                "Azahar.app"
            ],
            "bundleIds": [
                "org.azahar-emu.azahar"
            ],
            "args": [
                "{extra}",
                "{rom}"
            ],
            "install": {
                "type": "github",
                "repo": "azahar-emu/azahar",
                "assetPattern": "macos.*\\.(zip|dmg)$"
            }
        },
        "xemu": {
            "name": "xemu",
            "path": "/Applications/xemu.app",
            "appNames": [
                "xemu.app"
            ],
            "bundleIds": [],
            "args": [
                "-full-screen",
                "{extra}",
                "-dvd_path",
                "{rom}"
            ],
            "experimental": true,
            "warning": "xemu benötigt eigene BIOS- und Festplatten-Dateien, die in xemu selbst eingerichtet werden.",
            "install": {
                "type": "github",
                "repo": "xemu-project/xemu",
                "assetPattern": "macos.*\\.zip$"
            }
        },
        "cemu": {
            "name": "Cemu",
            "path": "/Applications/Cemu.app",
            "appNames": [
                "Cemu.app"
            ],
            "bundleIds": [
                "info.cemu.Cemu"
            ],
            "args": [
                "-f",
                "{extra}",
                "-g",
                "{rom}"
            ],
            "experimental": true,
            "warning": "Cemu für macOS ist experimentell und läuft über Rosetta.",
            "install": {
                "type": "github",
                "repo": "cemu-project/Cemu",
                "assetPattern": "macos.*\\.dmg$"
            }
        }
    },
    "systems": [
        {
            "id": "nes",
            "name": "NES",
            "symbol": "gamecontroller",
            "accent": "#C8102E",
            "short": "NES",
            "folder": "nes",
            "aliases": [
                "nes",
                "famicom",
                "fc",
                "nintendo entertainment system",
                "family computer"
            ],
            "extensions": [
                "nes",
                "fds",
                "unf",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "mesen",
            "options": [
                {
                    "label": "RetroArch · Mesen",
                    "emulator": "retroarch",
                    "core": "mesen"
                },
                {
                    "label": "RetroArch · Nestopia",
                    "emulator": "retroarch",
                    "core": "nestopia"
                }
            ],
            "libretroName": "Nintendo - Nintendo Entertainment System",
            "screenScraperId": 3,
            "wikiTitle": "Nintendo_Entertainment_System",
            "wikidataPlatform": "Q172742",
            "enabled": true
        },
        {
            "id": "snes",
            "name": "Super Nintendo",
            "symbol": "gamecontroller",
            "accent": "#5C4B9B",
            "short": "SNES",
            "folder": "snes",
            "aliases": [
                "snes",
                "sfc",
                "super nintendo",
                "super famicom",
                "super nintendo entertainment system"
            ],
            "extensions": [
                "sfc",
                "smc",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "snes9x",
            "libretroName": "Nintendo - Super Nintendo Entertainment System",
            "screenScraperId": 4,
            "wikiTitle": "Super_Nintendo_Entertainment_System",
            "wikidataPlatform": "Q183259",
            "enabled": true
        },
        {
            "id": "n64",
            "name": "Nintendo 64",
            "symbol": "gamecontroller.fill",
            "accent": "#1E9E4A",
            "short": "N64",
            "folder": "n64",
            "aliases": [
                "n64",
                "nintendo 64",
                "nintendo64"
            ],
            "extensions": [
                "n64",
                "z64",
                "v64",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "mupen64plus_next",
            "libretroName": "Nintendo - Nintendo 64",
            "screenScraperId": 14,
            "wikiTitle": "Nintendo_64",
            "wikidataPlatform": "Q184839",
            "enabled": true,
            "iniPatches": [
                {
                    "file": "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next/Mupen64Plus-Next.opt",
                    "section": "",
                    "key": "mupen64plus-43screensize",
                    "value": "\"{w4x3}x{h4x3}\"",
                    "create": true
                }
            ],
            "basePatches": [
                {
                    "file": "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next/Mupen64Plus-Next.cfg",
                    "section": "",
                    "key": "video_driver",
                    "value": "",
                    "create": true,
                    "remove": true
                },
                {
                    "file": "~/Library/Application Support/RetroArch/config/Mupen64Plus-Next/Mupen64Plus-Next.opt",
                    "section": "",
                    "key": "mupen64plus-rdp-plugin",
                    "value": "\"parallel\"",
                    "create": true
                }
            ]
        },
        {
            "id": "gb",
            "name": "Game Boy",
            "symbol": "rectangle.portrait",
            "accent": "#8B9A2B",
            "short": "GB",
            "folder": "gb",
            "aliases": [
                "gb",
                "game boy",
                "gameboy"
            ],
            "extensions": [
                "gb",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "gambatte",
            "libretroName": "Nintendo - Game Boy",
            "screenScraperId": 9,
            "wikiTitle": "Game_Boy",
            "wikidataPlatform": "Q186437",
            "enabled": true
        },
        {
            "id": "gbc",
            "name": "Game Boy Color",
            "symbol": "rectangle.portrait.fill",
            "accent": "#7B3FA0",
            "short": "GBC",
            "folder": "gbc",
            "aliases": [
                "gbc",
                "game boy color",
                "gameboy color"
            ],
            "extensions": [
                "gbc",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "gambatte",
            "libretroName": "Nintendo - Game Boy Color",
            "screenScraperId": 10,
            "wikiTitle": "Game_Boy_Color",
            "wikidataPlatform": "Q203992",
            "enabled": true
        },
        {
            "id": "gba",
            "name": "Game Boy Advance",
            "symbol": "rectangle.fill",
            "accent": "#4B3FA0",
            "short": "GBA",
            "folder": "gba",
            "aliases": [
                "gba",
                "game boy advance",
                "gameboy advance"
            ],
            "extensions": [
                "gba",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "mgba",
            "options": [
                {
                    "label": "RetroArch · mGBA (Controller vorkonfiguriert)",
                    "emulator": "retroarch",
                    "core": "mgba"
                },
                {
                    "label": "mGBA (eigenständig)",
                    "emulator": "mgba"
                }
            ],
            "libretroName": "Nintendo - Game Boy Advance",
            "screenScraperId": 12,
            "wikiTitle": "Game_Boy_Advance",
            "wikidataPlatform": "Q188642",
            "enabled": true
        },
        {
            "id": "nds",
            "name": "Nintendo DS",
            "symbol": "rectangle.split.1x2",
            "accent": "#5A6470",
            "short": "DS",
            "folder": "nds",
            "aliases": [
                "nds",
                "ds",
                "nintendo ds"
            ],
            "extensions": [
                "nds",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "melonds",
            "options": [
                {
                    "label": "RetroArch · melonDS (Controller vorkonfiguriert)",
                    "emulator": "retroarch",
                    "core": "melonds"
                },
                {
                    "label": "RetroArch · DeSmuME",
                    "emulator": "retroarch",
                    "core": "desmume"
                },
                {
                    "label": "melonDS (eigenständig)",
                    "emulator": "melonds"
                }
            ],
            "libretroName": "Nintendo - Nintendo DS",
            "screenScraperId": 15,
            "wikiTitle": "Nintendo_DS",
            "wikidataPlatform": "Q170323",
            "enabled": false
        },
        {
            "id": "megadrive",
            "name": "Mega Drive",
            "symbol": "gamecontroller",
            "accent": "#1F1F1F",
            "short": "MD",
            "folder": "megadrive",
            "aliases": [
                "megadrive",
                "mega drive",
                "genesis",
                "md"
            ],
            "extensions": [
                "md",
                "gen",
                "smd",
                "bin",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "genesis_plus_gx",
            "libretroName": "Sega - Mega Drive - Genesis",
            "screenScraperId": 1,
            "wikiTitle": "Sega_Genesis",
            "wikidataPlatform": "Q10676",
            "enabled": true
        },
        {
            "id": "mastersystem",
            "name": "Master System",
            "symbol": "gamecontroller",
            "accent": "#D22630",
            "short": "SMS",
            "folder": "mastersystem",
            "aliases": [
                "mastersystem",
                "master system",
                "sms",
                "mark iii"
            ],
            "extensions": [
                "sms",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "genesis_plus_gx",
            "libretroName": "Sega - Master System - Mark III",
            "screenScraperId": 2,
            "wikiTitle": "Master_System",
            "wikidataPlatform": "Q209868",
            "enabled": true
        },
        {
            "id": "gamegear",
            "name": "Game Gear",
            "symbol": "rectangle.fill",
            "accent": "#2B2B2B",
            "short": "GG",
            "folder": "gamegear",
            "aliases": [
                "gamegear",
                "game gear",
                "gg"
            ],
            "extensions": [
                "gg",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "genesis_plus_gx",
            "libretroName": "Sega - Game Gear",
            "screenScraperId": 21,
            "wikiTitle": "Game_Gear",
            "wikidataPlatform": "Q751719",
            "enabled": true
        },
        {
            "id": "sega32x",
            "name": "Sega 32X",
            "symbol": "gamecontroller",
            "accent": "#B8002E",
            "short": "32X",
            "folder": "sega32x",
            "aliases": [
                "32x",
                "sega 32x",
                "sega32x"
            ],
            "extensions": [
                "32x",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "picodrive",
            "libretroName": "Sega - 32X",
            "screenScraperId": 19,
            "wikiTitle": "32X",
            "wikidataPlatform": "Q1063978",
            "logoScale": 0.78,
            "enabled": true
        },
        {
            "id": "saturn",
            "name": "Sega Saturn",
            "symbol": "opticaldisc",
            "accent": "#2E3A8C",
            "short": "SAT",
            "folder": "saturn",
            "aliases": [
                "saturn",
                "sega saturn"
            ],
            "extensions": [
                "cue",
                "chd",
                "m3u",
                "ccd"
            ],
            "emulator": "retroarch",
            "core": "mednafen_saturn",
            "options": [
                {
                    "label": "RetroArch · Beetle Saturn",
                    "emulator": "retroarch",
                    "core": "mednafen_saturn"
                },
                {
                    "label": "RetroArch · YabaSanshiro",
                    "emulator": "retroarch",
                    "core": "yabasanshiro"
                }
            ],
            "bios": [
                "{bios}/sega_101.bin|{bios}/mpr-17933.bin"
            ],
            "libretroName": "Sega - Saturn",
            "screenScraperId": 22,
            "wikiTitle": "Sega_Saturn",
            "wikidataPlatform": "Q200912",
            "enabled": true
        },
        {
            "id": "dreamcast",
            "name": "Dreamcast",
            "symbol": "opticaldisc",
            "accent": "#F26B1D",
            "short": "DC",
            "folder": "dreamcast",
            "aliases": [
                "dreamcast",
                "dc",
                "sega dreamcast"
            ],
            "extensions": [
                "gdi",
                "cdi",
                "chd",
                "m3u"
            ],
            "emulator": "retroarch",
            "core": "flycast",
            "libretroName": "Sega - Dreamcast",
            "screenScraperId": 23,
            "wikiTitle": "Dreamcast",
            "wikidataPlatform": "Q184198",
            "enabled": true,
            "iniPatches": [
                {
                    "file": "~/Library/Application Support/RetroArch/config/Flycast/Flycast.opt",
                    "section": "",
                    "key": "reicast_internal_resolution",
                    "value": "\"{w4x3}x{h4x3}\""
                }
            ],
            "basePatches": [
                {
                    "file": "~/Library/Application Support/RetroArch/config/Flycast/Flycast.cfg",
                    "section": "",
                    "key": "video_driver",
                    "value": "",
                    "create": true,
                    "remove": true
                }
            ]
        },
        {
            "id": "psx",
            "name": "PlayStation",
            "symbol": "opticaldisc.fill",
            "accent": "#5A6E8C",
            "short": "PS1",
            "folder": "psx",
            "aliases": [
                "psx",
                "ps1",
                "playstation",
                "playstation 1",
                "sony playstation"
            ],
            "extensions": [
                "cue",
                "chd",
                "pbp",
                "m3u",
                "ccd"
            ],
            "emulator": "retroarch",
            "core": "swanstation",
            "options": [
                {
                    "label": "RetroArch · SwanStation",
                    "emulator": "retroarch",
                    "core": "swanstation"
                },
                {
                    "label": "RetroArch · Beetle PSX HW",
                    "emulator": "retroarch",
                    "core": "mednafen_psx_hw"
                },
                {
                    "label": "RetroArch · PCSX ReARMed",
                    "emulator": "retroarch",
                    "core": "pcsx_rearmed"
                }
            ],
            "bios": [
                "{bios}/scph5501.bin|{bios}/scph5500.bin|{bios}/scph5502.bin|{bios}/scph1001.bin|{bios}/scph7001.bin"
            ],
            "libretroName": "Sony - PlayStation",
            "screenScraperId": 57,
            "wikiTitle": "PlayStation_(console)",
            "wikidataPlatform": "Q10677",
            "logoFiles": [
                "PlayStation wordmark (1994-2009).svg",
                "PlayStation Wordmark.svg"
            ],
            "enabled": true,
            "iniPatches": [
                {
                    "file": "~/Library/Application Support/RetroArch/config/SwanStation/SwanStation.opt",
                    "section": "",
                    "key": "swanstation_GPU_ResolutionScale",
                    "value": "\"{factor}\""
                }
            ]
        },
        {
            "id": "ps2",
            "name": "PlayStation 2",
            "symbol": "opticaldisc.fill",
            "accent": "#003791",
            "short": "PS2",
            "folder": "ps2",
            "aliases": [
                "ps2",
                "playstation 2",
                "playstation2",
                "sony playstation 2"
            ],
            "extensions": [
                "iso",
                "chd",
                "cso",
                "zso",
                "cue"
            ],
            "emulator": "pcsx2",
            "bios": [
                "{bios}/"
            ],
            "libretroName": "Sony - PlayStation 2",
            "screenScraperId": 58,
            "wikiTitle": "PlayStation_2",
            "wikidataPlatform": "Q10680",
            "enabled": true
        },
        {
            "id": "psp",
            "name": "PlayStation Portable",
            "symbol": "rectangle.fill",
            "accent": "#111111",
            "short": "PSP",
            "folder": "psp",
            "aliases": [
                "psp",
                "playstation portable"
            ],
            "extensions": [
                "iso",
                "cso",
                "pbp",
                "chd"
            ],
            "emulator": "ppsspp",
            "options": [
                {
                    "label": "PPSSPP (eigenständig)",
                    "emulator": "ppsspp"
                },
                {
                    "label": "RetroArch · PPSSPP",
                    "emulator": "retroarch",
                    "core": "ppsspp"
                }
            ],
            "libretroName": "Sony - PlayStation Portable",
            "screenScraperId": 61,
            "wikiTitle": "PlayStation_Portable",
            "wikidataPlatform": "Q170325",
            "enabled": true
        },
        {
            "id": "gc",
            "name": "GameCube",
            "symbol": "cube.fill",
            "accent": "#6A5ACD",
            "short": "GC",
            "folder": "gc",
            "aliases": [
                "gc",
                "gamecube",
                "ngc",
                "nintendo gamecube"
            ],
            "extensions": [
                "iso",
                "gcm",
                "rvz",
                "ciso",
                "gcz"
            ],
            "emulator": "dolphin",
            "libretroName": "Nintendo - GameCube",
            "screenScraperId": 13,
            "wikiTitle": "GameCube",
            "wikidataPlatform": "Q182172",
            "enabled": true
        },
        {
            "id": "wii",
            "name": "Wii",
            "symbol": "appletvremote.gen1",
            "accent": "#00A5E3",
            "short": "Wii",
            "folder": "wii",
            "aliases": [
                "wii",
                "nintendo wii"
            ],
            "extensions": [
                "iso",
                "wbfs",
                "rvz",
                "wia"
            ],
            "emulator": "dolphin",
            "libretroName": "Nintendo - Wii",
            "screenScraperId": 16,
            "wikiTitle": "Wii",
            "wikidataPlatform": "Q8079",
            "enabled": true
        },
        {
            "id": "pcengine",
            "name": "PC Engine",
            "symbol": "gamecontroller",
            "accent": "#E4572E",
            "short": "PCE",
            "folder": "pcengine",
            "aliases": [
                "pcengine",
                "pc engine",
                "turbografx",
                "turbografx 16",
                "tg16",
                "pce"
            ],
            "extensions": [
                "pce",
                "cue",
                "chd",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "mednafen_pce_fast",
            "libretroName": "NEC - PC Engine - TurboGrafx 16",
            "screenScraperId": 31,
            "wikiTitle": "TurboGrafx-16",
            "wikidataPlatform": "Q1057377",
            "enabled": true
        },
        {
            "id": "atari2600",
            "name": "Atari 2600",
            "symbol": "gamecontroller",
            "accent": "#8C5A2B",
            "short": "2600",
            "folder": "atari2600",
            "aliases": [
                "atari2600",
                "atari 2600",
                "2600",
                "vcs"
            ],
            "extensions": [
                "a26",
                "bin",
                "zip"
            ],
            "emulator": "retroarch",
            "core": "stella",
            "libretroName": "Atari - 2600",
            "screenScraperId": 26,
            "wikiTitle": "Atari_2600",
            "wikidataPlatform": "Q206261",
            "enabled": true
        },
        {
            "id": "arcade",
            "name": "Arcade",
            "symbol": "arcade.stick",
            "accent": "#E0218A",
            "short": "ARC",
            "folder": "arcade",
            "aliases": [
                "arcade",
                "fbneo",
                "fba",
                "mame"
            ],
            "extensions": [
                "zip",
                "7z"
            ],
            "emulator": "retroarch",
            "core": "fbneo",
            "libretroName": "FBNeo - Arcade Games",
            "screenScraperId": 75,
            "wikiTitle": "Arcade_video_game",
            "enabled": true
        },
        {
            "id": "ps3",
            "name": "PlayStation 3",
            "symbol": "opticaldisc.fill",
            "accent": "#222222",
            "short": "PS3",
            "folder": "ps3",
            "aliases": [
                "ps3",
                "playstation 3",
                "playstation3"
            ],
            "extensions": [
                "iso"
            ],
            "directoryMarker": "PS3_GAME/USRDIR/EBOOT.BIN",
            "emulator": "rpcs3",
            "libretroName": "Sony - PlayStation 3",
            "screenScraperId": 59,
            "wikiTitle": "PlayStation_3",
            "wikidataPlatform": "Q10683",
            "enabled": false
        },
        {
            "id": "n3ds",
            "name": "Nintendo 3DS",
            "symbol": "rectangle.split.1x2.fill",
            "accent": "#D12228",
            "short": "3DS",
            "folder": "n3ds",
            "aliases": [
                "3ds",
                "n3ds",
                "nintendo 3ds"
            ],
            "extensions": [
                "3ds",
                "cci",
                "cxi"
            ],
            "emulator": "azahar",
            "libretroName": "Nintendo - Nintendo 3DS",
            "screenScraperId": 17,
            "wikiTitle": "Nintendo_3DS",
            "wikidataPlatform": "Q203597",
            "enabled": false
        },
        {
            "id": "xbox",
            "name": "Xbox",
            "symbol": "opticaldisc",
            "accent": "#107C10",
            "short": "XB",
            "folder": "xbox",
            "aliases": [
                "xbox",
                "microsoft xbox"
            ],
            "extensions": [
                "iso",
                "xiso"
            ],
            "emulator": "xemu",
            "libretroName": "Microsoft - Xbox",
            "screenScraperId": 32,
            "wikiTitle": "Xbox_(console)",
            "wikidataPlatform": "Q132020",
            "enabled": false
        },
        {
            "id": "wiiu",
            "name": "Wii U",
            "symbol": "ipad.landscape",
            "accent": "#009AC7",
            "short": "Wii U",
            "folder": "wiiu",
            "aliases": [
                "wiiu",
                "wii u"
            ],
            "extensions": [
                "wua",
                "wud",
                "wux",
                "rpx"
            ],
            "emulator": "cemu",
            "libretroName": "Nintendo - Wii U",
            "screenScraperId": 18,
            "wikiTitle": "Wii_U",
            "wikidataPlatform": "Q56942",
            "enabled": false
        }
    ]
}
"""###

    static func make() -> AppConfig {
        // Wird vom Selbsttest geprüft; ein Fehler hier ist ein Fehler im JSON.
        try! JSONDecoder().decode(AppConfig.self, from: Data(json.utf8))
    }
}

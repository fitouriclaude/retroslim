#!/usr/bin/env python3
"""Bettet die JSON-Ressourcen in den Code ein (eine Quelle der Wahrheit):
   Support/default-config.json -> Core/DefaultConfig.swift
   Support/Skins/*.json        -> DesignSystem/BuiltInSkins.swift
   Support/textures.json       -> Core/TextureCatalogData.swift"""
import json, pathlib, sys

root = pathlib.Path(__file__).resolve().parent.parent
src = root / "Sources" / "RetroLauncher"

def raw(text: str) -> str:
    if '"###' in text or '\\###' in text:
        sys.exit('JSON darf die Zeichenfolgen "### bzw. \\### nicht enthalten')
    return '###"""\n' + text.rstrip() + '\n"""###'

config = (root / "Support" / "default-config.json").read_text(encoding="utf-8")
json.loads(config)
(src / "Core" / "DefaultConfig.swift").write_text(f'''// Automatisch erzeugt aus Support/default-config.json – nicht von Hand bearbeiten.
import Foundation

enum DefaultConfig {{
    static let json = {raw(config)}

    static func make() -> AppConfig {{
        // Wird vom Selbsttest geprüft; ein Fehler hier ist ein Fehler im JSON.
        try! JSONDecoder().decode(AppConfig.self, from: Data(json.utf8))
    }}
}}
''', encoding="utf-8")

skins = []
for path in sorted((root / "Support" / "Skins").glob("*.json")):
    text = path.read_text(encoding="utf-8")
    data = json.loads(text)
    for key in ("id", "name", "colors"):
        if key not in data:
            sys.exit(f"{path.name}: Feld '{key}' fehlt")
    skins.append((data.get("order", 99), text))
skins.sort(key=lambda s: s[0])
entries = ",\n        ".join(raw(t) for _, t in skins)
(src / "DesignSystem" / "BuiltInSkins.swift").write_text(f'''// Automatisch erzeugt aus Support/Skins/*.json – nicht von Hand bearbeiten.
import Foundation

enum BuiltInSkins {{
    static let json: [String] = [
        {entries}
    ]
}}
''', encoding="utf-8")
textures = (root / "Support" / "textures.json").read_text(encoding="utf-8")
catalog = json.loads(textures)
for pack in catalog["packs"]:
    for key in ("id", "title", "system", "emulator", "match", "ids", "download", "target"):
        if key not in pack:
            sys.exit(f"textures.json: Paket {pack.get('id', '?')}: Feld '{key}' fehlt")
    if pack["emulator"] not in catalog["emulators"]:
        sys.exit(f"textures.json: Paket {pack['id']}: unbekannter Emulator {pack['emulator']}")
(src / "Core" / "TextureCatalogData.swift").write_text(f'''// Automatisch erzeugt aus Support/textures.json – nicht von Hand bearbeiten.
enum TextureCatalogData {{
    static let json = {raw(textures)}
}}
''', encoding="utf-8")

# Lokale Schlüssel (nie im Repository): Support/local-secrets.json -> Core/LocalSecrets.swift
secrets_file = root / "Support" / "local-secrets.json"
secrets = json.loads(secrets_file.read_text(encoding="utf-8")) if secrets_file.exists() else {}
def swift_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'
(src / "Core" / "LocalSecrets.swift").write_text(f'''// Automatisch erzeugt aus Support/local-secrets.json – nicht im Repository.
enum LocalSecrets {{
    static let steamGridDBKey = {swift_string(secrets.get("steamGridDBKey", ""))}
}}
''', encoding="utf-8")

print(f"OK: DefaultConfig.swift, BuiltInSkins.swift ({len(skins)} Skins), TextureCatalogData.swift ({len(catalog['packs'])} Pakete), LocalSecrets.swift")

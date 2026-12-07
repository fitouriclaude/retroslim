#!/usr/bin/env python3
"""Embeds the JSON resources in the code (one source of truth):
   Support/default-config.json -> Core/DefaultConfig.swift
   Support/Skins/*.json        -> DesignSystem/BuiltInSkins.swift
   Support/textures.json       -> Core/TextureCatalogData.swift
   Support/Catalogs/*.json     -> Core/BuiltInCatalogs.swift (updatable catalogs, see CatalogStore)"""
import json, pathlib, sys

root = pathlib.Path(__file__).resolve().parent.parent
src = root / "Sources" / "RetroSlim"

def raw(text: str) -> str:
    if '"###' in text or '\\###' in text:
        sys.exit('JSON must not contain the strings "### or \\###')
    return '###"""\n' + text.rstrip() + '\n"""###'

config = (root / "Support" / "default-config.json").read_text(encoding="utf-8")
json.loads(config)
(src / "Core" / "DefaultConfig.swift").write_text(f'''// Generated from Support/default-config.json – do not edit by hand.
import Foundation

enum DefaultConfig {{
    static let json = {raw(config)}

    static func make() -> AppConfig {{
        // Checked by the self-test; an error here is an error in the JSON.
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
            sys.exit(f"{path.name}: field '{key}' missing")
    skins.append((data.get("order", 99), text))
skins.sort(key=lambda s: s[0])
entries = ",\n        ".join(raw(t) for _, t in skins)
(src / "DesignSystem" / "BuiltInSkins.swift").write_text(f'''// Generated from Support/Skins/*.json – do not edit by hand.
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
            sys.exit(f"textures.json: pack {pack.get('id', '?')}: field '{key}' missing")
    if pack["emulator"] not in catalog["emulators"]:
        sys.exit(f"textures.json: pack {pack['id']}: unbekannter Emulator {pack['emulator']}")
(src / "Core" / "TextureCatalogData.swift").write_text(f'''// Generated from Support/textures.json – do not edit by hand.
enum TextureCatalogData {{
    static let json = {raw(textures)}
}}
''', encoding="utf-8")

# Updatable catalogs: {"catalog": name, "version": n, "items": …} – a newer copy in
# Application Support/RetroSlim/Catalogs replaces the built-in one (CatalogStore)
catalogs = []
for path in sorted((root / "Support" / "Catalogs").glob("*.json")):
    text = path.read_text(encoding="utf-8")
    data = json.loads(text)
    for key in ("catalog", "version", "items"):
        if key not in data:
            sys.exit(f"Catalogs/{path.name}: field '{key}' missing")
    if data["catalog"] != path.stem:
        sys.exit(f"Catalogs/{path.name}: 'catalog' must be '{path.stem}'")
    catalogs.append((path.stem, text))
catalog_entries = ",\n        ".join(f'"{name}": {raw(text)}' for name, text in catalogs)
(src / "Core" / "BuiltInCatalogs.swift").write_text(f'''// Generated from Support/Catalogs/*.json – do not edit by hand.
enum BuiltInCatalogs {{
    static let json: [String: String] = [
        {catalog_entries}
    ]
}}
''', encoding="utf-8")

# Local keys (never in the repository): Support/local-secrets.json -> Core/LocalSecrets.swift
secrets_file = root / "Support" / "local-secrets.json"
secrets = json.loads(secrets_file.read_text(encoding="utf-8")) if secrets_file.exists() else {}
def swift_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'
SECRET_KEYS = ["steamGridDBKey", "igdbClientId", "igdbClientSecret",
               "retroAchievementsUser", "retroAchievementsKey"]
secret_lines = "\n".join(f"    static let {k} = {swift_string(secrets.get(k, ''))}" for k in SECRET_KEYS)
(src / "Core" / "LocalSecrets.swift").write_text(f'''// Generated from Support/local-secrets.json – not in the repository.
enum LocalSecrets {{
{secret_lines}
}}
''', encoding="utf-8")

print(f"OK: DefaultConfig.swift, BuiltInSkins.swift ({len(skins)} Skins), TextureCatalogData.swift ({len(catalog['packs'])} Pakete), BuiltInCatalogs.swift ({len(catalogs)} Kataloge), LocalSecrets.swift")

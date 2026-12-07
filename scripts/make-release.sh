#!/bin/bash
# Release for Sparkle (app self-updates): signs the DMG with the project's EdDSA key and writes
# build/release/appcast.xml. Upload both files to the GitHub release “v$VERSION” (marked latest) – the app reads
# https://github.com/fitouriclaude/retroslim/releases/latest/download/appcast.xml
# Release notes come from Support/Catalogs/whats-new.json (entry for this version).
# CHANNEL=beta marks a beta (only offered with “Try beta versions”).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)
DMG="build/RetroSlim-$VERSION.dmg"
[ -f "$DMG" ] || { echo "$DMG is missing – build first."; exit 1; }
TOOLS="${SPARKLE_BIN:-$HOME/RetroLauncherDev/tools/sparkle/bin}"
SECRETS=Support/local-secrets.json
[ -x "$TOOLS/sign_update" ] || { echo "Sparkle tools missing in $TOOLS"; exit 1; }
# The private key never touches the command line or a file: local-secrets.json → stdin
SIG=$(python3 -c "import json,sys; print(json.load(open('$SECRETS'))['sparklePrivateKey'])" | "$TOOLS/sign_update" --ed-key-file - "$DMG")
mkdir -p build/release
cp "$DMG" build/release/
python3 - "$VERSION" "$SIG" "${CHANNEL:-}" > build/release/appcast.xml <<'PY'
import json, sys, html, email.utils
version, sig, channel = sys.argv[1], sys.argv[2], sys.argv[3]
notes = json.load(open("Support/Catalogs/whats-new.json"))["items"]
entry = next((n for n in notes if n["version"] == version), None)
items = "".join(f"<li><b>{html.escape(i['title'])}</b> – {html.escape(i['text'])}</li>" for i in (entry or {}).get("items", []))
url = f"https://github.com/fitouriclaude/retroslim/releases/download/v{version}/RetroSlim-{version}.dmg"
chan = f"\n      <sparkle:channel>{channel}</sparkle:channel>" if channel else ""
print(f'''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>RetroSlim</title>
    <item>
      <title>RetroSlim {version}</title>
      <pubDate>{email.utils.formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{version}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>{chan}
      <description><![CDATA[<ul>{items}</ul>]]></description>
      <enclosure url="{url}" type="application/octet-stream" {sig} />
    </item>
  </channel>
</rss>''')
PY
echo "Release files in build/release: $(ls build/release | tr '\n' ' ')"

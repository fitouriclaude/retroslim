# RetroSlim theme format 2

One theme = **one JSON file** (plus optional asset files next to it). Built-in themes live in
`Support/Skins/`, own ones in `~/Library/Application Support/RetroSlim/Skins/` or in a `Skins` folder
next to the ROM folder. Format 1 (all keys flat, before December 2026) is still read.

```json
{
  "format": "retroslim-theme",
  "version": 2,
  "id": "my-theme",
  "name": "My Theme",
  "description": "One line shown in Settings → Appearance.",
  "author": "optional",
  "order": 50,
  "appearance": "dark",
  "colors": {
    "page": "#14101A",
    "card": "#201A29CC",
    "sidebar": "#100C15",
    "text": "#F2F0F7",
    "secondaryText": "#A39FAE",
    "accent": "#8B7BFF",
    "accent2": { "light": "#5B4BDF", "dark": "#8B7BFF" }
  },
  "fonts":   { "body": "default", "headline": "futura", "headlineCase": "upper" },
  "shape":   { "cornerRadius": 12, "shadowOpacity": 0.45 },
  "layout":  { "style": "classic", "boxes3D": true, "heroStage": "box" },
  "effects": { "background": "laylow", "calm": true },
  "assets":  { "background": "bg.png", "logo": "logo.png", "fonts": ["Pixel.ttf"], "sounds": { "launch": "go.wav" } }
}
```

| Key | Values |
|---|---|
| `appearance` | `light`, `dark`, `system` |
| `colors.*` | `#RRGGBB` or `#RRGGBBAA`, or `{ "light": …, "dark": … }`. Required: `page`, `card`, `secondaryText`, `accent` |
| `fonts.body` | `default`, `rounded`, `serif`, `monospaced` |
| `fonts.headline` | `default`, `rounded`, `serif`, `monospaced`, `helvetica`, `futura` (missing = like body) |
| `fonts.headlineCase` | `upper` = headings in capitals |
| `shape.cornerRadius` | points (default 18), `shape.shadowOpacity` 0–1 |
| `layout.style` | `classic`, `showcase`, `tv` |
| `layout.boxes3D` | 3D boxes instead of flat covers on tiles |
| `layout.heroStage` | `box` = big floating 3D box in the Home header |
| `effects.background` | `none`, `vaporwave`, `aurora`, `meta`, `frost`, `steam`, `laylow` |
| `effects.calm` | one accent hue only, quieter backgrounds |
| `assets.*` | paths relative to the theme file. **Read and checked, not drawn yet** – the base for the theme kit |

Rules
- Unknown keys are ignored, so newer themes still load in older app versions (and the other way round).
- Importing a theme (Settings → Appearance → Import) copies the JSON and its asset files.
- Code: `DesignSystem/Skin.swift` (reading/writing), `DesignSystem/Theme.swift` (what the interface uses).

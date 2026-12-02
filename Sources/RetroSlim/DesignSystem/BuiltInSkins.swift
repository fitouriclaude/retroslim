// Automatisch erzeugt aus Support/Skins/*.json – nicht von Hand bearbeiten.
import Foundation

enum BuiltInSkins {
    static let json: [String] = [
        ###"""
{
  "id": "classic",
  "order": 1,
  "name": "Klassisch",
  "description": "Hell und ruhig wie apple.com – großes Titelbild, Regale, Kacheln.",
  "appearance": "system",
  "font": "default",
  "cornerRadius": 18,
  "shadowOpacity": 0.08,
  "colors": {
    "page": {
      "light": "#F5F5F7",
      "dark": "#000000"
    },
    "card": {
      "light": "#FFFFFF",
      "dark": "#1C1C1E"
    },
    "sidebar": {
      "light": "#ECECEF",
      "dark": "#141416"
    },
    "text": {
      "light": "#1D1D1F",
      "dark": "#F5F5F7"
    },
    "secondaryText": {
      "light": "#6E6E73",
      "dark": "#98989D"
    },
    "accent": {
      "light": "#0071E3",
      "dark": "#2997FF"
    }
  },
  "layout": "classic",
  "effect": "none"
}
"""###,
        ###"""
{
  "id": "showcase",
  "order": 2,
  "name": "Showcase",
  "description": "Kino-Bühne: großes Cover-Karussell, dunkler Raum, weiche Polarlichter.",
  "appearance": "dark",
  "font": "default",
  "cornerRadius": 20,
  "shadowOpacity": 0.45,
  "layout": "showcase",
  "effect": "aurora",
  "colors": {
    "page": "#07080C",
    "card": "#14161D",
    "sidebar": "#0B0C11",
    "text": "#F4F5F8",
    "secondaryText": "#8D93A5",
    "accent": "#5E8BFF",
    "accent2": "#B05CFF"
  }
}
"""###,
        ###"""
{
  "id": "tv",
  "order": 3,
  "name": "TV-Modus",
  "description": "Wie Apple TV: Kinobühne mit Screenshot, Konsolenlogo und Reihen zum Durchblättern – ideal vom Sofa.",
  "appearance": "dark",
  "font": "rounded",
  "cornerRadius": 14,
  "shadowOpacity": 0.5,
  "layout": "tv",
  "effect": "none",
  "colors": {
    "page": "#0B0C10",
    "card": "#1A1C22",
    "sidebar": "#08090C",
    "text": "#FFFFFF",
    "secondaryText": "#9DA3B2",
    "accent": "#FFFFFF",
    "accent2": "#3DA1FF"
  }
}
"""###,
        ###"""
{
  "id": "vaporwave",
  "order": 4,
  "name": "Vaporwave",
  "description": "Sonnenuntergang, Neon-Gitter, Pink und Türkis – A E S T H E T I C.",
  "appearance": "dark",
  "font": "default",
  "cornerRadius": 6,
  "shadowOpacity": 0.55,
  "layout": "showcase",
  "effect": "vaporwave",
  "headline": "upper",
  "colors": {
    "page": "#1A0B2E",
    "card": "#2A1250",
    "sidebar": "#140726",
    "text": "#FFF0FB",
    "secondaryText": "#C9A6E8",
    "accent": "#FF4FD8",
    "accent2": "#22F2FF"
  }
}
"""###,
        ###"""
{
  "id": "midnight",
  "order": 5,
  "name": "Mitternacht",
  "description": "Tiefes Schwarz, kühles Blau und ein Hauch Polarlicht – für lange Abende.",
  "appearance": "dark",
  "font": "default",
  "cornerRadius": 18,
  "shadowOpacity": 0.4,
  "colors": {
    "page": "#07070A",
    "card": "#14141B",
    "sidebar": "#0C0C11",
    "text": "#F2F2F7",
    "secondaryText": "#8E8E9A",
    "accent": "#0A84FF",
    "accent2": "#5E5CE6"
  },
  "layout": "classic",
  "effect": "aurora"
}
"""###,
        ###"""
{
  "id": "darkmeta",
  "order": 6,
  "name": "Darkmeta",
  "description": "Dunkel und erwachsen: Serifen-Typografie, gläserne Flächen, feines Korn und ein langsam kreisendes Punktfeld.",
  "appearance": "dark",
  "font": "default",
  "headlineFont": "serif",
  "cornerRadius": 16,
  "shadowOpacity": 0.35,
  "layout": "classic",
  "effect": "meta",
  "colors": {
    "page": "#0C0C0F",
    "card": "#16161B",
    "sidebar": "#09090B",
    "text": "#ECE9E2",
    "secondaryText": "#8D8B94",
    "accent": "#ECE6D8",
    "accent2": "#8FA6C9"
  }
}
"""###,
        ###"""
{
  "id": "liquid",
  "order": 7,
  "name": "Liquid",
  "description": "Hell und edel wie Liquid Glass: gläserne Flächen, große Glas-Titel und eine frei wählbare Akzentfarbe.",
  "appearance": "light",
  "font": "default",
  "cornerRadius": 22,
  "shadowOpacity": 0.1,
  "layout": "classic",
  "effect": "liquid",
  "accentAdjustable": true,
  "colors": {
    "page": "#EDF2F4",
    "card": "#FFFFFF",
    "text": "#0F171B",
    "secondaryText": "#5B6870",
    "accent": "#12B5AE",
    "accent2": "#7A8CFF"
  }
}
"""###
    ]
}

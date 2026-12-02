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
  "description": "Wie Apple TV: große Bühne, Reihen zum Durchblättern, ideal mit Controller vom Sofa.",
  "appearance": "dark",
  "font": "rounded",
  "cornerRadius": 16,
  "shadowOpacity": 0.5,
  "layout": "tv",
  "effect": "none",
  "colors": {
    "page": "#0E0F12",
    "card": "#1D1F25",
    "sidebar": "#0A0B0D",
    "text": "#FFFFFF",
    "secondaryText": "#9A9FAD",
    "accent": "#FFFFFF",
    "accent2": "#3DA1FF"
  }
}
"""###,
        ###"""
{
  "id": "compact",
  "order": 4,
  "name": "Kompakt",
  "description": "Liste statt Kacheln – viele Spiele auf einen Blick, schnell sortiert.",
  "appearance": "system",
  "font": "default",
  "cornerRadius": 10,
  "shadowOpacity": 0.05,
  "layout": "compact",
  "effect": "none",
  "colors": {
    "page": {
      "light": "#FFFFFF",
      "dark": "#161618"
    },
    "card": {
      "light": "#F6F6F8",
      "dark": "#202023"
    },
    "sidebar": {
      "light": "#F2F2F5",
      "dark": "#111113"
    },
    "text": {
      "light": "#1D1D1F",
      "dark": "#F2F2F4"
    },
    "secondaryText": {
      "light": "#6E6E73",
      "dark": "#98989D"
    },
    "accent": {
      "light": "#0A84FF",
      "dark": "#0A84FF"
    }
  }
}
"""###,
        ###"""
{
  "id": "vaporwave",
  "order": 5,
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
  "id": "arcade",
  "order": 6,
  "name": "Arcade-Automat",
  "description": "Spielhalle um Mitternacht: Röhrenbild, Leuchtschrift, Münzschlitz-Gefühl.",
  "appearance": "dark",
  "font": "monospaced",
  "cornerRadius": 4,
  "shadowOpacity": 0.6,
  "layout": "tv",
  "effect": "arcade",
  "headline": "upper",
  "colors": {
    "page": "#050507",
    "card": "#121218",
    "sidebar": "#08080B",
    "text": "#F2FFF6",
    "secondaryText": "#7FA88E",
    "accent": "#FFD400",
    "accent2": "#FF2E63"
  }
}
"""###,
        ###"""
{
  "id": "magazin",
  "order": 7,
  "name": "Retro-Magazin",
  "description": "Wie ein Spielemagazin der 90er: Papier, Serifen, große Zeilen.",
  "appearance": "light",
  "font": "serif",
  "cornerRadius": 2,
  "shadowOpacity": 0.12,
  "layout": "classic",
  "effect": "paper",
  "headline": "light",
  "colors": {
    "page": "#F3ECDD",
    "card": "#FBF7EE",
    "sidebar": "#EAE1CE",
    "text": "#211B14",
    "secondaryText": "#7A6A55",
    "accent": "#C8361D",
    "accent2": "#1F5AA8"
  }
}
"""###,
        ###"""
{
  "id": "midnight",
  "order": 8,
  "name": "Mitternacht",
  "description": "Tiefes Schwarz, kühles Blau – für lange Abende.",
  "appearance": "dark",
  "font": "default",
  "cornerRadius": 18,
  "shadowOpacity": 0.4,
  "colors": {
    "page": "#08080B",
    "card": "#15151B",
    "sidebar": "#0E0E12",
    "text": "#F2F2F7",
    "secondaryText": "#8E8E99",
    "accent": "#0A84FF"
  },
  "layout": "classic"
}
"""###,
        ###"""
{
  "id": "graphite",
  "order": 9,
  "name": "Graphit",
  "description": "Reduziert in Grau mit orangem Akzent.",
  "appearance": "system",
  "font": "default",
  "cornerRadius": 12,
  "shadowOpacity": 0.06,
  "colors": {
    "page": {
      "light": "#EDEDF0",
      "dark": "#111113"
    },
    "card": {
      "light": "#FAFAFB",
      "dark": "#1E1E21"
    },
    "sidebar": {
      "light": "#E2E2E6",
      "dark": "#18181B"
    },
    "text": {
      "light": "#1C1C1E",
      "dark": "#EDEDF0"
    },
    "secondaryText": {
      "light": "#73737A",
      "dark": "#8E8E94"
    },
    "accent": {
      "light": "#E8590C",
      "dark": "#FF8A3D"
    }
  },
  "layout": "classic"
}
"""###,
        ###"""
{
  "id": "gameboy",
  "order": 10,
  "name": "Game Boy",
  "description": "Die vier Grüntöne des Originals, eckig und pixelig.",
  "appearance": "light",
  "font": "monospaced",
  "cornerRadius": 8,
  "shadowOpacity": 0.12,
  "colors": {
    "page": "#C4CFA1",
    "card": "#D9E2B8",
    "sidebar": "#B5C28E",
    "text": "#0F380F",
    "secondaryText": "#306230",
    "accent": "#306230"
  },
  "layout": "compact"
}
"""###,
        ###"""
{
  "id": "famicom",
  "order": 11,
  "name": "Famicom",
  "description": "Creme und Weinrot wie die japanische Konsole von 1983.",
  "appearance": "light",
  "font": "rounded",
  "cornerRadius": 14,
  "shadowOpacity": 0.08,
  "colors": {
    "page": "#F2ECDF",
    "card": "#FFFCF5",
    "sidebar": "#E8DFCC",
    "text": "#2B2622",
    "secondaryText": "#8A7E6B",
    "accent": "#A51C30"
  },
  "layout": "classic"
}
"""###
    ]
}

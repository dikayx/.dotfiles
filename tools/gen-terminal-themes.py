#!/usr/bin/env python3
"""Single source of truth for the terminal look (colors + font).

- Colors come from the macOS Terminal.app profile (platforms/macos/Predawn.terminal).
- The font is defined in FONT below (the files live in fonts/).

Generated from it:
  platforms/macos/Predawn.terminal           (only the Font entry is patched)
  platforms/linux/predawn.dconf              (gnome-terminal profile)
  platforms/windows/predawn.scheme.json      (Windows Terminal color scheme fragment)
  platforms/windows/terminal-defaults.json   (Windows Terminal profiles.defaults: scheme + font)

Ghostty is configured by hand in configs/unix/.config/ghostty/config.

Usage: python3 tools/gen-terminal-themes.py
"""
import base64
import json
import plistlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "platforms/macos/Predawn.terminal"
LINUX_OUT = ROOT / "platforms/linux/predawn.dconf"
WINDOWS_OUT = ROOT / "platforms/windows/predawn.scheme.json"
WINDOWS_DEFAULTS_OUT = ROOT / "platforms/windows/terminal-defaults.json"
LINUX_UUID = "5d0c3f5e-7a3b-4c1e-9f4a-6b1f2e8d9a10"  # keep in sync with platforms/linux/platform.sh

# The terminal font. Weight matches the Ghostty config (font-style = SemiBold).
# Change it here and re-run this script to update every terminal at once.
FONT = {
    "family": "Source Code Pro",
    "postscript": "SourceCodePro-Semibold",  # Terminal.app (size is kept from the profile)
    "pango": "Source Code Pro Semi-Bold",    # gnome-terminal
    "weight": "semi-bold",                   # Windows Terminal
    "size": 12,                              # gnome-terminal / Windows Terminal
}

ANSI = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]


def hex_color(blob: bytes) -> str:
    """Terminal.app stores colors as NSKeyedArchiver blobs holding an 'r g b' string."""
    m = re.search(rb"(\d\.?\d*) (\d\.?\d*) (\d\.?\d*)", blob)
    r, g, b = (round(float(x) * 255) for x in m.groups())
    return f"#{r:02x}{g:02x}{b:02x}"


profile = plistlib.load(SOURCE.open("rb"))
c = {k[:-5]: hex_color(v) for k, v in profile.items() if k.endswith("Color") and isinstance(v, bytes)}

palette = [c[f"ANSI{n}"] for n in ANSI] + [c[f"ANSIBright{n}"] for n in ANSI]
name = profile["name"]


# --- Terminal.app (patch only the Font blob, keep Apple's formatting of everything else) ---
def patch_macos_font() -> bool:
    archive = plistlib.loads(profile["Font"])
    objects = archive["$objects"]
    font = next(o for o in objects if isinstance(o, dict) and "NSName" in o)
    if objects[font["NSName"].data] == FONT["postscript"]:
        return False
    objects[font["NSName"].data] = FONT["postscript"]
    b64 = base64.b64encode(plistlib.dumps(archive, fmt=plistlib.FMT_BINARY)).decode()
    lines = "\n".join("\t" + b64[i : i + 68] for i in range(0, len(b64), 68))
    text = SOURCE.read_text()
    text, n = re.subn(
        r"(<key>Font</key>\s*<data>\n).*?(\n\t</data>)", lambda m: m.group(1) + lines + m.group(2), text, flags=re.S
    )
    assert n == 1, "Font entry not found in Predawn.terminal"
    SOURCE.write_text(text)
    return True


macos_changed = patch_macos_font()

# --- gnome-terminal (Linux Mint) ---
LINUX_OUT.write_text(
    f"""[:{LINUX_UUID}]
visible-name='{name}'
use-theme-colors=false
use-system-font=false
font='{FONT["pango"]} {FONT["size"]}'
foreground-color='{c["Text"]}'
background-color='{c["Background"]}'
bold-color-same-as-fg=true
cursor-colors-set=true
cursor-background-color='{c["Cursor"]}'
cursor-foreground-color='{c["Background"]}'
cursor-blink-mode='off'
cursor-shape='block'
default-size-columns={profile["columnCount"]}
default-size-rows={profile["rowCount"]}
palette=[{", ".join(repr(x) for x in palette)}]
"""
)

# --- Windows Terminal (settings fragment) ---
keys = ["black", "red", "green", "yellow", "blue", "purple", "cyan", "white"]
scheme = {"name": name}
scheme.update({k: palette[i] for i, k in enumerate(keys)})
scheme.update({"bright" + k.capitalize(): palette[i + 8] for i, k in enumerate(keys)})
scheme.update({"background": c["Background"], "foreground": c["Text"], "cursorColor": c["Cursor"]})
WINDOWS_OUT.write_text(json.dumps({"schemes": [scheme]}, indent=2) + "\n")

WINDOWS_DEFAULTS_OUT.write_text(
    json.dumps(
        {"colorScheme": name, "font": {"face": FONT["family"], "size": FONT["size"], "weight": FONT["weight"]}},
        indent=2,
    )
    + "\n"
)

print(f"Wrote {LINUX_OUT.relative_to(ROOT)}, {WINDOWS_OUT.relative_to(ROOT)}, {WINDOWS_DEFAULTS_OUT.relative_to(ROOT)}")
print("Patched the Font entry in " + str(SOURCE.relative_to(ROOT)) if macos_changed else "Predawn.terminal font already up to date")

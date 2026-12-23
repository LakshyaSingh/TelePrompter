#!/usr/bin/env python3
"""Writes Resources/AppIcon.icon (open it in Icon Composer to tweak).

Concept: an opening quotation mark in glass, for the spoken word. Teal, one bold shape, readable at 16 px.
"""
import json, pathlib, shutil

ICON = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "AppIcon.icon"


def color(hex_, alpha=1.0):
    r, g, b = (int(hex_[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return f"extended-srgb:{r:.5f},{g:.5f},{b:.5f},{alpha:.5f}"


def solid(hex_, alpha=1.0): return {"solid": color(hex_, alpha)}
def grad(top, bottom): return {"linear-gradient": [color(top), color(bottom)]}
def modes(light, dark): return [{"value": light}, {"appearance": "dark", "value": dark}]


def mark(cx, cy=606, r=144):
    """One comma of the quotation mark; the thick round stroke softens the tail tip."""
    return (f'<path stroke="#fff" stroke-width="64" stroke-linejoin="round" stroke-linecap="round" '
            f'd="M{cx + 96} {cy - 306}C{cx - 70} {cy - 250} {cx - r} {cy - 124} {cx - r} {cy}'
            f'A{r} {r} 0 1 0 {cx - 4} {cy - r}C{cx + 8} {cy - 206} {cx + 46} {cy - 262} {cx + 106} {cy - 292}Z"/>')


# name, shape, light fill, dark fill, translucency
LAYERS = [
    ("mark-front", mark(338), solid("FFFFFF"), solid("FFFFFF"), 0.15),
    ("mark-back", mark(686), solid("FFFFFF", 0.72), solid("9BECF7", 0.85), 0.35),
]

shutil.rmtree(ICON, ignore_errors=True)
(ICON / "Assets").mkdir(parents=True)
groups = []
for name, svg, light, dark, translucency in LAYERS:
    (ICON / "Assets" / f"{name}.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><g fill="#fff">{svg}</g></svg>\n')
    groups.append({
        "name": name,
        "layers": [{"image-name": f"{name}.svg", "name": name, "glass": True, "fill-specializations": modes(light, dark)}],
        "shadow": {"kind": "neutral", "opacity": 0.5},
        "translucency": {"enabled": True, "value": translucency},
    })
(ICON / "icon.json").write_text(json.dumps({
    "fill-specializations": modes(grad("26C6DA", "00728F"), grad("12748E", "04384A")),
    "groups": groups,
    "supported-platforms": {"squares": ["macOS"]},
}, indent=2) + "\n")
print(f"wrote {ICON}")

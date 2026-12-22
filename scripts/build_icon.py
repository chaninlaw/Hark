#!/usr/bin/env python3
"""Draw Hark's mark: a counter-clockwise arrow (go back) around a sound wave.

Writes the Icon Composer layers and the menu bar glyphs from one geometry, so
the Dock icon and the menu bar always match. Run: python3 scripts/build_icon.py
"""
import json
import math
from pathlib import Path

APP = Path(__file__).resolve().parent.parent / "Hark"
ICON = APP / "AppIcon.icon"
ASSETS = APP / "Assets.xcassets"

OFF_WHITE, LIME = "#F2F3EE", "#C8E64A"


def ring(c, r, width, head, color, gap=62, cy=None):
    """Open ring whose arrowhead sits at the top and points back (left)."""
    cy = c if cy is None else cy
    end = math.radians(-90)                 # arrow tip side: 12 o'clock
    start = math.radians(-90 - gap)         # the opening, upper left
    x0, y0 = c + r * math.cos(end), cy + r * math.sin(end)
    outer, inner = r + width / 2, r - width / 2

    def at(radius, angle):
        return f"{c + radius * math.cos(angle):.2f} {cy + radius * math.sin(angle):.2f}"

    # A filled outline, not a stroke: the glass effect lights the straight line
    # that would close an open path, which shows as a scratch across the opening.
    arc = (f'<path d="M{at(outer, end)}A{outer} {outer} 0 1 1 {at(outer, start)}'
           f'A{width / 2} {width / 2} 0 0 1 {at(inner, start)}'
           f'A{inner} {inner} 0 1 0 {at(inner, end)}Z" fill="{color}"/>')
    tip = x0 - head * 0.95
    base = x0 + head * 0.12
    j = head * 0.16
    arrow = (f'<path d="M{tip:.2f} {y0:.2f}L{base:.2f} {y0 - head * .72:.2f}V{y0 + head * .72:.2f}Z" '
             f'fill="{color}" stroke="{color}" stroke-width="{j:.2f}" stroke-linejoin="round"/>')
    return arc + arrow


def bars(c, heights, width, pitch, color, cy=None):
    cy = c if cy is None else cy
    left = c - pitch * (len(heights) - 1) / 2
    return "".join(
        f'<rect x="{left + i * pitch - width / 2:.2f}" y="{cy - h / 2:.2f}" width="{width}" '
        f'height="{h}" rx="{width / 2}" fill="{color}"/>' for i, h in enumerate(heights))


def svg(size, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
            f'viewBox="0 0 {size} {size}">{body}</svg>\n')


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def imageset(name, body):
    folder = ASSETS / f"{name}.imageset"
    write(folder / f"{name}.svg", svg(18, body))
    write(folder / "Contents.json", json.dumps({
        "images": [{"filename": f"{name}.svg", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"preserves-vector-representation": True,
                       "template-rendering-intent": "template"}}, indent=2) + "\n")


write(ICON / "Assets" / "ring.svg", svg(1024, ring(512, 296, 58, 116, OFF_WHITE, cy=528)))
write(ICON / "Assets" / "wave.svg", svg(1024, bars(512, [104, 214, 316, 174, 84], 44, 78, LIME, cy=528)))
write(ICON / "icon.json", json.dumps({
    "fill": {"linear-gradient": ["srgb:0.173,0.176,0.173,1.0", "srgb:0.071,0.075,0.071,1.0"]},
    "groups": [
        {"layers": [{"image-name": "wave.svg", "name": "wave"}],
         "shadow": {"kind": "neutral", "opacity": 0.5},
         "translucency": {"enabled": False, "value": 0.5}},
        {"layers": [{"image-name": "ring.svg", "name": "ring"}],
         "shadow": {"kind": "neutral", "opacity": 0.5},
         "translucency": {"enabled": False, "value": 0.5}}],
    "supported-platforms": {"squares": ["macOS"]}}, indent=2) + "\n")

write(ASSETS / "Contents.json", '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')
K = "#000"
imageset("mark", ring(9, 6.5, 1.5, 3.4, K, cy=10) + bars(9, [3, 6.4, 3.8], 1.5, 2.7, K, cy=10))
imageset("mark-paused", ring(9, 6.5, 1.5, 3.4, K, cy=10) + bars(9, [5, 5], 1.6, 3.4, K, cy=10))
imageset("mark-saved", ring(9, 6.5, 1.5, 3.4, K, cy=10) +
         f'<path d="M6.2 10.2L8.3 12.2L11.9 8.1" fill="none" stroke="{K}" stroke-width="1.6" '
         'stroke-linecap="round" stroke-linejoin="round"/>')

"""Writes the app icon, Assets/AppIcon.icon, from the mark in docs/design/logos/app-icon.svg.

Run from the repository root: python3 scripts/make-icon.py

The icon is an Icon Composer document: the ground is a solid fill of `mark-ground`, and the arch
and the ember are separate layers over it, so iOS and macOS can draw the light, dark and tinted
appearances and the Liquid Glass treatment themselves (docs/design/native.md). Xcode builds flat
icons from it for iOS 18. The colours come from docs/design/tokens.json; the shapes are those of
app-icon.svg, with the arch's stroke turned into an outline.
"""
import json
import pathlib

OUT = pathlib.Path("Assets/AppIcon.icon")


def token(name):
    tokens = json.loads(pathlib.Path("docs/design/tokens.json").read_text())["color"]["tokens"]
    return next(t["value"]["light"] for t in tokens if t["name"] == name)


def icon_colour(hex_value):
    """Icon Composer's colour form: sRGB components from 0 to 1."""
    h = hex_value.lstrip("#")
    parts = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)] + [1]
    return "srgb:" + ",".join(f"{p:.5f}" for p in parts)


def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{body}</svg>\n'


# app-icon.svg draws the arch as a 96 wide stroke with round ends along
# M288 800 V496 A224 224 0 0 1 736 496 V800. This is the same shape as a filled outline:
# outer radius 272, inner radius 176, and a half circle of radius 48 at each foot.
ARCH = ("M240 800V496A272 272 0 0 1 784 496V800A48 48 0 0 1 688 800V496"
        "A176 176 0 0 0 336 496V800A48 48 0 0 1 240 800Z")


def main():
    assets = OUT / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    (assets / "Arch.svg").write_text(svg(f'<path d="{ARCH}" fill="{token("mark-arch")}"/>'))
    (assets / "Ember.svg").write_text(svg(f'<circle cx="512" cy="664" r="80" fill="{token("mark-ember")}"/>'))
    document = {
        "fill": {"solid": icon_colour(token("mark-ground"))},
        # The first group is drawn on top.
        "groups": [
            {"layers": [{"image-name": "Ember.svg", "name": "Ember"}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": True, "value": 0.5}},
            {"layers": [{"image-name": "Arch.svg", "name": "Arch"}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": True, "value": 0.5}},
        ],
        "supported-platforms": {"squares": "shared"},
    }
    (OUT / "icon.json").write_text(json.dumps(document, indent=2, separators=(",", " : ")) + "\n")
    print(f"Wrote {OUT}")


main()

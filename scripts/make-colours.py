"""Writes the brand's colour sets from docs/design/tokens.json into each asset catalogue.

Run from the repository root: python3 scripts/make-colours.py

Only the brand's own colours become assets (docs/design/native.md): `AccentColor` holds `tile`,
and the four meanings and the person colours get a set each. Surfaces and text come from the
system, so they get none.
"""
import json
import pathlib

CATALOGUES = ["Assets/iOS/Assets.xcassets", "Assets/macOS/Assets.xcassets", "Assets/Widget/Assets.xcassets"]

# Colour set name to token name.
SETS = {"AccentColor": "tile"}
for token in ["tile-ink", "tile-wash", "on-tile", "ember", "ember-ink", "ember-wash", "brass", "brass-ink",
              "brass-wash", "danger", "danger-wash"] + [f"person-{n}" for n in range(1, 7)]:
    SETS["".join(part.capitalize() for part in token.split("-"))] = token

INFO = {"author": "xcode", "version": 1}


def components(hex_value):
    h = hex_value.lstrip("#")
    return {"alpha": "1.000", "blue": f"0x{h[4:6]}", "green": f"0x{h[2:4]}", "red": f"0x{h[0:2]}"}


def colour_set(value):
    light = {"color": {"color-space": "srgb", "components": components(value["light"])}, "idiom": "universal"}
    dark = {
        "appearances": [{"appearance": "luminosity", "value": "dark"}],
        "color": {"color-space": "srgb", "components": components(value["dark"])},
        "idiom": "universal",
    }
    return {"colors": [light, dark], "info": INFO}


def main():
    tokens = {t["name"]: t["value"] for t in json.loads(pathlib.Path("docs/design/tokens.json").read_text())["color"]["tokens"]}
    for catalogue in CATALOGUES:
        root = pathlib.Path(catalogue)
        root.mkdir(parents=True, exist_ok=True)
        (root / "Contents.json").write_text(json.dumps({"info": INFO}, indent=2, separators=(",", " : ")) + "\n")
        for name, token in SETS.items():
            folder = root / f"{name}.colorset"
            folder.mkdir(exist_ok=True)
            (folder / "Contents.json").write_text(json.dumps(colour_set(tokens[token]), indent=2, separators=(",", " : ")) + "\n")
        print(f"Wrote {len(SETS)} colour sets to {catalogue}")


main()

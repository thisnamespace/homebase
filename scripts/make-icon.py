"""Draws the placeholder Inglenook app icon: a white house with a door, on blue.
Run: python3 make_icon.py <out.png>
"""
import sys
from PIL import Image, ImageDraw

S = 4096  # draw large, then scale down for smooth edges
img = Image.new("RGB", (S, S))
px = img.load()
top, bottom = (58, 150, 255), (0, 92, 214)
for y in range(S):
    t = y / (S - 1)
    row = tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    for x in range(S):
        px[x, y] = row
d = ImageDraw.Draw(img)
u = S / 1024
white = (255, 255, 255)
# One solid house: a pentagon with rounded corners, made by stroking its outline with a round pen.
house = [(512, 268), (760, 478), (760, 760), (264, 760), (264, 478)]
pts = [(x * u, y * u) for x, y in house]
d.polygon(pts, fill=white)
pen = 44 * u
d.line(pts + [pts[0]], fill=white, width=round(pen * 2), joint="curve")
for x, y in pts:
    d.ellipse([x - pen, y - pen, x + pen, y + pen], fill=white)
# The door, in the icon's own blue, with a white step under it.
d.rounded_rectangle([452 * u, 590 * u, 572 * u, 720 * u], radius=60 * u, fill=(0, 104, 228))
d.rectangle([452 * u, 655 * u, 572 * u, 760 * u], fill=(0, 104, 228))
img.resize((1024, 1024), Image.LANCZOS).save(sys.argv[1], "PNG", optimize=True)

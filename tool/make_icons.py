"""Draws the app icon and writes every size the iOS and web projects need.

Run from the project folder: python3 tool/make_icons.py  (needs Pillow)
"""
import json
import os

from PIL import Image, ImageDraw

BLUE = (0x30, 0x50, 0xCC)  # the app's accent
WHITE = (0xFF, 0xFF, 0xFF)
PALE = (0x9F, 0xB2, 0xFF)

IOS = "ios/Runner/Assets.xcassets/AppIcon.appiconset"
WEB = "web"


def draw(size, length=0.70):
    """A two-tone capsule at 45 degrees. [length] is its share of the icon."""
    s = max(size * 4, 512)
    pill = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(pill)
    half, radius = s * length / 2, s * length * 0.215
    c, gap = s / 2, s * 0.017
    box = (c - half, c - radius, c + half, c + radius)
    d.rounded_rectangle(box, radius, fill=WHITE)
    right = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(right).rounded_rectangle(box, radius, fill=PALE)
    x = int(c)
    pill.paste(right.crop((x, 0, s, s)), (x, 0))
    d.rectangle((c - gap, 0, c + gap, s), fill=(0, 0, 0, 0))
    pill = pill.rotate(45, resample=Image.Resampling.BICUBIC)
    # RGB, not RGBA: the App Store rejects icons with transparency.
    icon = Image.new("RGB", (s, s), BLUE)
    icon.paste(pill, (0, 0), pill)
    return icon.resize((size, size), Image.Resampling.LANCZOS)


with open(os.path.join(IOS, "Contents.json")) as f:
    entries = json.load(f)["images"]
for e in entries:
    points = float(e["size"].split("x")[0])
    draw(round(points * int(e["scale"][0]))).save(os.path.join(IOS, e["filename"]))

for n in (192, 512):
    draw(n).save(f"{WEB}/icons/Icon-{n}.png")
    # Launchers may crop a maskable icon to its middle 80%.
    draw(n, 0.56).save(f"{WEB}/icons/Icon-maskable-{n}.png")
draw(32, 0.86).save(f"{WEB}/favicon.png")

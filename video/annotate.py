"""Mark the error on a frozen frame of each demo scene.

python3 annotate.py IN.png OUT.png SCENE
Coordinates are in the 1920x1080 frame cut.sh produces.
"""
import sys
from PIL import Image, ImageDraw, ImageFont

RED, GREEN = (255, 92, 92), (96, 224, 122)
F = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 40)

# Spotlight-style panels: left x 104..914, right x 1004..1816; rows 60 px from y 168.
# Windows panel: x 32..1026, bottom 808.
SCENES = {
    "vanish": dict(
        box=None,
        notes=[((509, 720), "Music was on screen and matches m.  Gone.", RED),
               ((1410, 720), "Music stays", GREEN)]),
    "late": dict(
        box=(116, 166, 900, 222),
        notes=[((509, 720), "Arrived late, took first place", RED),
               ((1410, 720), "Safari keeps first place", GREEN)]),
    "pinned": dict(
        box=(116, 166, 900, 222),
        notes=[((509, 720), "Preview was first and matches r.  Gone.", RED),
               ((1410, 720), "Preview stays first", GREEN)]),
    "win-vanish": dict(
        box=None,
        notes=[((529, 735), "Music was on screen and matches m.  Gone.", RED),
               ((1482, 720), "Music stays", GREEN)]),
    "win-late": dict(
        box=(46, 260, 540, 334),
        notes=[((529, 735), "Arrived late, took Best match", RED),
               ((1482, 720), "Safari keeps first place", GREEN)]),
}


def main(src, dst, scene):
    s = SCENES[scene]
    im = Image.open(src).convert("RGBA")
    over = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    if s["box"]:
        d.rounded_rectangle(s["box"], radius=12, outline=RED + (255,), width=5)
    for (cx, cy), text, col in s["notes"]:
        w = d.textlength(text, font=F)
        d.rounded_rectangle((cx - w / 2 - 22, cy - 12, cx + w / 2 + 22, cy + 56),
                            radius=16, fill=(0, 0, 0, 150))
        d.text((cx - w / 2, cy), text, font=F, fill=col + (255,))
    Image.alpha_composite(im, over).convert("RGB").save(dst)


if __name__ == "__main__":
    main(*sys.argv[1:4])

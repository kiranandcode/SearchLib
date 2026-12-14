"""Stage overlays for the theorem-beside-the-run segments (1920x1080 RGBA).

For each problem, stage i highlights the first i rows of the theorem: the
hypotheses as the run makes them true, then the conclusion (SearchLib), then
the other launcher's result, which breaks the conclusion.
Writes theorem/<p>-<i>.png. The left 920 px stay transparent for the clip.
"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "theorem")
os.makedirs(OUT, exist_ok=True)
SUP = "/System/Library/Fonts/Supplemental/"
MATH = ImageFont.truetype(SUP + "STIXTwoMath.otf", 50)
INST = ImageFont.truetype(SUP + "STIXTwoText-Italic.ttf", 32)
NAME = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 36)
LAB = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 30)
INK, GREY, BLUE = "#1f2328", "#8c959f", "#0550ae"
HL, GREEN, GREEN_BG, RED, RED_BG = "#fff1a8", "#1a7f37", "#dafbe1", "#cf222e", "#ffebe9"
X0, X1 = 960, 1880

# (name, hypotheses, conclusion, failure label, failure detail, thumbnail crop)
SPOT = (104, 76, 914, 656)
WIN = (32, 76, 1026, 810)
P = {
    "t1": ("step_no_vanishing",
           [("|screen| ≤ k", "8 apps on screen, k = 8"),
            ("x ∈ screen", "x = Music"),
            ("x ∈ ⟦q′⟧", "q′ = m, and Music matches m")],
           ("x ∈ step(screen, q′)", "Music kept"),
           "Spotlight", "Music dropped", "a1", SPOT),
    "t2": ("step_late_results",
           [("|screen| ≤ k", "8 apps on screen, k = 8"),
            ("screen ⊆ ⟦q′⟧", "q′ = sa, all 8 match sa")],
           ("screen ≼ step(screen, q′)", "Safari keeps the top spot, the rest stay in order"),
           "Spotlight", "Salary 2026.pdf took the top spot", "a2", SPOT),
    "t3": ("step_head",
           [("|screen| ≤ k", "8 apps on screen, k = 8"),
            ("screen = x :: rest", "x = Preview, first"),
            ("x ∈ ⟦q′⟧", "q′ = r, and Preview matches r")],
           ("head(step(screen, q′)) = x", "Preview keeps the top spot"),
           "Spotlight", "Rectangle took the top spot", "a3", SPOT),
    "t4": ("step_no_vanishing",
           [("|screen| ≤ k", "8 apps on screen, k = 8"),
            ("x ∈ screen", "x = Music"),
            ("x ∈ ⟦q′⟧", "q′ = m, and Music matches m")],
           ("x ∈ step(screen, q′)", "Music kept"),
           "Windows", "Music dropped", "a4", WIN),
    "t5": ("step_late_results",
           [("|screen| ≤ k", "8 apps on screen, k = 8"),
            ("screen ⊆ ⟦q′⟧", "q′ = sa, all 8 match sa")],
           ("screen ≼ step(screen, q′)", "Safari keeps the top spot, the rest stay in order"),
           "Windows", "Salary 2026.pdf took the top spot", "a5", WIN),
}

ROW = 118


def draw(p, stage):
    name, hyps, (cg, ci), who, fail, still, box = P[p]
    note = "for any index and any ranker:  3 documents arrive late" if "late" in name else None
    im = Image.new("RGBA", (1920, 1080), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rectangle((920, 0, 1920, 1080), fill="white")
    d.text((X0, 70), name, font=NAME, fill=BLUE)
    y = 150
    if note:
        d.text((X0, y), note, font=INST, fill=GREY)
        y += 70
    for i, (g, inst) in enumerate(hyps):
        on = stage > i
        if on: d.rounded_rectangle((X0 - 18, y - 10, X1, y + ROW - 14), 14, fill=HL)
        d.text((X0, y), g, font=MATH, fill=INK)
        d.text((X0, y + 62), inst, font=INST, fill=INK if on else GREY)
        y += ROW
    d.line((X0, y + 4, X1, y + 4), fill=INK, width=3)
    y += 26
    d.text((X0, y + 8), "⇒", font=MATH, fill=INK)
    bx = X0 + MATH.getlength("⇒") + 24
    on = stage > len(hyps)
    if on: d.rounded_rectangle((bx - 18, y - 10, X1, y + ROW - 14), 14, fill=GREEN_BG, outline=GREEN, width=3)
    d.text((bx, y), cg, font=MATH, fill=INK)
    d.text((bx, y + 62), ci, font=INST, fill=GREEN if on else GREY)
    if on:
        t = "SearchLib ✓"
        d.text((X1 - 24 - LAB.getlength(t), y + 64), t, font=LAB, fill=GREEN)
    y += ROW + 24
    if stage > len(hyps) + 1:
        th = Image.open(os.path.join(HERE, "still", still + ".png")).convert("RGB").crop(box)
        th.thumbnail((360, 300))
        d.rounded_rectangle((X0 - 18, y - 10, X1, y + th.height + 34), 14, fill=RED_BG, outline=RED, width=3)
        im.paste(th, (X0 + 4, y + 12))
        tx = X0 + th.width + 30
        d.text((tx, y + 20), who + " ✗", font=LAB, fill=RED)
        d.text((tx, y + 64), fail, font=INST, fill=RED)
        d.text((tx, y + 110), "breaks the conclusion", font=INST, fill=RED)
    return im


for p, v in P.items():
    for s in range(len(v[1]) + 3):
        draw(p, s).save(f"{OUT}/{p}-{s}.png")
print("ok")

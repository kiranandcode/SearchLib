# Title, lattice and theorem cards for the demo video (1920x1080).
import re, os
from PIL import Image, ImageDraw, ImageFont

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cards")
os.makedirs(OUT, exist_ok=True)
SUP = "/System/Library/Fonts/Supplemental/"
SERIF = lambda n: ImageFont.truetype(SUP + "STIXTwoText.ttf", n)
SERIF_I = lambda n: ImageFont.truetype(SUP + "STIXTwoText-Italic.ttf", n)
MATH = lambda n: ImageFont.truetype(SUP + "STIXTwoMath.otf", n)
MONO = lambda n: ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", n)
W, H = 1920, 1080
INK, GREY, BG = "#1f2328", "#6e7781", "#ffffff"
C = dict(kw="#8250df", ty="#0a7ea4", name="#0550ae", op="#cf222e", num="#953800", txt=INK)
KW = {"theorem", "def", "structure", "let", "fun", "by", "where", "abbrev"}
TY = {"List", "Nat", "Bool", "Prop", "Q", "α", "Ranker", "Matcher", "Engine"}
OPS = ["<+:", ":=", "→", "∧", "≤", "∈", "∉", "=", "::", "++"]


def tokens(line):
    for t in re.findall(r"<\+:|:=|::|\+\+|[A-Za-z_α][\w'.?]*|\s+|.", line):
        if t in KW: yield t, C["kw"]
        elif t in TY: yield t, C["ty"]
        elif t in OPS: yield t, C["op"]
        elif t.isdigit(): yield t, C["num"]
        else: yield t, C["txt"]


def code(d, x, y, src, size=30, name=None):
    f = MONO(size)
    lines = src.strip("\n").split("\n")
    lh = int(size * 1.55)
    wmax = max(f.getlength(l) for l in lines)
    d.rounded_rectangle([x - 36, y - 30, x + wmax + 36, y + lh * len(lines) + 18], 18, fill="#f6f8fa", outline="#d0d7de")
    for i, l in enumerate(lines):
        cx = x
        for t, col in tokens(l):
            if name and t == name.split(".")[-1]: col = C["name"]
            d.text((cx, y + i * lh), t, font=f, fill=col)
            cx += f.getlength(t)
    return wmax


def centred(d, y, s, font, fill=INK):
    d.text(((W - font.getlength(s)) / 2, y), s, font=font, fill=fill)


LEGEND = ["q ⊑ q′ : q′ refines q      ⟦q⟧ : the items q matches      ε : the empty query",
          "step(screen, q′) : the next screen, top k      ≼ : is a prefix of      s ↾ A : s filtered to A"]


def card(fname, name, math, lean, extra=None):
    im = Image.new("RGB", (W, H), BG); d = ImageDraw.Draw(im)
    centred(d, 120, name, MONO(40), C["name"])
    m = MATH(70)
    for i, line in enumerate(math):
        centred(d, 250 + i * 110, line, m)
    f = MONO(30)
    lines = lean.strip("\n").split("\n")
    wmax = max(f.getlength(l) for l in lines)
    code(d, (W - wmax) / 2, 560 if len(math) < 2 else 620, lean, 30, name)
    if extra: centred(d, 870, extra, SERIF_I(34), GREY)
    for i, l in enumerate(LEGEND): centred(d, 955 + i * 48, l, MATH(30), GREY)
    im.save(f"{OUT}/{fname}.png")


# title
im = Image.new("RGB", (W, H), BG); d = ImageDraw.Draw(im)
centred(d, 400, "SearchLib", SERIF(150))
centred(d, 600, "a verified search bar, in Lean 4", SERIF_I(54), GREY)
im.save(f"{OUT}/0-title.png")

# lattice: the figure from docs/fig, on a card
im = Image.new("RGB", (W, H), BG)
lat = Image.open(os.path.join(os.path.dirname(OUT), "..", "docs", "fig", "2-lattice.png")).convert("RGB")
s = min((W - 160) / lat.width, (H - 120) / lat.height)
lat = lat.resize((int(lat.width * s), int(lat.height * s)), Image.LANCZOS)
im.paste(lat, ((W - lat.width) // 2, (H - lat.height) // 2))
im.save(f"{OUT}/1-lattice.png")

card("2-antitone", "Matcher.antitone",
     ["q ⊑ q′   ⟹   ⟦q′⟧ ⊆ ⟦q⟧", "⟦ε⟧ = every item,    results k ε = first k of the index"],
     "antitone : ∀ {q q' x}, Refines q q' → hits q' x = true → hits q x = true",
     "the index is kept in frecency order, so the first k are the recents")

card("3-no-vanishing", "step_no_vanishing",
     ["|screen| ≤ k,   x ∈ screen,   x ∈ ⟦q′⟧   ⟹   x ∈ step(screen, q′)"],
     """theorem step_no_vanishing (hk : screen.length ≤ k) {x : α} (hx : x ∈ screen)
    (hm : m.hits q' x = true) : x ∈ step m rank index k screen q'""")

card("4-late-results", "step_late_results",
     ["|screen| ≤ k,   screen ⊆ ⟦q′⟧   ⟹   screen  ≼  step(screen, q′)"],
     """theorem step_late_results (hk : screen.length ≤ k)
    (hall : ∀ x ∈ screen, m.hits q' x = true) :
    screen <+: step m rank index k screen q'""",
     "same query, any index, any ranker")

card("5-head", "step_head",
     ["|screen| ≤ k,   screen = x :: rest,   x ∈ ⟦q′⟧", "⟹   head (step(screen, q′)) = x"],
     """theorem step_head (hk : screen.length ≤ k) {x : α} {rest : List α}
    (hs : screen = x :: rest) (hm : m.hits q' x = true) :
    (step m rank index k screen q').head? = some x""")

card("6-stable", "step_stable",
     ["|screen| ≤ k   ⟹   screen ↾ ⟦q′⟧   ≼   step(screen, q′)"],
     """theorem step_stable (hk : screen.length ≤ k) :
    screen.filter (m.hits q') <+: step m rank index k screen q'""",
     "any edit, any index, any ranker")
print("ok")

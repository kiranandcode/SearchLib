"""Build the example segments (demo + real post) and the theorem segments
(SearchLib's run beside the theorem, rows lighting up as the run makes them
true). Needs still/aN.png and still/aN-marked.png from cut.sh, and
theorem/*.png from theorem.py. Writes seg/aN.mp4 and seg/tN.mp4."""
import os, subprocess
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE)
POSTS = os.path.join(HERE, "..", "..", "stable-search", "complaints")
FONT = "/System/Library/Fonts/SFNS.ttf"
CROP = "crop=2940:1654:0:180,scale=1920:1080,fps=30"
HOLD = 2.0

# name, start, error time, end, caption, post, theorem stage times, SearchLib panel x
SCENES = [
    ("1", 0.6, 5.0, 7.4, "1.  On screen, still matches, dropped",
     ["crop-markus-tweet.png"], [0.8, 2.0, 3.9, 4.4, 5.4], 990),
    ("2", 7.45, 13.2, 15.65, "2.  A late result takes the top spot just before Enter",
     ["crop-x-julianschiavo.png"], [2.3, 2.6, 5.0, 5.8], 990),
    ("3", 15.7, 22.8, 23.35, "3.  Top recent still matches, loses the top spot",
     ["crop-x-josephgentle.png", "crop-x-urzaz.png"], [0.8, 1.6, 3.6, 4.1, 5.2], 990),
    ("4", 23.4, 27.5, 29.7, "4.  Windows · on screen, still matches, dropped",
     [], [0.8, 1.7, 3.4, 3.9, 4.8], 1062),
    ("5", 29.75, 37.3, 37.6, "4.  Windows · a late result takes the top spot just before Enter",
     ["crop-x-nickmepp.png"], [2.8, 3.1, 5.0, 5.8], 1062),
]


def ff(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *args], check=True)


def text(s, size, colour, x, y):
    return f"drawtext=fontfile={FONT}:text='{s}':fontsize={size}:fontcolor={colour}:x={x}:y={y}"


def example(n, t0, terr, cap, posts):
    """Demo up to the error, then the marked frame held, with the posts beside it."""
    play = terr - t0
    D = play + 3.5
    g = (f"[0:v]{CROP},trim=duration={play},setpts=PTS-STARTPTS[p];"
         f"[1:v]fps=30,trim=duration=3.5,setpts=PTS-STARTPTS[h];"
         f"[p][h]concat=n=2:v=1[d];"
         f"color=black:s=1920x1080:r=30:d={D}[bg];")
    inputs = []
    if posts:
        g += "[d]scale=1300:-2[ds];[bg][ds]overlay=30:150[v0];"
        hs = [540 * Image.open(os.path.join(POSTS, q)).height / 600 for q in posts]
        y = (1080 - sum(hs) - 24 * (len(posts) - 1)) / 2
        for i, (q, h) in enumerate(zip(posts, hs)):
            inputs += ["-loop", "1", "-i", os.path.join(POSTS, q)]
            g += f"[{i + 2}:v]scale=540:-1[tw{i}];[v{i}][tw{i}]overlay=1355:{int(y)}[v{i + 1}];"
            y += h + 24
        last, cx, cy = f"v{len(posts)}", "(1300-text_w)/2+30", 930
    else:
        g += "[d]scale=1600:-2[ds];[bg][ds]overlay=160:30[v0];"
        last, cx, cy = "v0", "(w-text_w)/2", 970
    g += (f"[{last}]{text(cap, 40, 'white', cx, cy)},"
          f"fade=in:0:9,fade=out:st={D - 0.3}:d=0.3,format=yuv420p")
    ff("-ss", str(t0), "-t", str(play + 0.2), "-i", "live.mov",
       "-loop", "1", "-t", "3.5", "-i", f"still/a{n}-marked.png", *inputs,
       "-filter_complex", g, "-t", str(D), "-an", "-c:v", "libx264", "-crf", "18", f"seg/a{n}.mp4")


def theorem(n, t0, t1, cap, times, px):
    D = t1 - t0 + HOLD
    stages = [0.0] + times
    inputs = ["-ss", str(t0), "-t", str(t1 - t0), "-i", "live.mov"]
    for i in range(len(stages)):
        inputs += ["-loop", "1", "-t", str(D), "-i", f"theorem/t{n}-{i}.png"]
    g = (f"[0:v]{CROP},crop=840:680:{px}:0,tpad=stop_mode=clone:stop_duration={HOLD}[c];"
         f"color=white:s=1920x1080:r=30:d={D}[bg];[bg][c]overlay=40:200[v0];")
    for i, a in enumerate(stages):
        b = stages[i + 1] if i + 1 < len(stages) else D + 1
        g += f"[v{i}][{i + 1}:v]overlay=0:0:enable='between(t,{a},{b})'[v{i + 1}];"
    g += (f"[v{len(stages)}]{text(cap, 40, '0x1f2328', '(w-text_w)/2', 1010)},"
          f"fade=in:0:9,fade=out:st={D - 0.3}:d=0.3,format=yuv420p")
    ff(*inputs, "-filter_complex", g, "-t", str(D), "-an", "-c:v", "libx264", "-crf", "18", f"seg/t{n}.mp4")


for n, t0, terr, t1, cap, post, times, px in SCENES:
    example(n, t0, terr, cap, post)
    theorem(n, t0, t1, cap, times, px)
    print("built", n)

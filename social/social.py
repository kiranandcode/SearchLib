"""Vertical (1080x1920) social cut from Kiran's two talking-head recordings
plus the demo segments in ../video/seg. Face at the bottom, footage on top,
burned captions from word-level whisper transcripts (w1.json, w2.json:
whisper-cli -ml 1 -sow -oj on r1.wav / r2.wav).

python3 social.py  ->  searchlib-social.mp4
"""
import glob, json, os, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE)
SEG = os.path.join(HERE, "..", "video", "seg")
POSTS = os.path.join(HERE, "..", "..", "stable-search", "complaints")
REC = {1: glob.glob(os.path.expanduser("~/Desktop/Movie*10.02*.mov"))[0],
       2: glob.glob(os.path.expanduser("~/Desktop/Movie*10.07*.mov"))[0]}
FACE_X = {1: 760, 2: 810}          # face centre in the 1620x1080 recordings
FONT = "/System/Library/Fonts/SFNS.ttf"
os.makedirs("parts", exist_ok=True)

# (recording, [(from, to), ...], content). Ranges are joined (jump cuts) to drop
# fumbles. content: None = full-screen face;
# ("demo", seg, [posts], label, crop) / ("theorem", seg) / ("card", seg, crop)
DEMO = "1300:731:30:150"           # demo region of a segment with a post beside it
DEMO_WIDE = "1600:900:160:30"      # ... and of one without
CUT = [
    (1, [(0.0, 4.6)], None),
    (1, [(4.8, 12.9)], ("demo", "a1", ["crop-markus-tweet.png"], "1.  On screen, still matches, dropped", DEMO)),
    (1, [(13.1, 20.75)], ("demo", "a2", ["crop-x-julianschiavo.png"], "2.  A late result takes the top spot", DEMO)),
    (1, [(21.5, 33.8)], ("demo", "a3", ["crop-x-josephgentle.png"], "3.  Top recent still matches, loses the top spot", DEMO)),
    (1, [(34.1, 40.85)], ("demo", "a4", [], "4.  Windows · on screen, still matches, dropped", DEMO_WIDE)),
    (1, [(41.68, 47.6)], ("demo", "a5", ["crop-x-nickmepp.png"], "4.  Windows · a late result takes the top spot", DEMO)),
    (1, [(48.5, 56.0)], None),
    (2, [(3.2, 13.65)], ("card", "02", "1360:940:240:70")),
    (2, [(24.3, 28.3), (31.75, 42.4)], ("theorem", "t1")),
    (2, [(50.85, 65.6)], ("theorem", "t2")),
    (2, [(69.25, 71.45), (74.55, 86.8)], ("theorem", "t3")),
    (2, [(126.1, 130.85), (131.97, 136.2), (136.5, 137.0), (138.25, 151.2)], ("card", "12", "1760:960:80:80")),
    (2, [(152.3, 154.0)], None),
]


def dur(f):
    return float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                          "-of", "csv=p=0", f]).decode())


def run(args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *args], check=True)


def text(s, size, colour, x, y):
    return f"drawtext=fontfile={FONT}:text='{s}':fontsize={size}:fontcolor={colour}:x={x}:y={y}"


def part(i, rec, ranges, content):
    N = sum(b - a for a, b in ranges)
    x = FACE_X[rec]
    s0 = ranges[0][0]
    ins = ["-ss", str(s0), "-t", str(ranges[-1][1] - s0), "-i", REC[rec]]
    # face + voice: the kept ranges, joined; 30 ms audio fades hide the joins
    g = ""
    for j, (a, b) in enumerate(ranges):
        a, b = a - s0, b - s0
        g += (f"[0:v]trim=start={a}:end={b},setpts=PTS-STARTPTS[fv{j}];"
              f"[0:a]atrim=start={a}:end={b},asetpts=PTS-STARTPTS,"
              f"afade=in:d=0.03,afade=out:st={b - a - 0.03:.3f}:d=0.03[fa{j}];")
    g += "".join(f"[fv{j}][fa{j}]" for j in range(len(ranges)))
    g += f"concat=n={len(ranges)}:v=1:a=1[raw][aout];"
    if content is None:
        g += f"[raw]crop=608:1080:{x - 304}:0,scale=1080:1920,setsar=1[v]"
    else:
        kind, seg = content[0], content[1]
        f = os.path.join(SEG, seg + ".mp4")
        D = dur(f)
        k = N / (D - 0.6)  # stretch the footage, minus its 0.3 s fades, to what she says over it
        ins += ["-i", f]
        bg = "black" if kind == "demo" else "white"
        g += (f"color={bg}:s=1080x1920:r=30:d={N}[bg];"
              f"[raw]crop=1389:1080:{x - 694}:0,scale=1080:840,setsar=1[face];")
        st = f"trim=start=0.3:end={D - 0.3},setpts=(PTS-STARTPTS)*{k:.4f},tpad=stop_mode=clone:stop_duration=5"
        if kind == "demo":
            posts, label, crop = content[2], content[3], content[4]
            top = 100 if posts else 300
            g += (f"[1:v]crop={crop},{st},scale=1080:-2[c];[bg][c]overlay=0:{top}[v0];"
                  f"[v0]{text(label, 44, 'white', '(w-text_w)/2', 30 if posts else 200)}[v0t];")
            last = "v0t"
            for j, p in enumerate(posts):
                ins += ["-loop", "1", "-i", os.path.join(POSTS, p)]
                g += (f"[{j + 2}:v]scale=760:350:force_original_aspect_ratio=decrease[p{j}];"
                      f"[{last}][p{j}]overlay=(W-w)/2:{100 + 607 + 18}[v{j + 1}];")
                last = f"v{j + 1}"
        elif kind == "theorem":
            g += f"[1:v]crop=970:960:930:50,{st},scale=1080:-2[c];[bg][c]overlay=0:0[v0];"
            last = "v0"
        else:  # card
            g += f"[1:v]crop={content[2]},{st},scale=1080:-2[c];[bg][c]overlay=0:(1080-h)/2[v0];"
            last = "v0"
        g += f"[{last}][face]overlay=0:1080,setsar=1[v]"
    run([*ins, "-filter_complex", g, "-map", "[v]", "-map", "[aout]", "-t", str(N), "-r", "30",
         "-c:v", "libx264", "-crf", "19", "-preset", "medium", "-pix_fmt", "yuv420p",
         "-c:a", "aac", "-ar", "48000", "-b:a", "160k", f"parts/{i:02d}.mp4"])


# Whisper's words, with her terms spelled as on screen.
JOIN = [(["step", "no", "vanishing"], "step_no_vanishing"), (["step", "late", "results"], "step_late_results"),
        (["step", "head"], "step_head")]
WORD = {"lean.": "Lean.", "research": "search", "if": "if"}
LAG = 0.25  # whisper word times run ~0.2-0.4 s early


# Where whisper's word times are off by more than LAG (checked against the
# loudness): (recording, whisper start) -> corrected (start, end), or None to drop.
OVERRIDE = {(2, 131.80): None, (2, 131.58): None, (2, 71.09): None, (2, 137.05): (138.30, 138.85)}


def words(rec):
    out = []
    for s in json.load(open(f"w{rec}.json"))["transcription"]:
        t = s["text"].strip()
        f0 = round(s["offsets"]["from"] / 1000, 2)
        if (rec, f0) in OVERRIDE:
            o = OVERRIDE[(rec, f0)]
            if o: out.append([o[0], o[1], t])
            continue
        if t: out.append([f0 + LAG, s["offsets"]["to"] / 1000 + LAG, t])
    i, res = 0, []
    while i < len(out):
        for seq, rep in JOIN:
            n = len(seq)
            got = [w[2].lower().strip(",.") for w in out[i:i + n]]
            if got == seq:
                tail = out[i + n - 1][2][len(seq[-1]):]
                res.append([out[i][0], out[i + n - 1][1], rep + tail]); i += n; break
        else:
            w = out[i]; w[2] = WORD.get(w[2], w[2]); res.append(w); i += 1
    return res


def ts(t):
    h, t = divmod(max(t, 0), 3600); m, s = divmod(t, 60)
    return f"{int(h)}:{int(m):02d}:{s:05.2f}"


def loudness(rec, step=0.025):
    import wave, struct, math
    w = wave.open(f"r{rec}.wav"); sr = w.getframerate(); n = int(sr * step); out = []
    while True:
        b = w.readframes(n)
        if len(b) < 2 * n: break
        d = struct.unpack("<%dh" % n, b)
        out.append(20 * math.log10(math.sqrt(sum(x * x for x in d) / n) / 32768 + 1e-9))
    return out, step


def onset(L, t, a, b):
    """First moment of speech near t, inside the kept range [a, b)."""
    lev, step = L
    i = int(max(a, t - 0.15) / step)
    while i * step < min(b, t + 0.9) and i < len(lev):
        if lev[i] > -30: return i * step
        i += 1
    return t


def captions():
    W = {r: words(r) for r in (1, 2)}
    L = {r: loudness(r) for r in (1, 2)}
    lines, t0 = [], 0.0
    for rec, ranges, _ in CUT:
        for r, (a, b) in enumerate(ranges):
            cur, first = [], r == 0
            for f, e, w in W[rec]:
                if not (e >= a + 0.02 and f < b - 0.05): continue
                f = onset(L[rec], f, a, b)
                f2, e2 = t0 + max(f, a) - a, t0 + min(max(e, f + 0.1), b) - a
                if first: w, first = (w if "_" in w else w[0].upper() + w[1:]), False
                cur.append((f2, e2, w))
                txt = " ".join(c[2] for c in cur)
                if len(txt) > 26 or w[-1] in ",.?!":
                    lines.append(cur); cur = []
            if cur: lines.append(cur)
            t0 += b - a
    head = """[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Cap,Helvetica Neue,66,&H00FFFFFF,&H00FFFFFF,&H00000000,&H64000000,1,0,0,0,100,100,0,0,1,5,2,2,70,70,170,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
    merged = []
    for ln in lines:   # a line shown for under 0.6 s joins the next one
        if merged and merged[-1][-1][1] - merged[-1][0][0] < 0.6 and merged[-1][-1][2][-1] not in ".?!" and \
                len(" ".join(w for _, _, w in merged[-1] + ln)) <= 34 and ln[0][0] - merged[-1][-1][1] < 0.3:
            merged[-1] = merged[-1] + ln
        else:
            merged.append(ln)
    lines = merged
    with open("captions.ass", "w") as fh:
        fh.write(head)
        for k, ln in enumerate(lines):
            a = ln[0][0]
            b = ln[-1][1] + 0.15
            if k + 1 < len(lines): b = min(b, lines[k + 1][0][0])
            t = " ".join(w for _, _, w in ln)
            fh.write(f"Dialogue: 0,{ts(a)},{ts(b)},Cap,,0,0,0,,{t}\n")


if __name__ == "__main__":
    import sys
    if "--captions" in sys.argv:
        captions(); sys.exit()
    for i, (rec, ranges, c) in enumerate(CUT):
        part(i, rec, ranges, c)
        print("part", i, flush=True)
    with open("parts/list.txt", "w") as fh:
        fh.writelines(f"file {i:02d}.mp4\n" for i in range(len(CUT)))
    run(["-f", "concat", "-safe", "0", "-i", "parts/list.txt", "-c", "copy", "parts/joined.mp4"])
    captions()
    run(["-i", "parts/joined.mp4", "-vf", "ass=captions.ass,tpad=stop_mode=clone:stop_duration=0.6",
         "-af", "loudnorm=I=-14:TP=-1.5:LRA=11,apad=pad_dur=0.6",
         "-c:v", "libx264", "-crf", "19", "-preset", "medium", "-pix_fmt", "yuv420p",
         "-c:a", "aac", "-ar", "48000", "-b:a", "160k", "-movflags", "+faststart", "searchlib-social.mp4"])
    print("done", dur("searchlib-social.mp4"))

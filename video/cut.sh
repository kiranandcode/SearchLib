#!/bin/zsh
# Build the demo video from live.mov (the recording) and the cards.
# Order: the four problems, each beside a real post, with the error marked;
# the lattice and antitone cards; each problem again as SearchLib's run beside
# the theorem that rules it out; step_stable to close.
set -e
cd "${0:A:h}"
mkdir -p seg still
python3 cards.py
# Freeze each scene at its error (scene starts come from screen changes in live.mov).
freeze() {  # time name scene
  ffmpeg -v error -y -ss $1 -i live.mov -frames:v 1 -vf "crop=2940:1654:0:180,scale=1920:1080" still/$2.png
  python3 annotate.py still/$2.png still/$2-marked.png $3
}
freeze 5.0  a1 vanish
freeze 13.2 a2 late
freeze 22.8 a3 pinned
freeze 27.5 a4 win-vanish
freeze 37.3 a5 win-late
python3 theorem.py
python3 segments.py || exit 1
card() {  # png seconds name
  ffmpeg -v error -y -loop 1 -t $2 -i cards/$1.png -vf "fps=30,fade=in:0:9,fade=out:st=$(echo "$2-0.3"|bc):d=0.3,format=yuv420p" -c:v libx264 -crf 18 seg/$3.mp4
}
card 1-lattice 7 02
card 2-antitone 6 03
card 6-stable 5.5 12
for s in a1 a2 a3 a4 a5 02 03 t1 t2 t3 t4 t5 12; do echo "file seg/$s.mp4"; done > list.txt
ffmpeg -v error -y -f concat -safe 0 -i list.txt -c copy searchlib-demo.mp4

#!/bin/zsh
# Re-cut the demo. Scene starts come from the recording itself (screen changes).
# Order: the four problems with the error marked, the lattice, then each
# problem again at speed followed by the theorem that rules it out.
set -e
cd "${0:A:h}"
mkdir -p seg still
VF="crop=2940:1654:0:180,scale=1920:1080,fps=30"
cap() { echo "drawtext=fontfile=/System/Library/Fonts/SFNS.ttf:text='$1':fontsize=46:fontcolor=white:x=(w-text_w)/2:y=850" }
clip() {  # from to name caption
  ffmpeg -v error -y -ss $1 -to $2 -i live.mov -vf "$VF,$(cap $4),fade=in:0:9,fade=out:st=$(echo "$2-$1-0.3"|bc):d=0.3,format=yuv420p" -an -c:v libx264 -crf 18 seg/$3.mp4
}
# Part 1: play up to the error, then hold the frame with the error marked.
marked() {  # from errorAt name caption scene
  ffmpeg -v error -y -ss $1 -to $2 -i live.mov -vf "$VF,$(cap $4),fade=in:0:9,format=yuv420p" -an -c:v libx264 -crf 18 still/$3-play.mp4
  ffmpeg -v error -y -ss $2 -i live.mov -frames:v 1 -vf "crop=2940:1654:0:180,scale=1920:1080,$(cap $4)" still/$3.png
  python3 annotate.py still/$3.png still/$3-marked.png $5
  ffmpeg -v error -y -loop 1 -t 3.5 -i still/$3-marked.png -vf "fps=30,fade=in:0:6,fade=out:st=3.2:d=0.3,format=yuv420p" -c:v libx264 -crf 18 still/$3-hold.mp4
  printf "file $3-play.mp4\nfile $3-hold.mp4\n" > still/$3.txt
  ffmpeg -v error -y -f concat -safe 0 -i still/$3.txt -c copy seg/$3.mp4
}
marked 0.6   5.0  a1 "1.  On screen, still matches, dropped" vanish
marked 7.45  13.2 a2 "2.  A late result takes the top spot just before Enter" late
marked 15.7  22.8 a3 "3.  Top recent still matches, loses first place" pinned
marked 23.4  27.5 a4 "4.  Windows · on screen, still matches, dropped" win-vanish
marked 29.75 37.3 a5 "4.  Windows · a late result takes the top spot" win-late
# Part 3: the same pairs at speed.
clip 0.6 7.4 04 "1.  On screen, still matches, dropped"
clip 7.45 15.65 06 "2.  A late result takes the top spot just before Enter"
clip 15.7 23.35 08 "3.  Top recent still matches, loses first place"
clip 23.4 29.7 10 "4.  Windows · on screen, still matches, dropped"
clip 29.75 37.6 11 "4.  Windows · a late result takes the top spot"
# Cards (02 lattice, 03 antitone, 05/07/09/12 theorems) are made from cards/ by cards.py + card().
for s in a1 a2 a3 a4 a5 02 03 04 05 06 07 08 09 10 11 12; do echo "file seg/$s.mp4"; done > list.txt
ffmpeg -v error -y -f concat -safe 0 -i list.txt -c copy searchlib-demo.mp4

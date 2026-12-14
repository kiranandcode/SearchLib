#!/bin/zsh
# Scene starts come from the recording itself (screen changes), not the app log.
# Re-cut the five demo scenes with their captions and join the video.
set -e
cd "${0:A:h}"
clip() {
  ffmpeg -v error -y -ss $1 -to $2 -i live.mov -vf "crop=2940:1654:0:180,scale=1920:1080,fps=30,drawtext=fontfile=/System/Library/Fonts/SFNS.ttf:text='$4':fontsize=46:fontcolor=white:x=(w-text_w)/2:y=850,fade=in:0:9,fade=out:st=$(echo "$2-$1-0.3"|bc):d=0.3,format=yuv420p" -an -c:v libx264 -crf 18 seg/$3.mp4
}
clip 0.6 7.4 04 "1.  On screen, still matches, dropped"
clip 7.45 15.65 06 "2.  A late result takes the top spot just before Enter"
clip 15.7 23.35 08 "3.  Top recent still matches, loses first place"
clip 23.4 29.7 10 "4.  Windows · on screen, still matches, dropped"
clip 29.75 37.6 11 "5.  Windows · a late result takes the top spot just before Enter"
ffmpeg -v error -y -f concat -safe 0 -i list.txt -c copy searchlib-demo.mp4

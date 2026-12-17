#!/bin/sh
set -eu

output_dir=${1:?Provide a fixture output directory}
ffmpeg=${FRAMEFLOW_FFMPEG:-ffmpeg}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
mkdir -p "$output_dir"

"$ffmpeg" -hide_banner -loglevel error -y -threads 2 \
    -f lavfi -i 'testsrc2=size=1920x1080:rate=30' \
    -f lavfi -i 'sine=frequency=440:sample_rate=48000' \
    -t 8 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 30 -threads:v 2 \
    -c:a aac -movflags +faststart "$output_dir/Video.mp4"

"$ffmpeg" -hide_banner -loglevel error -y -stream_loop 4 -i "$output_dir/Video.mp4" \
    -c copy -movflags +faststart "$output_dir/Extended.mp4"

cat > "$output_dir/Dialogue.srt" <<'SUBTITLE'
1
00:00:00,000 --> 00:00:03,900
Frameflow subtitle test
SUBTITLE

"$ffmpeg" -hide_banner -loglevel error -y -threads 2 \
    -f lavfi -i 'testsrc2=size=640x360:rate=24' \
    -f lavfi -i 'sine=frequency=440:sample_rate=48000' \
    -f lavfi -i 'sine=frequency=660:sample_rate=48000' \
    -i "$output_dir/Dialogue.srt" -t 4 \
    -map 0:v -map 1:a -map 2:a -map 3:s \
    -c:v mpeg4 -threads:v 2 -c:a aac -c:s srt \
    -metadata:s:a:0 title=Primary -metadata:s:a:1 title=Alternate \
    -metadata:s:s:0 title=Dialogue "$output_dir/Tracks.mkv"

"$ffmpeg" -hide_banner -loglevel error -y \
    -f lavfi -i 'sine=frequency=440:sample_rate=48000' -t 2 "$output_dir/Audio.wav"
printf 'Invalid media fixture\n' > "$output_dir/Invalid.mp4"

"$ffmpeg" -hide_banner -loglevel error -y \
    -f lavfi -i 'aevalsrc=0.18*(sin(2*PI*261.63*t)+0.7*sin(2*PI*329.63*t)+0.5*sin(2*PI*392*t))*(0.6+0.35*sin(2*PI*0.8*t)):s=48000:d=2.5' \
    -c:a pcm_s16le "$output_dir/StudioMusic.wav"

if ! /usr/bin/say -v Fred -o "$output_dir/StudioSpeech.aiff" \
    'Frameflow checks speech dynamics. Quiet words and strong vowels share this short recording.'; then
    echo 'The optional local speech fixture is unavailable.'
fi

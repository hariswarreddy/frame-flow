#!/bin/sh
set -eu

output_dir=${1:?Provide a fixture output directory}
ffmpeg=${FRAMEFLOW_FFMPEG:-ffmpeg}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
mkdir -p "$output_dir"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM

/usr/bin/python3 - "$work_dir" <<'PY'
import math
import pathlib
import sys

directory = pathlib.Path(sys.argv[1])

def landscape(filename, width, height, horizon, sun_x):
    pixels = bytearray()
    for row in range(height):
        y = row / height
        for column in range(width):
            x = column / width
            glow = max(0, 1 - math.hypot((x - sun_x) * 1.2, (y - 0.40) * 0.75) * 2.1)
            color = (int(21 + glow * 123), int(28 + glow * 57), int(42 + glow * 18))
            if math.hypot((x - sun_x) * width / height, y - 0.39) < 0.128:
                color = (224, 157, 97)
            for index in range(4):
                offset = horizon + index * 0.085
                hill = math.sin(x * (7 + index) + index * 0.84) * (0.041 + index * 0.006)
                hill += math.sin(x * (19 + index * 3) + index) * 0.013
                if y > offset + hill:
                    color = ((110, 67, 64), (77, 49, 58), (48, 37, 51), (27, 29, 43))[index]
            grain = (column * 73 + row * 111 + (column * row) % 17) % 7 - 3
            pixels.extend(max(0, min(255, channel + grain)) for channel in color)
    with (directory / filename).open("wb") as image:
        image.write(f"P6\n{width} {height}\n255\n".encode())
        image.write(pixels)

landscape("film.ppm", 1280, 720, 0.51, 0.67)
landscape("cover.ppm", 540, 540, 0.55, 0.47)
PY

"$ffmpeg" -hide_banner -loglevel error -y -i "$work_dir/film.ppm" \
    -vf "zoompan=z='1+on*0.0001':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1050:s=1280x720:fps=30" \
    -c:v libx264 -threads:v 2 -preset ultrafast -pix_fmt yuv420p -movflags +faststart \
    "$output_dir/After Dusk.mp4"

"$ffmpeg" -hide_banner -loglevel error -y -i "$work_dir/cover.ppm" \
    -frames:v 1 "$work_dir/cover.jpg"

"$ffmpeg" -hide_banner -loglevel error -y -f lavfi -i 'anullsrc=r=44100:cl=stereo' \
    -i "$work_dir/cover.jpg" -map 0:a -map 1:v -t 35 -c:a libmp3lame -c:v copy \
    -id3v2_version 3 -metadata title='Golden Hour' -metadata artist='Frameflow Studio' \
    -metadata album='After Dusk' -metadata:s:v title='Album cover' -metadata:s:v comment='Cover (front)' \
    "$output_dir/Golden Hour.mp3"

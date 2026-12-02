#!/bin/sh
# Reproducible replacements for the upstream workspace-only docs fixtures.
# FFmpeg's independent decoder supplies the gapless, signed 16-bit reference.
set -eu
cd "$(dirname "$0")"

generate() {
    name=$1
    rate=$2
    bitrate=$3
    signal=$4
    ffmpeg -v error -y -f lavfi -i "aevalsrc=${signal}:s=${rate}:d=0.8" \
        -map_metadata -1 -fflags +bitexact -flags:a +bitexact \
        -c:a libmp3lame -b:a "$bitrate" -write_xing 1 -id3v2_version 0 "$name.mp3"
    ffmpeg -v error -y -i "$name.mp3" -map_metadata -1 -fflags +bitexact \
        -c:a pcm_s16le "$name.wav"
}

left='0.24*sin(2*PI*(215*t+170*t*t))+0.12*sin(2*PI*1021*t)'
right='0.31*sin(2*PI*(307*t+215*t*t))+0.1*sin(2*PI*1207*t)'
generate mpeg2-22050-64kbps 22050 64k "$left|$right"
generate mpeg25-11025-32kbps 11025 32k "$left"

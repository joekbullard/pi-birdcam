#!/bin/sh
# Camera -> YouTube. rpicam-vid does the H.264 encode in hardware; ffmpeg only
# wraps it in FLV (no re-encode) and adds a silent audio track, which YouTube
# expects. Runs forever; systemd restarts it if the camera or network drops.
set -eu

URL_FILE=${BIRDCAM_RTMP_URL_FILE:-/var/lib/birdcam/rtmp-url}
# 1080p is the hardware encoder's limit. The camera's 2304x1296 mode keeps the
# full wide field of view and the ISP scales it down. 1536x864 (the camera's
# own binned mode, no scaling) uses less memory if 1080p is too much.
WIDTH=${BIRDCAM_WIDTH:-1920}
HEIGHT=${BIRDCAM_HEIGHT:-1080}
FPS=${BIRDCAM_FPS:-25}
BITRATE=${BIRDCAM_BITRATE:-4500000}

# The scheduler writes the ingest URL once it has found/created the stream.
while [ ! -s "$URL_FILE" ]; do
  echo "waiting for $URL_FILE"; sleep 10
done
URL=$(cat "$URL_FILE")

# --intra: keyframe every 2 s (YouTube wants <= 4 s).
# --denoise: sensible for a NoIR sensor under IR; tweak to taste. Colour
# balance comes from the NoIR tuning file, which libcamera picks itself.
rpicam-vid -t 0 -n --flush \
  --width "$WIDTH" --height "$HEIGHT" --framerate "$FPS" \
  --codec h264 --profile high --level 4.1 --inline \
  --intra $((FPS * 2)) --bitrate "$BITRATE" \
  --denoise cdn_fast \
  -o - |
# Raw H.264 from rpicam-vid carries no timestamps; stamp it with the wall
# clock or RTMP servers get unusable packets and drop the connection.
ffmpeg -hide_banner -loglevel warning -nostdin \
  -f lavfi -i anullsrc=channel_layout=mono:sample_rate=44100 \
  -thread_queue_size 1024 -use_wallclock_as_timestamps 1 \
  -f h264 -framerate "$FPS" -i - \
  -map 1:v -map 0:a -c:v copy -c:a aac -b:a 32k \
  -f flv "$URL"

#!/bin/sh
# Run on the Pi as root, from a directory holding birdcam.lua and deploy/*.
set -eu
cd "$(dirname "$0")"
apt-get install -y lua5.4 lua-socket lua-sec ca-certificates rpicam-apps ffmpeg
id birdcam >/dev/null 2>&1 || useradd --system --home /var/lib/birdcam --shell /usr/sbin/nologin birdcam
install -d /opt/birdcam /etc/birdcam
install -m 755 ../birdcam.lua birdcam-encoder.sh /opt/birdcam/
[ -e /etc/birdcam/config.json ] || install -m 644 config.example.json /etc/birdcam/config.json
install -m 644 birdcam.service birdcam-encoder.service /etc/systemd/system/
systemctl daemon-reload
echo "Next: put client-secret.json in /etc/birdcam (chmod 640, group birdcam), then
  systemd-run --pty -p User=birdcam -p StateDirectory=birdcam \\
    -E BIRDCAM_CONFIG=/etc/birdcam/config.json lua5.4 /opt/birdcam/birdcam.lua auth
  systemctl enable --now birdcam birdcam-encoder"

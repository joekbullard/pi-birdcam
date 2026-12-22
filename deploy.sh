#!/bin/sh
# Build birdcam.lua and update an installed Pi over SSH.
#
#   ./deploy.sh [ssh-host]      default: $BIRDCAM_HOST, else pi-zero-vpn
#
# Updates /opt/birdcam and the systemd units; never touches /etc/birdcam
# (config, client secret) or /var/lib/birdcam (token). Only changed files are
# installed. The scheduler is restarted if it changed (safe: it picks up the
# broadcast that's already live). The encoder is restarted only if its script
# or unit changed, because that drops the video for a few seconds.
#
# First install on a new Pi: see README (deploy/install.sh).
set -eu
cd "$(dirname "$0")"
HOST=${1:-${BIRDCAM_HOST:-pi-zero-vpn}}
STAGE=birdcam-deploy # staging folder in the Pi user's home

# Build and run the offline tests.
#
# Nix can't open this SHA-256 git repo, and `nix develop path:.` would copy
# the whole folder -- client-secret.json included -- into the world-readable
# Nix store. So hand Nix a temporary folder holding only the flake, and build
# here in the project folder.
# shellcheck disable=SC2016 # expanded by the inner sh, not here
build='./build.sh && { out=$(deps tests/scheduler-test.fnl 2>&1) || { echo "$out"; exit 1; }; }'
if command -v deps >/dev/null 2>&1; then
  sh -c "$build"
else
  flake=$(mktemp -d)
  trap 'rm -rf "$flake"' EXIT
  cp flake.nix flake.lock "$flake"/
  nix develop "path:$flake" -c sh -c "$build"
fi
echo "tests passed"

echo "deploying to $HOST"
# shellcheck disable=SC2029 # STAGE is meant to expand locally
ssh "$HOST" "mkdir -p $STAGE"
scp -q build/birdcam.lua \
  deploy/birdcam-encoder.sh deploy/ir-light.sh \
  deploy/birdcam.service deploy/birdcam-encoder.service \
  "$HOST:$STAGE/"

# shellcheck disable=SC2029
ssh "$HOST" "STAGE=$STAGE sh -s" <<'EOF'
set -eu
cd ~/"$STAGE"
restart_sched=0 restart_enc=0 reload=0

# install SRC DEST-DIR MODE if SRC differs from DEST-DIR/SRC; true if installed
update() {
  if cmp -s "$1" "$2/$1"; then return 1; fi
  sudo install -m "$3" "$1" "$2/"
  echo "updated $2/$1"
}

if update birdcam.lua /opt/birdcam 755; then restart_sched=1; fi
if update birdcam-encoder.sh /opt/birdcam 755; then restart_enc=1; fi
update ir-light.sh /opt/birdcam 755 || true  # used at encoder start/stop
if update birdcam.service /etc/systemd/system 644; then reload=1 restart_sched=1; fi
if update birdcam-encoder.service /etc/systemd/system 644; then reload=1 restart_enc=1; fi

if [ "$reload" = 1 ]; then sudo systemctl daemon-reload; fi
if [ "$restart_sched" = 1 ]; then sudo systemctl restart birdcam; echo "restarted birdcam"; fi
if [ "$restart_enc" = 1 ]; then sudo systemctl restart birdcam-encoder; echo "restarted birdcam-encoder"; fi
if [ "$restart_sched$restart_enc" = 00 ]; then echo "nothing changed"; exit 0; fi

sleep 20
systemctl is-active birdcam birdcam-encoder
sudo -u birdcam BIRDCAM_CONFIG=/etc/birdcam/config.json \
  lua5.4 /opt/birdcam/birdcam.lua status
EOF

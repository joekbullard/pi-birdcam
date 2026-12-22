# pi-birdcam

A bird box camera (Pi Zero 2 W, NoIR camera, IR light, PoE) that streams to
YouTube around the clock and splits the stream into broadcasts of just under
12 hours, so YouTube keeps an archive of every one. (YouTube doesn't archive
live streams longer than 12 hours.)

## How it works

Two systemd services:

- **birdcam-encoder**: `rpicam-vid` (hardware H.264) → `ffmpeg` (no
  re-encode, adds a silent audio track) → one reusable YouTube stream key.
  It runs all the time.
- **birdcam** (`birdcam.lua run`): uses the YouTube Data API to keep one live
  broadcast bound to that stream key. When the broadcast reaches `chunk_hours`
  (default 11.9), it ends that broadcast, creates the next one, binds it and
  makes it live. The video drops for a few seconds while that happens.

All state is on YouTube, so a restart or power cut picks up the broadcast
that was already running. If the encoder is down, the scheduler waits for it.

## One-time Google setup

1. Make sure live streaming is enabled on the channel
   (YouTube Studio → Go live). It can take 24 h the first time.
2. Google Cloud console: create a project and enable **YouTube Data API v3**.
3. OAuth consent screen: add the `.../auth/youtube` scope, then **publish the
   app ("In production")**. While the app is in *Testing*, refresh tokens
   expire after 7 days and the camera would stop every week. You don't need
   Google's verification for your own account; you'll just click past an
   "unverified app" warning once.
4. Credentials → OAuth client ID → type **TVs and Limited Input devices**.
   Download the JSON as `client-secret.json`.

## Build (on the laptop)

```sh
./build.sh                      # -> build/birdcam.lua
deps tests/scheduler-test.fnl   # offline tests
deps tests/https-test.fnl       # needs network
```

## Install (on the Pi, Raspberry Pi OS Lite)

```sh
scp -r build/birdcam.lua deploy client-secret.json pi@birdcam:birdcam/
ssh pi@birdcam
cd birdcam && sudo deploy/install.sh
sudo install -m 640 -g birdcam client-secret.json /etc/birdcam/
sudoedit /etc/birdcam/config.json        # privacy, title, chunk_hours...

# authorize (prints a URL and code to enter on your phone)
sudo systemd-run --pty -p User=birdcam -p StateDirectory=birdcam \
  -E BIRDCAM_CONFIG=/etc/birdcam/config.json lua5.4 /opt/birdcam/birdcam.lua auth

sudo systemctl enable --now birdcam birdcam-encoder
journalctl -fu birdcam -u birdcam-encoder
```

`birdcam.lua status` shows the stream and the current broadcasts.

## Update (from the laptop)

```sh
./deploy.sh              # or ./deploy.sh <ssh-host>; default pi-zero-vpn
```

Builds, runs the offline tests, and installs only the files that changed into
`/opt/birdcam` and the systemd units. Config, client secret and token are left
alone. The scheduler restarts if it changed, which is safe: it picks up the
live broadcast. The encoder restarts only if its script or unit changed,
since that drops the video for a few seconds.

## Config (`/etc/birdcam/config.json`)

| key | default | |
|---|---|---|
| `privacy` | `public` | `public`, `unlisted` or `private` |
| `title` | `Bird box live %d %b %Y %H:%M` | `os.date` format, Pi local time |
| `description` | `Live from the bird box.` | |
| `chunk_hours` | `11.9` | keep below 12 |
| `stream_title` | `birdcam` | name of the reusable stream key |
| `client_secret_file` | `/etc/birdcam/client-secret.json` | |
| `state_dir` | `/var/lib/birdcam` | refresh token + ingest URL |
| `poll_seconds` | `60` | |

Resolution, frame rate and bitrate for the encoder are set with
`BIRDCAM_WIDTH/HEIGHT/FPS/BITRATE` in `birdcam-encoder.service`
(defaults are 1920×1080, 25 fps, 4.5 Mb/s; the upload link has to sustain
that bitrate). 1080p is the Pi's hardware encoder limit. On a Pi Zero 2 W memory
is the tight resource at 1080p; if it swaps heavily, use 1536×864.

## IR light

A LisiParoi IR ring (12 × 940 nm LEDs, 5 V, up to 600 mA) is dimmed with
hardware PWM on GPIO18. It switches from 3.3 V logic, so the control pin
connects straight to the Pi:

| LisiParoi | Pi |
|---|---|
| 5V | pin 2 or 4 |
| GND | pin 6 |
| control | pin 12 (GPIO18) |

Enable the PWM overlay once, then reboot:

```sh
echo 'dtoverlay=pwm,pin=18,func=2' | sudo tee -a /boot/firmware/config.txt
```

`birdcam-encoder.service` turns the light on (`ir-light.sh on`) before the
encoder starts and off when it stops. Set `BIRDCAM_IR_DUTY` (brightness, 0–100 %,
default 30) and `BIRDCAM_IR_PERIOD` (ns, default 40000 = 25 kHz) in the unit.
A high frequency avoids banding from the camera's rolling shutter. If the
brightness doesn't change smoothly with duty, the board's driver can't keep up:
try a longer period (200000–1000000 ns). To test by hand:
`sudo /opt/birdcam/ir-light.sh on 50`, then `... off`. If the light fails,
the encoder still starts.

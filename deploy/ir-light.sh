#!/bin/sh
# IR light (LisiParoi IR ring) on/off with brightness via hardware PWM.
#   ir-light.sh on [percent]   default: $BIRDCAM_IR_DUTY, else 30
#   ir-light.sh off
# Needs root (sysfs) and `dtoverlay=pwm,pin=18,func=2` in
# /boot/firmware/config.txt, with the board's control pin on GPIO18.
# Run from birdcam-encoder.service so the light is on only while streaming.
set -eu

CHIP=/sys/class/pwm/${BIRDCAM_IR_CHIP:-pwmchip0}
CH=${BIRDCAM_IR_CHANNEL:-0}
PERIOD=${BIRDCAM_IR_PERIOD:-40000}   # ns; 40000 = 25 kHz
PWM=$CHIP/pwm$CH

die() { echo "ir-light: $*" >&2; exit 1; }

[ -d "$CHIP" ] || die "$CHIP not found; is dtoverlay=pwm enabled in config.txt?"

if [ ! -d "$PWM" ]; then
  echo "$CH" > "$CHIP/export"
  # udev may take a moment to create pwmN and fix its permissions
  i=0
  until [ -w "$PWM/enable" ]; do
    i=$((i + 1)); [ "$i" -le 20 ] || die "$PWM did not appear"
    sleep 0.1
  done
fi

case "${1:-}" in
  on)
    DUTY=${2:-${BIRDCAM_IR_DUTY:-30}}
    case "$DUTY" in ''|*[!0-9]*) die "brightness must be 0-100, got '$DUTY'" ;; esac
    [ "$DUTY" -le 100 ] || die "brightness must be 0-100, got '$DUTY'"
    # duty_cycle must never exceed period, so zero it before changing period
    echo 0 > "$PWM/duty_cycle"
    echo "$PERIOD" > "$PWM/period"
    echo $((PERIOD * DUTY / 100)) > "$PWM/duty_cycle"
    echo 1 > "$PWM/enable"
    echo "ir-light: on at $DUTY% ($PERIOD ns period)"
    ;;
  off)
    echo 0 > "$PWM/duty_cycle"
    echo 0 > "$PWM/enable"
    echo "ir-light: off"
    ;;
  *)
    die "usage: ir-light.sh on [percent] | off"
    ;;
esac

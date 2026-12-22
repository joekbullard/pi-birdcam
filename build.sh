#!/bin/sh
# Compile everything into one Lua file for the Pi (no Fennel needed there).
# luasocket/luasec are left as runtime requires: the Pi gets them from apt.
set -eu
cd "$(dirname "$0")"
mkdir -p build
deps --require-as-include --skip-include socket,socket.http,ltn12,ssl,mime \
  -c src/birdcam/main.fnl > build/birdcam.lua.tmp
mv build/birdcam.lua.tmp build/birdcam.lua
echo "built build/birdcam.lua"

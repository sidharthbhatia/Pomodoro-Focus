#!/bin/sh
# Regenerates Icon/AppIcon.icns from make_icon.swift.
set -e
cd "$(dirname "$0")"
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
swift make_icon.swift icon_1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s icon_1024.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) icon_1024.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o AppIcon.icns
rm -rf "$(dirname "$SET")"

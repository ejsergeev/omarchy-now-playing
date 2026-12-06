#!/bin/sh
# Usage: probe-art.sh ART_FILE ICON_NAME...
# Prints how far the art is from the player's own app icon, as ImageMagick's
# RMSE distortion (0 is identical); lib/TrackHold.js decides what is close
# enough to be the placeholder Chromium serves as "art" between tracks.
# Prints nothing when it cannot tell: no ImageMagick, no icon, a file that is
# too large or not a PNG, JPEG, WebP or GIF.
#
# The art file comes from a player, so ImageMagick gets it only within
# limits: a size cap, one decoder picked from the file's signature (no
# delegates), resource limits (a large PNG fails them; a placeholder is never
# large), and JPEG decoded at a small size. exec makes timeout the process
# the plugin's watchdog stops, and timeout takes ImageMagick down with it.
art=$1
shift
max_bytes=20971520   # 20 MiB
command -v magick >/dev/null 2>&1 || exit 0
[ -f "$art" ] || exit 0
size=$(wc -c <"$art") || exit 0
[ "$size" -le "$max_bytes" ] || exit 0
signature=$(head -c 12 "$art" | od -An -tx1 | tr -d ' \n')
case $signature in
  89504e470d0a1a0a*) coder=png ;;
  ffd8ff*) coder=jpeg ;;
  52494646????????57454250) coder=webp ;;
  474946383761* | 474946383961*) coder=gif ;;
  *) exit 0 ;;
esac
# shellcheck source=scripts/icons.sh
. "${0%/*}/icons.sh"
icon=$(find_icon "$@") || exit 0
exec timeout -k 1 4 magick -limit memory 64MiB -limit map 128MiB -limit disk 0 \
  -limit area 32MP -limit width 16KP -limit height 16KP -limit time 3 \
  -define jpeg:size=128x128 "$coder:$art[0]" -background none "$icon[0]" \
  -resize '64x64!' -alpha on -metric RMSE -compare -format '%[distortion]\n' info: 2>/dev/null

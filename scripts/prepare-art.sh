#!/bin/sh
# Usage: prepare-art.sh DIR file PATH [ICON_NAME...]
#        prepare-art.sh DIR url URL
# Turns the cover a player gives into one the popup can show safely: a PNG of
# at most 512x512 pixels in DIR, decoded by ImageMagick within limits, so Qt
# only ever decodes a small file made here. Prints its path; for a local file
# with icon names, a second line with how far the cover is from the player's
# app icon, as ImageMagick's RMSE distortion (0 is identical; lib/TrackHold.js
# decides what is close enough to be the placeholder Chromium serves as "art"
# between tracks; nothing when there is no icon). Fails, printing nothing,
# for anything else than a PNG, JPEG, WebP or GIF image within the limits.
#
# DIR is private: made with mode 0700, and refused if it is a link or another
# user's. Prepared covers are named by a hash, of the file's bytes or of the
# URL, so a cover already prepared is printed at once; DIR keeps the 32 used
# last. Every slow step stops itself (curl's --max-time, timeout around
# ImageMagick), so nothing outlives the plugin's watchdog for long.
set -u
dir=$1
kind=$2
source=$3
shift 3
max_file=20971520     # 20 MiB, a local file
max_download=10485760 # 10 MiB, a download
keep=32
command -v magick >/dev/null 2>&1 || exit 1

umask 077
mkdir -p -- "$dir" 2>/dev/null
[ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] || exit 1
chmod 700 -- "$dir" || exit 1

download=$dir/.download.$$
part=$dir/.part.$$
trap 'rm -f -- "$download" "$part"' EXIT
# Leftovers of runs stopped from outside.
find "$dir" -maxdepth 1 -type f \( -name '.download.*' -o -name '.part.*' \) -mmin +1 -delete

case $kind in
  file)
    [ -f "$source" ] && [ -r "$source" ] || exit 1
    size=$(wc -c <"$source") || exit 1
    [ "$size" -le "$max_file" ] || exit 1
    file=$dir/l-$(sha256sum <"$source" | cut -c1-32).png || exit 1
    input=$source
    ;;
  url)
    case $source in
      http://* | https://*) ;;
      *) exit 1 ;;
    esac
    file=$dir/r-$(printf '%s' "$source" | sha256sum | cut -c1-32).png || exit 1
    input=$download
    ;;
  *) exit 1 ;;
esac

if [ -s "$file" ]; then
  touch -- "$file"
else
  if [ "$kind" = url ]; then
    # HTTP(S) only, redirects included; a larger body is stopped as it
    # arrives; only what the server calls an image.
    command -v curl >/dev/null 2>&1 || exit 1
    type=$(curl --silent --fail --location --max-redirs 3 \
      --proto =http,https --proto-redir =http,https \
      --connect-timeout 4 --max-time 8 --max-filesize "$max_download" \
      --output "$download" --write-out '%{content_type}' -- "$source") || exit 1
    case $type in
      image/*) ;;
      *) exit 1 ;;
    esac
  fi
  # One decoder, picked from the bytes, named explicitly: no delegates.
  signature=$(head -c 12 "$input" | od -An -tx1 | tr -d ' \n')
  case $signature in
    89504e470d0a1a0a*) coder=png ;;
    ffd8ff*) coder=jpeg ;;
    52494646????????57454250) coder=webp ;;
    474946383761* | 474946383961*) coder=gif ;;
    *) exit 1 ;;
  esac
  timeout -k 1 4 magick -limit memory 64MiB -limit map 128MiB -limit disk 0 \
    -limit area 32MP -limit width 16KP -limit height 16KP -limit time 3 \
    -define jpeg:size=1024x1024 "$coder:$input[0]" -auto-orient \
    -resize '512x512>' -strip "png:$part" 2>/dev/null || exit 1
  [ -s "$part" ] && mv -f -- "$part" "$file" || exit 1
fi

# Eviction looks only at names this script makes.
# shellcheck disable=SC2012 # the names are filtered to [rl]-<hex>.png
ls -t -- "$dir" | grep -E '^[rl]-[0-9a-f]{32}\.png$' | tail -n +$((keep + 1)) |
  while IFS= read -r name; do rm -f -- "$dir/$name"; done

printf '%s\n' "$file"
[ "$kind" = file ] && [ $# -gt 0 ] || exit 0
# shellcheck source=scripts/icons.sh
. "${0%/*}/icons.sh"
icon=$(find_icon "$@") || exit 0
timeout -k 1 4 magick -limit memory 64MiB -limit map 128MiB -limit disk 0 \
  -limit time 3 "png:$file" -background none "$icon[0]" -resize '64x64!' \
  -alpha on -metric RMSE -compare -format '%[distortion]\n' info: 2>/dev/null
exit 0

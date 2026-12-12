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
# last. Every slow step stops itself (one 8 s deadline on name resolution and
# the download, timeout around ImageMagick), and the plugin runs the script
# under timeout(1), which stops its whole process group if it still hangs.
# The timeouts here run with --foreground so they stay in that group.
#
# A download only goes to public addresses. curl follows no redirect itself:
# each address, the first and every redirect (at most 3), is checked before
# anything connects: HTTP(S), a plain host name or IP literal, no user info,
# and every address the name resolves to public (scripts/public-address.awk).
# curl is then pinned to the address checked (--resolve), so the name cannot
# resolve elsewhere in between, reads no startup file (--disable, so no
# .curlrc can add a proxy, a host mapping or a redirect), and uses no proxy.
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
    command -v curl >/dev/null 2>&1 || exit 1
    url=$source
    hops=0
    deadline=$(($(date +%s) + 8))
    while :; do
      # Only characters a URL may hold, so curl reads it as checked here.
      printf '%s' "$url" | grep -qE "^[]A-Za-z0-9._~:/?#@!\$&'()*+,;=%[-]+\$" || exit 1
      printf '%s' "$url" | grep -q ']' && { printf '%s' "$url" | grep -qE '^[^/]*//\[[0-9A-Fa-f:]+\]' || exit 1; }
      case $url in
        [Hh][Tt][Tt][Pp]://*) port=80 ;;
        [Hh][Tt][Tt][Pp][Ss]://*) port=443 ;;
        *) exit 1 ;;
      esac
      rest=${url#*://}
      authority=${rest%%[/?#]*}
      case $authority in
        '' | *@*) exit 1 ;;
        \[*\]) host=${authority#\[}; host=${host%\]} ;;
        \[*\]:*) host=${authority%%\]*}; host=${host#\[}; port=${authority##*\]:} ;;
        *:*) host=${authority%%:*}; port=${authority#*:} ;;
        *) host=$authority ;;
      esac
      case $port in '' | *[!0-9]*) exit 1 ;; esac
      host=$(printf '%s' "$host" | tr '[:upper:]' '[:lower:]')
      # A dotted IPv4, an IPv6 literal, or a name whose last label starts
      # with a letter: nothing a resolver might read as a number otherwise.
      case $authority in
        \[*) printf '%s' "$host" | grep -qE '^[0-9a-f:]+$' || exit 1 ;;
        *) printf '%s' "$host" | grep -qE '^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$|^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)*[a-z]([a-z0-9-]*[a-z0-9])?$' || exit 1 ;;
      esac
      left=$((deadline - $(date +%s)))
      [ "$left" -gt 0 ] || exit 1
      address=$(timeout --foreground -k 1 "$left" getent ahosts "$host" | awk '{ print $1 }' |
        awk -f "${0%/*}/public-address.awk")
      [ -n "$address" ] || exit 1
      case $address in *:*) pin="[$address]" ;; *) pin=$address ;; esac
      left=$((deadline - $(date +%s)))
      [ "$left" -gt 0 ] || exit 1
      # --disable must come first.
      reply=$(curl --disable --silent --globoff --noproxy '*' --proto =http,https --max-redirs 0 \
        --resolve "$host:$port:$pin" --connect-timeout 4 --max-time "$left" \
        --max-filesize "$max_download" --output "$download" \
        --write-out '%{http_code}\n%{content_type}\n%{redirect_url}' -- "$url") || exit 1
      code=$(printf '%s\n' "$reply" | sed -n 1p)
      case $code in
        2??) break ;;
        301 | 302 | 303 | 307 | 308) ;;
        *) exit 1 ;;
      esac
      hops=$((hops + 1))
      [ "$hops" -le 3 ] || exit 1
      url=$(printf '%s\n' "$reply" | sed -n 3p)
    done
    # Only what the server calls an image.
    case $(printf '%s\n' "$reply" | sed -n 2p) in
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
  timeout --foreground -k 1 4 magick -limit memory 64MiB -limit map 128MiB -limit disk 0 \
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
timeout --foreground -k 1 4 magick -limit memory 64MiB -limit map 128MiB -limit disk 0 \
  -limit time 3 "png:$file" -background none "$icon[0]" -resize '64x64!' \
  -alpha on -metric RMSE -compare -format '%[distortion]\n' info: 2>/dev/null
exit 0

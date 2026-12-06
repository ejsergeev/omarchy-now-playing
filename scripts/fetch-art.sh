#!/bin/sh
# Usage: fetch-art.sh URL DIR
# Downloads a player's remote cover into DIR and prints the file's path; the
# popup then shows the local file, so Qt never fetches from the network.
# Fails (non-zero, nothing printed) for anything else than an image of at
# most 10 MiB over HTTP(S) that arrives within 8 seconds. A cover already in
# DIR is printed at once. DIR keeps the 32 most recently used covers.
url=$1
dir=$2
max_bytes=10485760   # 10 MiB
keep=32
case $url in
  http://* | https://*) ;;
  *) exit 1 ;;
esac
command -v curl >/dev/null 2>&1 || exit 1
name=$(printf '%s' "$url" | sha256sum | cut -c1-32) || exit 1
file=$dir/$name
if [ -s "$file" ]; then
  touch "$file"
  printf '%s\n' "$file"
  exit 0
fi
mkdir -p -m 700 "$dir" || exit 1
part=$file.part.$$
trap 'rm -f "$part"' EXIT
# curl stops itself (--max-time, under the plugin's watchdog) and stops a
# larger body as it arrives (--max-filesize); redirects stay on HTTP(S).
type=$(curl --silent --fail --location --max-redirs 3 \
  --proto =http,https --proto-redir =http,https \
  --connect-timeout 4 --max-time 8 --max-filesize "$max_bytes" \
  --output "$part" --write-out '%{content_type}' -- "$url") || exit 1
case $type in
  image/*) ;;
  *) exit 1 ;;
esac
[ -s "$part" ] && mv -f "$part" "$file" || exit 1
find "$dir" -maxdepth 1 -type f -printf '%T@ %p\n' | sort -rn | tail -n +$((keep + 1)) |
  cut -d' ' -f2- | xargs -r rm -f
printf '%s\n' "$file"

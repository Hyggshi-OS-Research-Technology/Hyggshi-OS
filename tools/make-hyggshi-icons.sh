#!/usr/bin/env bash
# make-hyggshi-icons.sh — (re)generate iso-config/theme/Hyggshi-Icons from the
# Hyggshi logo in iso-config/branding.
#
# Hyggshi-Icons is a thin branding icon theme: it ships the Hyggshi OS logo under
# every name a desktop uses for "the distro logo / start menu" and inherits all
# other icons from Tela, Papirus, Adwaita and hicolor. Drop your own SVG/PNG
# icons into the generated tree (same hicolor layout) to override more icons;
# re-running this script only rewrites the logo files and index.theme.
#
# Needs: ImageMagick (convert), librsvg (rsvg-convert, optional but preferred).
# Usage: tools/make-hyggshi-icons.sh   (run from the repo root)
set -euo pipefail

SRC_PNG="iso-config/branding/Logo.png"
SRC_SVG="iso-config/branding/Logo.svg"
OUT="iso-config/theme/Hyggshi-Icons"
SIZES=(16 22 24 32 48 64 128 256)

# icon names per XDG context directory
APPS_NAMES=(distributor-logo hyggshi-logo hyggshi-os)
PLACES_NAMES=(start-here distributor-logo hyggshi-logo)

[ -f "$SRC_PNG" ] || { echo "Missing $SRC_PNG (run from repo root)" >&2; exit 1; }
command -v convert >/dev/null || { echo "ImageMagick 'convert' is required" >&2; exit 1; }

mkdir -p "$OUT"

render_png() { # size out
  if [ -f "$SRC_SVG" ] && command -v rsvg-convert >/dev/null; then
    rsvg-convert -w "$1" -h "$1" -a -b none "$SRC_SVG" -o "$2" 2>/dev/null && return 0
  fi
  convert "$SRC_PNG" -background none -resize "${1}x${1}" -gravity center -extent "${1}x${1}" "$2"
}

dirs=()
for size in "${SIZES[@]}"; do
  for ctx in apps places; do
    d="${size}x${size}/${ctx}"
    mkdir -p "$OUT/$d"
    dirs+=("$d")
    tmp="$(mktemp --suffix=.png)"
    render_png "$size" "$tmp"
    if [ "$ctx" = apps ]; then names=("${APPS_NAMES[@]}"); else names=("${PLACES_NAMES[@]}"); fi
    for n in "${names[@]}"; do cp -f "$tmp" "$OUT/$d/$n.png"; done
    rm -f "$tmp"
  done
done

for ctx in apps places; do
  d="scalable/${ctx}"
  mkdir -p "$OUT/$d"
  dirs+=("$d")
  if [ "$ctx" = apps ]; then names=("${APPS_NAMES[@]}"); else names=("${PLACES_NAMES[@]}"); fi
  if [ -f "$SRC_SVG" ]; then
    for n in "${names[@]}"; do cp -f "$SRC_SVG" "$OUT/$d/$n.svg"; done
  else
    # no SVG source: keep the directory valid but empty of svg files
    :
  fi
done

{
  echo "[Icon Theme]"
  echo "Name=Hyggshi-Icons"
  echo "Comment=Hyggshi OS icon theme (Hyggshi logo and branding, falls back to Tela/Papirus)"
  echo "Inherits=Tela,Papirus,Adwaita,hicolor"
  echo "Example=start-here"
  echo "DesktopDefault=48"
  echo "DesktopSizes=16,22,24,32,48,64,128,256"
  echo "Directories=$(IFS=,; echo "${dirs[*]}")"
  echo
  for d in "${dirs[@]}"; do
    ctx_dir="${d#*/}"
    case "$ctx_dir" in apps) ctx=Applications ;; places) ctx=Places ;; esac
    echo "[$d]"
    if [ "${d%%/*}" = scalable ]; then
      echo "Size=128"
      echo "MinSize=8"
      echo "MaxSize=512"
      echo "Type=Scalable"
    else
      s="${d%%x*}"
      echo "Size=$s"
      echo "Type=Fixed"
    fi
    echo "Context=$ctx"
    echo
  done
} > "$OUT/index.theme"

echo "Generated $OUT ($(find "$OUT" -type f | wc -l) files)"

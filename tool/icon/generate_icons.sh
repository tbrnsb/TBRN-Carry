#!/usr/bin/env bash
#
# Regenerates every launcher-icon PNG from the palette SVGs in this folder.
#
# Deterministic: same SVGs and same rsvg-convert give byte-identical output.
# Sizes come from test/app_icon_test.dart — legacy 48/72/96/144/192, adaptive
# foreground 108/162/216/324/432.
#
#   tool/icon/generate_icons.sh
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RES="$ROOT/android/app/src/main/res"
PREVIEWS="$ROOT/assets/icons"
PALETTES=(solitude catppuccin gruvbox dot nord tokyonight everforest rosepine)

if ! command -v rsvg-convert >/dev/null 2>&1; then
  echo "rsvg-convert is required (librsvg2-bin)." >&2
  exit 1
fi

mkdir -p "$PREVIEWS"

# density:legacy-size:foreground-size
DENSITIES=(
  "mdpi:48:108"
  "hdpi:72:162"
  "xhdpi:96:216"
  "xxhdpi:144:324"
  "xxxhdpi:192:432"
)

for palette in "${PALETTES[@]}"; do
  for row in "${DENSITIES[@]}"; do
    IFS=: read -r density legacy foreground <<<"$row"
    dir="$RES/mipmap-$density"
    mkdir -p "$dir"

    rsvg-convert -w "$legacy" -h "$legacy" \
      "$ROOT/tool/icon/backpack_$palette.svg" \
      -o "$dir/ic_launcher_$palette.png"
    rsvg-convert -w "$foreground" -h "$foreground" \
      "$ROOT/tool/icon/backpack_${palette}_foreground.svg" \
      -o "$dir/ic_launcher_${palette}_foreground.png"

    rsvg-convert -w "$legacy" -h "$legacy" \
      "$ROOT/tool/icon/backpack_${palette}_mono.svg" \
      -o "$dir/ic_launcher_${palette}_mono.png"
    rsvg-convert -w "$foreground" -h "$foreground" \
      "$ROOT/tool/icon/backpack_${palette}_mono_foreground.svg" \
      -o "$dir/ic_launcher_${palette}_mono_foreground.png"
  done

  # In-app preview assets: the same legacy art at 192x192, colour and mono.
  rsvg-convert -w 192 -h 192 \
    "$ROOT/tool/icon/backpack_$palette.svg" \
    -o "$PREVIEWS/${palette}_colour.png"
  rsvg-convert -w 192 -h 192 \
    "$ROOT/tool/icon/backpack_${palette}_mono.svg" \
    -o "$PREVIEWS/${palette}_mono.png"
done

echo "Generated ${#PALETTES[@]} palettes x 5 densities x 4 PNGs + $(( ${#PALETTES[@]} * 2 )) previews."

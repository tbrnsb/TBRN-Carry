#!/usr/bin/env bash
# The current-app screen matrix: fifteen 412x915 screens in a 5x3 grid.
#
# Sources:
#   - The seven Transactions states captured by
#     `flutter test test/current_app_screens_shot_test.dart --run-skipped`
#     into screenshots/current-app/.
#   - The committed Solitude dark goldens that pin New journey, New pack,
#     Overview, Pack, Places, Place detail, Map and Settings.
#
# Usage:
#   tool/current-app-matrix.sh
set -euo pipefail
cd "$(dirname "$0")/.."

shots=screenshots/current-app
out=all_screens_now-current.png
raw="$shots/.matrix-raw"
tiles="$shots/.matrix-tiles"

transactions=(
  "$shots/01-expenses-bar.png"
  "$shots/02-income-donut.png"
  "$shots/03-in-out-by-day.png"
  "$shots/04-running-balance.png"
  "$shots/05-heatmap.png"
  "$shots/06-by-week.png"
  "$shots/07-ledger.png"
)
goldens=(
  "test/goldens/design_final/new_journey_solitude_dark.png"
  "test/goldens/design_final/new_pack_solitude_dark.png"
  "test/goldens/design_final/overview_solitude_dark.png"
  "test/goldens/design_final/packs_solitude_dark.png"
  "test/goldens/places/places_dark_1x.png"
  "test/goldens/design_final/place_detail_solitude_dark.png"
  "test/goldens/design_final/map_solitude_dark.png"
  "test/goldens/design_final/settings_solitude_dark.png"
)

for file in "${transactions[@]}" "${goldens[@]}"; do
  if [[ ! -f $file ]]; then
    echo "missing source: $file" >&2
    if [[ $file == "$shots"/* ]]; then
      echo "run: flutter test test/current_app_screens_shot_test.dart --run-skipped" >&2
    fi
    exit 1
  fi
done

# Row 1: the two new-record forms, then the Where-it-went charts.
# Row 2: the rest of the When-it-changed charts, the ledger, then Overview.
# Row 3: the pack, place and settings screens.
inputs=(
  "New journey"                    "test/goldens/design_final/new_journey_solitude_dark.png"
  "New pack"                       "test/goldens/design_final/new_pack_solitude_dark.png"
  "Where it went - expenses"       "$shots/01-expenses-bar.png"
  "Where it went - income"         "$shots/02-income-donut.png"
  "When it changed - in and out"   "$shots/03-in-out-by-day.png"
  "When it changed - balance"      "$shots/04-running-balance.png"
  "When it changed - heatmap"      "$shots/05-heatmap.png"
  "When it changed - by week"      "$shots/06-by-week.png"
  "Transactions - ledger"          "$shots/07-ledger.png"
  "Overview"                       "test/goldens/design_final/overview_solitude_dark.png"
  "Pack"                           "test/goldens/design_final/packs_solitude_dark.png"
  "Places"                         "test/goldens/places/places_dark_1x.png"
  "Place detail"                   "test/goldens/design_final/place_detail_solitude_dark.png"
  "Map"                            "test/goldens/design_final/map_solitude_dark.png"
  "Settings"                       "test/goldens/design_final/settings_solitude_dark.png"
)

# One labelled tile per cell: a 24px caption strip above the 280x622 screen, so
# the caption sits over the grid's own background instead of montage's label
# row (which is drawn under the image).
rm -rf "$tiles"
mkdir -p "$tiles"
tile_files=()
for ((i = 0; i < ${#inputs[@]}; i += 2)); do
  label=${inputs[i]}
  source=${inputs[i + 1]}
  tile=$(printf '%s/%02d.png' "$tiles" $((i / 2 + 1)))
  magick \
    -background '#0B0F12' \
    -fill '#C8D0D8' \
    -font assets/fonts/BricolageGrotesque.ttf \
    -pointsize 17 \
    -size 280x24 -gravity west caption:"$label" \
    \( "$source" -resize 280x622\! \) \
    -append \
    "$tile"
  tile_files+=("$tile")
done

magick montage \
  -background '#0B0F12' \
  "${tile_files[@]}" \
  -tile 5x3 \
  -geometry +8+8 \
  -depth 8 \
  "$raw"

# Settle on the reference's canvas size: the montage is 1480 wide, so the
# centre extent trims the side borders to 4px and pads the top and bottom.
magick "$raw" \
  -background '#0B0F12' \
  -gravity center \
  -extent 1472x2048 \
  -depth 8 \
  "$out"
rm -rf "$tiles" "$raw"

identify "$out"

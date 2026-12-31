#!/usr/bin/env bash
# The v2 walkthrough composer.
#
# Reads the ordered states the capture test writes, then builds:
#   - all_screens_now-v2.png                  labelled contact sheet (5 columns)
#   - docs/TBRN-Carry-v2-walkthrough.pdf  cover + one captioned page per state
#   - screenshots/v2-walkthrough/README.md    the ordered list and how to rebuild
#
# Usage:
#   tool/v2-walkthrough.sh
#
# The capture test must run first, and it must have completed: a missing or
# blank PNG is a hard failure here rather than a half-built contact sheet.
set -euo pipefail
cd "$(dirname "$0")/.."

shots="screenshots/v2-walkthrough"
manifest="$shots/manifest.tsv"
contact="all_screens_now-v2.png"
pdf="docs/TBRN-Carry-v2-walkthrough.pdf"
bg="#0B0F12"
ink="#E8EDF2"
font="assets/fonts/BricolageGrotesque.ttf"

if [[ ! -f $manifest ]]; then
  echo "missing $manifest" >&2
  echo "run: flutter test test/v2_walkthrough_shot_test.dart --run-skipped" >&2
  exit 1
fi
if [[ ! -f $font ]]; then
  echo "missing font: $font" >&2
  exit 1
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/v2-walkthrough.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/tiles" "$tmp/pages" docs

# Read the states in order, ignoring the comment header.
mapfile -t rows < <(grep -v '^#' "$manifest")
count=${#rows[@]}
if (( count == 0 )); then
  echo "no states in $manifest" >&2
  exit 1
fi

# Verify every capture before composing anything. A blank tile in a review
# contact sheet is worse than no contact sheet: it looks like the screen failed.
for row in "${rows[@]}"; do
  IFS=$'\t' read -r number file label <<<"$row"
  source="$shots/$file"
  if [[ ! -f $source ]]; then
    echo "missing capture: $source" >&2
    exit 1
  fi
  size=$(magick identify -format '%wx%h' "$source")
  if [[ $size != "1236x2745" ]]; then
    echo "$file is $size, expected 1236x2745" >&2
    exit 1
  fi
  spread=$(magick "$source" -colorspace Gray -format '%[fx:standard_deviation]' info:)
  if ! awk -v s="$spread" 'BEGIN { exit !(s > 0.01) }'; then
    echo "$file looks blank (standard deviation $spread)" >&2
    exit 1
  fi
  if (( $(stat -c '%s' "$source") < 20000 )); then
    echo "$file is too small to be a real screen" >&2
    exit 1
  fi
done

# --- Contact sheet: five columns, 360px-wide 3x captures, labelled -------------
for row in "${rows[@]}"; do
  IFS=$'\t' read -r number file label <<<"$row"
  magick \
    -background "$bg" \
    -fill "$ink" \
    -font "$font" \
    -pointsize 15 \
    -size 360x52 -gravity center caption:"$number · $label" \
    \( "$shots/$file" -resize 360x800\! \) \
    -append \
    "$tmp/tiles/$number.png"
done

magick montage \
  -background "$bg" \
  "$tmp"/tiles/*.png \
  -tile 5x \
  -geometry +10+10 \
  -depth 8 \
  "$tmp/contact-raw.png"

magick "$tmp/contact-raw.png" \
  -background "$bg" \
  -gravity north \
  -splice 0x76 \
  -font "$font" \
  -fill "$ink" \
  -pointsize 30 \
  -annotate +0+22 "TBRN Carry — v2 walkthrough · $count states · $(date +%Y-%m-%d)" \
  -depth 8 \
  "$contact"

# --- PDF: a cover, then one captioned page per state --------------------------
cover_text="TBRN Carry

v2 revision walkthrough

Transactions · charts · receipts
Archived · places · map
Overview · trips · pack
Settings · widgets · nudge voice
Categories · search · trash
Help · tutorial · currency

$(date +%Y-%m-%d)

$count states"

magick \
  -background "$bg" \
  -fill "$ink" \
  -font "$font" \
  -pointsize 32 \
  -size 620x1370 -gravity center caption:"$cover_text" \
  -bordercolor "$bg" -border 24 \
  -quality 86 \
  -density 132 \
  "$tmp/pages/00-cover.jpg"

for row in "${rows[@]}"; do
  IFS=$'\t' read -r number file label <<<"$row"
  magick \
    -background "$bg" \
    -fill "$ink" \
    -font "$font" \
    -pointsize 26 \
    -size 620x66 -gravity center caption:"$number · $label" \
    \( "$shots/$file" -resize 620x1377\! \) \
    -append \
    -bordercolor "$bg" -border 24 \
    -quality 82 \
    -density 132 \
    "$tmp/pages/$number.jpg"
done

magick "$tmp/pages/00-cover.jpg" "$tmp"/pages/[0-9][0-9].jpg \
  -compress JPEG \
  -quality 82 \
  -units PixelsPerInch \
  -density 132 \
  "$pdf"

# --- README ------------------------------------------------------------------
{
  echo "# TBRN Carry — v2 walkthrough"
  echo
  echo "Every screen and interaction state the v2 revision asked for, captured"
  echo "from the real widgets at 3x (1236×2745) and in order. Nothing here is a"
  echo "mockup: the states are pumped with the invented Ostervale / Brindlecombe /"
  echo "Nella Ford / Home world in \`test/v2_walkthrough_shot_test.dart\`, and the"
  echo "capture test is skipped in the normal suite."
  echo
  echo "| # | File | State |"
  echo "|---|------|-------|"
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r number file label <<<"$row"
    echo "| $number | \`$file\` | $label |"
  done
  echo
  echo "**Captured states:** $count"
  echo
  echo "## Regenerate"
  echo
  echo "From the repository root:"
  echo
  echo '```bash'
  echo "flutter test test/v2_walkthrough_shot_test.dart --run-skipped"
  echo "tool/v2-walkthrough.sh"
  echo '```'
  echo
  echo "The test rewrites \`manifest.tsv\` and all PNGs here; the script verifies"
  echo "every PNG (1236×2745, non-blank), then rebuilds"
  echo "\`../../all_screens_now-v2.png\` and"
  echo "\`../../docs/TBRN-Carry-v2-walkthrough.pdf\`."
  echo
  echo "The PDF has one cover page plus one captioned page per state"
  echo "($((count + 1)) pages total)."
  echo
  echo "## One-off notes"
  echo
  echo "- The map uses a transparent tile provider, so no network is touched and"
  echo "  no map licence tile is baked into the PDF."
  echo "- The active-trip card reads the wall clock for its elapsed time; the"
  echo "  invented trip starts three hours and twenty minutes before capture."
  echo "- Calendar dates in the invented ledger are November/October 2026;"
  echo "  \"Archived\" and \"Deleted\" stamps use the day the capture ran."
} > "$shots/README.md"

# --- Verification ------------------------------------------------------------
pages=$(pdfinfo "$pdf" | awk '/^Pages:/ { print $2 }')
expected=$((count + 1))
if [[ $pages != "$expected" ]]; then
  echo "PDF has $pages pages, expected $expected ($count states + cover)" >&2
  exit 1
fi
if (( $(stat -c '%s' "$pdf") > 40 * 1024 * 1024 )); then
  echo "PDF is over 40MB" >&2
  exit 1
fi

contact_size=$(magick identify -format '%wx%h' "$contact")
contact_bytes=$(stat -c '%s' "$contact")
pdf_bytes=$(stat -c '%s' "$pdf")

echo "states:        $count"
echo "contact sheet: $contact ($contact_size, $((contact_bytes / 1024)) KiB)"
echo "pdf:           $pdf ($pages pages = $count states + cover, $((pdf_bytes / 1024)) KiB)"
echo "readme:        $shots/README.md"

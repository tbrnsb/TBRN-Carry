#!/usr/bin/env bash
# Offline update and packaging checks. No device or private key needed.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if (( $# != 2 )); then
    echo "Usage: bash tool/verify_arm64_release.sh previous.apk candidate.apk" >&2
    exit 2
fi
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android-sdk}}"
tools="${BUILD_TOOLS:-$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)}"
bash "$root/tool/verify_apk_update.sh" "$1" "$2"
meta=$("$tools/aapt" dump badging "$2")
version=$(awk '/^version:/ {print $2; exit}' "$root/pubspec.yaml")
name="${version%+*}"
code="${version##*+}"
fail() { echo "$1" >&2; exit 1; }
[[ "$code" =~ ^[0-9]+$ && "$name" != "$code" ]] || fail "Expected a build number in pubspec.yaml."
expected="package: name='com.tbrnsb.daily_companion' versionCode='$code' versionName='$name'"
grep -Fq "$expected" <<<"$meta" || fail "Wrong app ID or version. Expected $expected"
if grep -q '^application-debuggable' <<<"$meta"; then
    fail "The candidate is debuggable."
fi
abis=$(unzip -Z1 "$2" | awk -F/ '$1=="lib" && $3!="" {print $2}' | sort -u)
[[ "$abis" == arm64-v8a ]] || fail "Expected only ARM64 libraries. Found: $abis"
bash "$root/tool/verify_receipt_scanner.sh" "$2"
unzip -tq "$2"
"$tools/zipalign" -c -P 16 4 "$2"
printf 'TBRN Carry %s (%s) · arm64-v8a · non-debuggable · ZIP alignment checked\n' "$name" "$code"
sha256sum "$2"

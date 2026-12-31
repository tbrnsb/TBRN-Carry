#!/usr/bin/env bash
# Read-only. Compare the installed base APK with the local update files.
# Usage: bash pick_android_update.sh [folder with APK files] [adb serial]
set -euo pipefail
directory=${1:-$(cd -- "$(dirname -- "$0")" && pwd)}
device=(adb)
if [[ -n ${2:-} ]]; then device+=(-s "$2"); fi
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android-sdk}}"
tools="${BUILD_TOOLS:-$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)}"
app=com.tbrnsb.daily_companion
[[ -x "$tools/apksigner" && -x "$tools/aapt" ]] || { echo "Set ANDROID_HOME to an SDK with Android build tools." >&2; exit 2; }
"${device[@]}" get-state >/dev/null
abis=$("${device[@]}" shell getprop ro.product.cpu.abilist | tr -d '\r')
installed=$("${device[@]}" shell pm path "$app" | tr -d '\r' | sed -n 's/^package:\(.*\/base.apk\)$/\1/p')
if [[ -z "$installed" ]]; then
    echo "No TBRN Carry base APK found in this Android user. Check the device and profile first."
    exit 2
fi
work=$(mktemp -d)
trap 'rm -f -- "$work/base.apk"; rmdir -- "$work"' EXIT
"${device[@]}" pull "$installed" "$work/base.apk" >/dev/null
certificate() {
    "$tools/apksigner" verify --print-certs "$1" | sed -nE 's/^(Signer #[0-9]+|V[0-9.]+ Signer:) certificate SHA-256 digest: ([0-9a-fA-F]{64})$/\2/p' | sort -u
}
version() {
    "$tools/aapt" dump badging "$1" | sed -n "s/^package: name='com\.tbrnsb\.daily_companion' versionCode='\([0-9]*\)'.*/\1/p"
}
current=$(version "$work/base.apk")
signer=$(certificate "$work/base.apk")
[[ "$current" =~ ^[0-9]+$ && -n "$signer" && -n "$abis" ]] || { echo "Could not verify installed package."; exit 2; }
echo "Installed TBRN Carry build $current on $abis"
shopt -s nullglob
for file in "$directory"/*-arm64.apk "$directory"/*-universal.apk; do
    candidate=$(version "$file") || continue
    [[ "$candidate" =~ ^[0-9]+$ && "$candidate" -gt "$current" ]] || continue
    architectures=$("$tools/aapt" dump badging "$file" | sed -n 's/^native-code: //p')
    matches=false
    for abi in ${abis//,/ }; do if [[ "$architectures" == *"'$abi'"* ]]; then matches=true; fi; done
    if [[ "$matches" == true && "$(certificate "$file")" == "$signer" ]]; then
        echo "Compatible update: $file"
        exit 0
    fi
done
echo "No newer matching APK here. Leave the existing app installed."
exit 1

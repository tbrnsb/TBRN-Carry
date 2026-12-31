#!/usr/bin/env bash
# Compare two local Android artifacts without connecting to a device.
# Usage: bash tool/verify_apk_update.sh previous.apk candidate.apk
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Supply the previous APK and then the candidate APK." >&2
    exit 2
fi
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android-sdk}}"
tools="${BUILD_TOOLS:-$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)}"

read_package() {
    local metadata signing
    metadata=$("$tools/aapt" dump badging "$1")
    signing=$("$tools/apksigner" verify --print-certs "$1")
    name=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$metadata")
    code=$(sed -n "s/^package: .*versionCode='\([0-9]*\)'.*/\1/p" <<<"$metadata")
    # Build Tools 37 labels signers by signing scheme instead of index.
    certificates=$(sed -nE 's/^(Signer #[0-9]+|V[0-9.]+ Signer:) certificate SHA-256 digest: ([0-9a-fA-F]{64})$/\2/p' <<<"$signing" | sort -u)
    [[ -n "$name" && -n "$code" && -n "$certificates" ]] || {
        echo "Could not verify package information for $1." >&2
        exit 1
    }
}

read_package "$1"
previous_name="$name"
previous_code="$code"
previous_certificates="$certificates"
read_package "$2"
if [[ "$previous_name" != "$name" ]]; then
    echo "Different package names." >&2
    exit 1
fi
if [[ "$previous_certificates" != "$certificates" ]]; then
    echo "Signing certificates differ. Check the signing key before distributing this update." >&2
    exit 1
fi
if (( code < previous_code )); then
    echo "Version downgrade from $previous_code to $code." >&2
    exit 1
fi
printf '%s matches the previous signing certificate(s). Version %s to %s.\n' "$name" "$previous_code" "$code"

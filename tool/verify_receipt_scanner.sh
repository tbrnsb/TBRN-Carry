#!/usr/bin/env bash
# Run on the packaged APK. Dart tests use a mock channel and cannot see R8 output.
set -euo pipefail
if [[ $# != 1 || ! -f "$1" ]]; then
    echo 'Usage: bash tool/verify_receipt_scanner.sh app-release.apk' >&2
    exit 2
fi
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android-sdk}}"
tools="${BUILD_TOOLS:-$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)}"
"$tools/dexdump" -n "$1" | awk -F"'" '
    BEGIN {
        required["Lcom/google/mlkit/common/internal/CommonComponentRegistrar;"] = 1
        required["Lcom/google/mlkit/vision/common/internal/VisionCommonRegistrar;"] = 1
        required["Lcom/google/mlkit/vision/text/internal/TextRegistrar;"] = 1
    }
    /Class descriptor/ { cls = $2; ctor = 0; next }
    !(cls in required) { next }
    /^[[:space:]]+name[[:space:]]+:/ { ctor = ($2 == "<init>"); next }
    /^[[:space:]]+type[[:space:]]+:/ { ctor = ctor && ($2 == "()V"); next }
    /^[[:space:]]+access[[:space:]]+:/ {
        if (ctor && /PUBLIC/ && /CONSTRUCTOR/) delete required[cls]
        ctor = 0
    }
    END {
        for (cls in required) {
            print "Missing public no-argument constructor: " cls > "/dev/stderr"
            failed = 1
        }
        exit failed
    }
'
# The packaged Latin text recognizer needs its native pipeline for each ABI.
unzip -Z1 "$1" | awk -F/ '
    $1 == "lib" && $3 ~ /[.]so$/ { packaged[$2] = 1 }
    $1 == "lib" && $3 == "libflutter.so" { engine[$2] = 1 }
    $1 == "lib" && $3 == "libapp.so" { app[$2] = 1 }
    $1 == "lib" && $3 == "libmlkit_google_ocr_pipeline.so" { ocr[$2] = 1 }
    END {
        if (!length(app)) exit 1
        for (abi in packaged) if (!(abi in app) || !(abi in engine)) {
            print "Missing Flutter app or engine for " abi > "/dev/stderr"
            failed = 1
        }
        for (abi in app) if (!(abi in ocr)) {
            print "Missing receipt recognition library for " abi > "/dev/stderr"
            failed = 1
        }
        exit failed
    }
'
echo "Receipt scanner constructors and native libraries present."

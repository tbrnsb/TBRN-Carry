#!/usr/bin/env bash
# Produces a device release for local signing. Never accesses a signing identity.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null; then
  echo "Run this on macOS with Xcode and Flutter installed." >&2
  exit 1
fi

flutter pub get --enforce-lockfile
flutter build ios --release --no-codesign --no-pub
app=build/ios/iphoneos/Runner.app
plist="$app/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = com.tbrnsb.dailyCompanion
expected=$(awk '/^version:/ {print $2; exit}' pubspec.yaml)
if [[ "$version+$build" != "$expected" ]]; then
  echo "The iPhone app is $version+$build but pubspec.yaml requires $expected." >&2
  exit 1
fi
lipo "$app/Runner" -verify_arch arm64
lipo "$app/Frameworks/App.framework/App" -verify_arch arm64
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/Runner.app"
ipa="build/ios/TBRN-Carry-$version-$build-arm64-unsigned.ipa"
ditto -c -k --norsrc --keepParent "$stage/Payload" "$stage/release.ipa"
unzip -tq "$stage/release.ipa"
mv "$stage/release.ipa" "$ipa"
shasum -a 256 "$ipa"

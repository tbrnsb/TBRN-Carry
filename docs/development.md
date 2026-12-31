# Build and test TBRN Carry

The [verification workflow](../.github/workflows/verify.yml) uses Flutter 3.47.0, Dart 3.13, Java 17 and Android SDK 36. The [Dart constraint](../pubspec.yaml) is ^3.13.0. The workflow runs for pull requests and pushes to master and Carry-V2. Install Flutter and the Android toolchain, connect a test phone or start an emulator, then run these commands from the checkout. Use a device without an existing signed copy when running a debug build.

```sh
flutter doctor
flutter pub get
flutter run
```

For a small machine, start with one test worker. The [verification script](../tool/verify.sh) checks formatting, analysis and tests. This option skips APK packaging.

```sh
TEST_CONCURRENCY=1 bash tool/verify.sh --no-build
```

To work on the island importer, run the focused checks. They exercise the examples in the [file guide](../examples/README.md), a Christmas overlap, a BS anniversary, launcher privacy and backup restoration.

```sh
flutter test --no-pub -j 1 test/island_studio_test.dart test/overview_screen_test.dart test/app_backup_test.dart
```

In **Settings → Appearance → Vibration and volume**, adjust the vibration strength and receipt volume. Release a slider to try it. Android starts with **Direct pulses** unless you have already picked a mode. Try **Test two pulses** both ways. Android controls touch vibration in both modes, so check the phone’s touch feedback setting if it stays quiet.

Follow the [launcher checklist](home_widget_manual_checklist.md) for resizing and privacy checks.

## Verify the offline map

The [road packer](../tool/pack_road_cells.py) keeps the original coordinates, line order, access modes, road ranks and UTF-8 labels. Each NR2 cell stores differences from a predicted step on each axis. The [reader](../lib/services/road_cell.dart) uses the same integer arithmetic and a 2 KiB lookup table. It also reads the gzip cells shipped in v2.0.0. The app loads cells on demand, caching at most three files of about 640 KB each.

The historical road-pack comparison used an earlier private development snapshot; the packaged road data and verification tool remain available.

## Capture the Money plan and map walkthrough

The [release screen capture](../test/capture_refresh.dart) creates a temporary ledger and verifies the salary and Kitchen example in the [guide](guide.md#where-did-my-salary-go). It also renders the island options, shares a sample route, opens a draft place card and draws saved pins over the offline roads. The screenshots go in `build/refresh` unless you supply a different folder.

```sh
COMPANION_MONO="$(fc-match -f '%{file}' monospace)" flutter test --no-pub -j 1 test/capture_refresh.dart
```

## Refresh the screen gallery

Run the [sample walkthrough](../test/appearance_walkthrough_shots_test.dart) with an output folder. It uses temporary storage. On Linux, this command loads the local monospace face for the receipt. Set `COMPANION_MONO` to a font file on other systems.

```sh
export TMPDIR="$PWD/.verify-tmp"
mkdir -p "$TMPDIR"
COMPANION_MONO="$(fc-match -f '%{file}' monospace)" \
COMPANION_SHOTS="$TMPDIR/screens" \
flutter test --no-pub -j 1 test/appearance_walkthrough_shots_test.dart
```

In the current walkthrough, screen 98 shows Plan a purchase because Savings now has a single tab. To resume a partial export, set `COMPANION_FROM` to the number of the first image you need. The walkthrough still checks navigation from the beginning.

Review the new files before sharing them. Add `COMPANION_FEED=1` to record the receipt feeding through the printer in 50 ms steps. These samples show Flutter layouts. Test sound, vibration, location, launcher widgets and system dialogs on a device.

## Android updates

TBRN Carry v2.0.0 ships Android version 2.0.4 (4019). The publicly released Companion versions 1.0.0, 1.1.0 and 1.2.0 share the public release certificate. Some private test APKs use a different certificate and cannot be updated by the public APK.

Back up the data outside the app. Compare both certificates and use a higher version code. If Android reports a conflict, keep the existing app installed. Uninstalling can erase the only copy of the records.

Use the production key for distribution. A locally signed release can be optimised for testing without being suitable for distribution. Keep keys, signing properties, user backups and identifiable travel photos out of Git.

Keep your release keystore outside the repository. Create the ignored file `android/key.properties` with these entries, or point `ORG_GRADLE_PROJECT_tbrnSigningProperties` at a separate properties file.

```properties
storeFile=/absolute/path/to/release.jks
storePassword=<keystore password>
keyAlias=<release key alias>
keyPassword=<key password>
```

The [Android build file](../android/app/build.gradle.kts) checks the signing properties before packaging. Use the original signing key and the same application ID, `com.tbrnsb.daily_companion`. Choose a build number higher than the installed version, including earlier split APKs. The build below uses the version from [pubspec.yaml](../pubspec.yaml). Increment its build number before distributing an update.

```sh
flutter build apk --release --no-pub --target-platform android-arm,android-arm64,android-x64
bash tool/verify_apk_update.sh previous.apk build/app/outputs/flutter-apk/app-release.apk
bash tool/verify_receipt_scanner.sh build/app/outputs/flutter-apk/app-release.apk
```

Replace `previous.apk` with the actual earlier release file. For a separate ARM64-only build, the [release check](../tool/verify_arm64_release.sh) verifies the signer against the earlier APK, checks the package and version against this checkout, rejects a debuggable or mixed-architecture APK, tests the ZIP and prints the file checksum. For two older files, use the [update comparison](../tool/verify_apk_update.sh) alone. Neither check connects to a phone. If Android reports a package conflict, check these first. Uninstalling can erase the only copy of your records.

For a single Gradle pass that produces the universal APK and separate files for each CPU architecture, use the optional `companionUniversal` flag. This keeps the version code the same on each file. Before sharing, check the APKs in `build/app/outputs/apk/release/` against the previous build. Run only one build at a time on a small machine.

```sh
ORG_GRADLE_PROJECT_companionUniversal=true flutter build apk --release --no-pub --split-per-abi --target-platform android-arm,android-arm64,android-x64
```

### Receipt scanning on Android

Run the [scanner check](../tool/verify_receipt_scanner.sh) on the release APK. It inspects the compiled app for the three ML Kit constructors Android calls by name and the native library for each processor type. Flutter widget tests mock the Android channel and cannot detect missing constructors.

To test the full path, put a receipt with a subtotal, tax and grand total in a test phone’s gallery. Turn off the network. In **Transactions → Money out**, tap **Scan receipt** beside Details. Select the photo and check the total before you choose it. Edit the amount, then cancel. Confirm the ledger hasn’t changed. Repeat with **Money in** and save a sample entry on a test device.

### Before upgrading Flutter

The 4014 build warns that `file_picker`, `home_widget` and `share_plus` still apply the Kotlin Gradle plugin. Check their built-in Kotlin support when upgrading the Flutter toolchain. The local SDK also reported a metadata version mismatch. Align the Android command-line tools and SDK before the next toolchain upgrade.

## iPhone and iPad

The iOS target uses the same Flutter screens and local storage. The Android home screen widgets, launcher icon switching and receipt scanner are Android-only. Test background route recording and notification delivery on a physical phone.

On a Mac with Flutter 3.47.0, Xcode and CocoaPods installed, run the [device build](../tool/build_ios.sh) from the project root.

```sh
bash tool/build_ios.sh
```

The script checks the release binaries for ARM64 and writes an **unsigned** IPA to `build/ios/`. The [iOS build workflow](../.github/workflows/ios.yml) runs the same checks when the app version file, iOS project or build scripts change on `Carry-V2`.

To run on your own iPhone, open `ios/Runner.xcworkspace` in Xcode. In **Runner → Signing & Capabilities**, select your Apple team and a bundle identifier available to that team. Select your connected phone and run the app. The unsigned download requires signing before installation.

## Find your way through the code

![Data flow from the Flutter screens to local storage and the Android widget](architecture.png)

| Start here | Follow the data |
| --- | --- |
| [App entry](../lib/main.dart) | Startup, providers, lifecycle and tutorial |
| [Screens](../lib/screens/) and [widgets](../lib/widgets/) | Five tabs, shared controls and the [in-app manual](../lib/content/manual.dart) |
| [Providers](../lib/providers/) and [services](../lib/services/) | Ledger, trip state, local storage, reminders and [backup validation](../lib/services/app_backup_service.dart) |
| [Design files](../lib/models/island.dart) and [timing](../lib/models/island_timing.dart) | JSON validation, vector painting and local calendar rules |
| [Overview](../lib/screens/overview_screen.dart) and [At a glance](../lib/widgets/at_a_glance.dart) | The same scene selection for Flutter and the [Android launcher](../android/app/src/main/kotlin/com/tbrnsb/daily_companion/WidgetV7Board.kt) |
| [Tests](../test/) | Behaviour, layout checks, import examples and regression cases |

For a change to money, dates or storage, include a test with an older record. For a visual change, include a small-screen example in both brightness modes. Use sample data in screenshots and keep personal exports, keys and credentials out of commits.

[Back to TBRN Carry](../README.md) · [Documentation](README.md)

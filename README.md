<img align="right" src="assets/icons/gruvbox_colour.png" width="82" alt="TBRN Carry’s Gruvbox backpack icon">

# TBRN Carry

TBRN Carry was called **TBRN Companion** in v1. The app keeps your existing data when you update in place.

Keep a daily ledger and plan trips on your phone. You can split a bill with friends, pack for the weekend and see how much of your pay you can spend. You don’t need an account.

**[Download for Android (ARM64)](https://github.com/tbrnsb/TBRN-Carry/releases/download/v2.0.0/TBRN-Carry-v2.0.0-arm64.apk)** · [iPhone build](#iphone) · [What changed since 1.2](CHANGELOG.md) · [User guide](docs/guide.md)

<p align="center">
  <img src="docs/v2/overview.png" width="31%" alt="Overview with the month’s net and today’s agenda">
  <img src="docs/v2/transactions.png" width="31%" alt="Transactions with the monthly receipt and ledger">
  <img src="docs/v2/pack.png" width="31%" alt="Pack with a checklist and Everyday Essentials">
</p>

**Try the guided tour** in **Settings → Help → Tutorial**. You can practise recording a purchase, completing a journey or packing a bag with sample records. Leave the tour to return to your own data.

## Why I built it

Say I pay for the bus and you pick up lunch. By the time we add rooms and tickets, we have to go through the receipts again to work out who owes whom. I wanted a way to settle up without asking everyone to create an account.

I can record who paid as we go, then send the group a breakdown. When you pay me back, I tick off the transfer without counting it as income.

## Install TBRN Carry v2.0.0

### Android

[Download the ARM64 APK](https://github.com/tbrnsb/TBRN-Carry/releases/download/v2.0.0/TBRN-Carry-v2.0.0-arm64.apk) for 64-bit ARM phones running Android 7 or later. Android shows **2.0.4 (4019)** so it can update earlier Companion builds, including 2.0.3. This release includes [automatic backups](docs/guide.md#automatic-backup-on-android), [Money plan](docs/guide.md#where-did-my-salary-go), daily scenery and an optional saved-place timeline.

**Already using Companion?** Back up your data first. On v1, export your months as CSV. On v2, use **Settings → Data and backup → Back up all data**. Open the APK and choose **Update**. If Android reports a conflict, leave the app installed and [check the signing certificate](docs/development.md#android-updates). Some private test builds need a separate update.

[Earlier releases](https://github.com/tbrnsb/TBRN-Carry/releases) remain available. This current release targets ARM64.

### iPhone

[Build and sign from Xcode](docs/development.md#iphone-and-ipad) for iOS 15 or later. No signed iPhone download is included with this release. Receipt scanning and launcher widgets require Android.

### What’s safe to spend?

[Check a purchase against upcoming bills →](docs/guide.md#money)

You have Rs. 6,200. A pair of headphones costs Rs. 4,500. That leaves Rs. 1,700, but rent of Rs. 2,000 falls due before payday. In **Money plan → Plan a purchase** you can see the Rs. 300 shortfall before you buy.

The [Money plan walkthrough](docs/guide.md#where-did-my-salary-go) follows one salary from payday to a grocery bill.

### Make it yours

Pick a theme in **Settings → Appearance**. Choose your own category colours and icons, choose a card and matching map pin when saving a place, or hide amounts on your Android home screen. In **Money and dates**, switch between Gregorian and Bikram Sambat months.

Choose **Change every day** under **Overview islands** to rotate the scenery. To create a custom theme or an animated backdrop, open **Settings → Overview islands → Create your own**. You can copy a design prompt, import a JSON file and preview it before you apply it. [File formats and examples](examples/README.md) · [Saved place cards](examples/README.md#saved-place-cards)

### Your data

In **Settings → Data and backup**, save a full backup before switching phones. On Android, **Automatic backup** can keep one verified JSON file in a folder you choose. The first copy saves right away. Pick daily, weekly or monthly for the next one. Keep the folder private. Restoring a backup replaces the records on that phone.

For a custom spreadsheet, open [the sample CSV](docs/v2/ledger-example.csv) in Excel or Google Sheets. You can also export a month, add rows and check the import preview in TBRN Carry.

You choose which trips to share. Optional Place timeline keeps up to 200 visits on this phone while the app is open. Online map tiles, short Google Maps links and holiday updates use the internet. [What leaves your phone](docs/guide.md#privacy-and-backups)

## Run from source

Use Flutter 3.47.0 with a test phone or emulator. For Android, install the Android SDK and Java 17. For iOS, use a Mac with Xcode and CocoaPods.

```sh
flutter pub get
flutter run
```

[Build and test](docs/development.md) · [Documentation](docs/README.md) · [Release files](https://github.com/tbrnsb/TBRN-Carry/releases/tag/v2.0.0) · [MIT licence](LICENSE) · [Font licences](assets/fonts/OFL.txt) and [Doto](assets/fonts/Doto-OFL.txt)

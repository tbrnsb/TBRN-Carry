# When the Overview artwork changes

The artwork follows the device’s local calendar day. Selecting AD or BS changes the printed date. It never changes the holiday. A birthday takes priority, followed by scheduled custom artwork, celebrations and daily backdrops. When two designs overlap, tap the arrows beside the date and pick one for today. The choice applies to Overview and At a glance until midnight or the end of the event. See the [schedule examples](../examples/README.md). The dates under Settings → Overview islands are examples.

## Personal dates and artwork

In Calendar, select a date and tap the cake. The marker repeats on that month and day in the original AD or BS calendar, even after changing the display calendar. A year without that exact day has no occurrence. The marker stores no name or birth year and creates no ledger entry. Select the marked date and tap the cake again to remove it.

Christmas defaults to the snowy village. On December 25 the sleigh crosses when the animation starts during the first minute after local midnight. The gallery includes the sleigh on replay at any time. Snowfall ends after 5.4 seconds. Reduced motion shows the finished illustration.

The app starts with the selected A or B artwork for each occasion. Choose artwork in Settings → Overview islands. Birthday defaults to the cake, with balloons available as a second choice.

## Nepal

- The app converts the local day through the bundled Bikram Sambat calendar for Baishakh 1, Poush 15 and Magh 1. For Bisket Jatra it marks the [pole ceremony on the last day of Chaitra](https://english.ratopati.com/story/58804/fasting-begins-for-tongue-piercing-festival-in-bhaktapur). Month lengths can change.
- The separate annual table in [festival_calendar.dart](../lib/screens/overview/festival_calendar.dart) covers moving Nepali dates from January 2026 through the end of 2083 BS in April 2027. Dashain and Tihar use the holiday windows. Holi covers both the hills and the Terai. The artwork represents a celebration across its window and does not identify individual ritual days.
- Check the [2083 Nepal Rastra Bank calendar](https://www.nrb.org.np/contents/uploads/2026/03/Holiday-List-2083-English.pdf), [2083 public holiday notice summary](https://pradhanlaw.com/publications/list-of-public-holidays-2083-202627), [Nepali embassy notices](https://eg.nepalembassy.gov.np/pages/holidays/) and [2026 calendar](https://www.timeanddate.com/holidays/nepal/2026). National and local observance can differ.
- Both Eids use confirmed dates in Nepal for 2026 only. Check the announcements for [Eid al-Fitr](https://english.ratopati.com/story/54693/eid-ul-fitr-on-saturday-ministry-of-home-affairs-issues-notice) and [Eid al-Adha](https://theannapurnaexpress.com/story/64518/). Leave a future year unset until confirmation.

## Automatic updates for Nepal

Settings → Money and dates → Festival dates shows how many festivals are cached for the target BS year. **Check now** runs a single refresh even in manual mode. This setting affects Overview artwork only. It never edits the ledger, changes the date conversion used for money or creates a reminder.

- The app checks on launch, resume and when Overview crosses midnight. It checks at most weekly after success and retries a failed request the next day when the app is in use. A new BS year bypasses the interval. From Poush onward the app also looks for the next year's dates. There is no background service running while the app is closed.
- For 2084 BS onward, [Trisambat](https://trisambat.com/developers) provides a small annual file. The app requires both the year and each event to be marked verified, and checks the AD day against the BS year, month and day. An unpublished year is normal. The [2084 file](https://trisambat.com/api/v1/holidays/2084.json) was still provisional when this feature was built.
- [Google’s public Nepal calendar](https://calendar.google.com/calendar/ical/en.np%23holiday%40group.v.calendar.google.com/public/basic.ics) supplements missing events such as Sonam and Gyalpo Lhosar. It can supply Eid al-Fitr in early 2027, before the BS year changes. Only named, confirmed, single-day entries qualify. A publisher's confirmed status does not guarantee a government declaration. Google cannot replace an existing Trisambat date. For Dashain and Tihar, extra individual days from Google are included only if the lists overlap or Trisambat has no entry.
- The app stores only recognized occasions, civil dates, sources and refresh status in preferences. A correction replaces the dates for that source, year and festival. Empty or unavailable results preserve earlier dates. The app never shifts last year's lunar holidays forward. In a new year, a celebration without a published entry may be missing. Holiday breaks can have gaps when sources list only individual days.
- Sources are third parties and may change their coverage, identifiers or service terms. Trisambat currently documents BS calendar support through 2090. A new year in the same format requires no app release. A changed feed format, new festival artwork or a change to the underlying calendar rules may need a code update. Other countries’ moving holidays still use the separate table below.

## International dates

Western Easter uses Gregorian computus. Mardi Gras falls 47 days earlier. Thanksgiving uses the fourth Thursday of November in the US. Nowruz follows [the UN observance](https://mandates.un.org/mandate/A/RES/64/253). Other fixed dates recur every year.

The remaining annual entries cover 2026 and 2027. Reference calendars include the [UN calendar](https://digitallibrary.un.org/record/4080245/files/E_2025_47-EN.pdf), [Diwali in India](https://www.timeanddate.com/holidays/india/diwali), [Mid-Autumn Festival](https://www.timeanddate.com/holidays/china/mid-autumn-festival) and the [Munich opening ceremony](https://www.oktoberfest.de/en/information/events/oktoberfest-tapping-and-opening-ceremony). Hebrew holidays use daytime dates following the opening sunset. Check Hanukkah [2026](https://www.hebcal.com/holidays/chanukah-2026) and [2027](https://www.hebcal.com/holidays/chanukah-2027), and Yom Kippur [2026](https://www.hebcal.com/holidays/yom-kippur-2026) and [2027](https://www.hebcal.com/holidays/yom-kippur-2027).

## Maintaining the optional bundled fallback

1. Check the next official notice and later corrections. Match each BS date to its AD date and check inclusive start and end dates. Keep the source link here.
2. Add each confirmed local date range to the annual table as two YYYYMMDD integers and an occasion. Keep overlapping entries. Never copy a lunar date forward by a year.
3. Add examples for the opening, closing and neighboring days to [the festival tests](../test/festival_test.dart). Check both calendars and a collision. Run `flutter test --no-pub -j 1 test/festival_test.dart`.
4. Keep the fallback separate from automatic updates. If extending the Nepali table past 2083 BS, also update the coverage rule in `eligibleForUpdate`. Preview mode remains independent.

## Rebuilding the comparison

From the project root, use Flutter and Python 3. These commands capture the app with sample balances and package the screenshots and animation frames in an offline gallery. They never build or install the app.

```sh
flutter test --no-pub -j 1 --dart-define=FESTIVAL_PROOFS=true --dart-define=FESTIVAL_MOTION=true test/festival_test.dart
python3 tool/festivals/pack.py
```

Open `build/festivals/TBRN-Carry-Holiday-Edition.html` in a browser. Keep the adjacent `TBRN-Carry-Holiday-Edition.assets` folder beside the HTML file. The browser’s choices are separate from the preferences in the app. Use **My picks** to export the list.

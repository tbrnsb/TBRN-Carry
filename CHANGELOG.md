# TBRN Carry v2.0.0

TBRN Companion is now TBRN Carry. The Android version continues at **2.0.4 (4019)**. You’ll see the new name on your home screen, notifications, backups and shared trip reports. Existing backups still work.

[Download for Android (ARM64)](https://github.com/tbrnsb/TBRN-Carry/releases/download/v2.0.0/TBRN-Carry-v2.0.0-arm64.apk) · [iPhone build and signing](README.md#iphone) · [Updating from 1.2](#updating-from-12) · [Earlier releases](#earlier-releases)

If you last used [1.2.0](https://github.com/tbrnsb/TBRN-Carry/releases/tag/v1.2.0), you’ll notice a fifth tab. **Overview** opens in the centre, with your balance, upcoming payments and the trip you’re on. Your ledger sits on the left under **Transactions**. Look for **Trips** where you used to find Journey.

<p align="center">
  <img src="docs/v2/v1-ledger.png" width="31%" alt="The 1.2.0 ledger before updating">
  <img src="docs/v2/overview.png" width="31%" alt="The new Overview in 2.0">
  <img src="docs/v2/transactions.png" width="31%" alt="The 2.0 monthly receipt above the ledger">
</p>

*From left to right, Transactions in 1.2, Overview in 2.0 and the new ledger. These Android screenshots use sample records.*

## Android 2.0.3 · build 4018

- **Automatic backup** saves a checked copy to a folder you approve. Pick a daily, weekly or monthly schedule. [Set up a backup](docs/guide.md#automatic-backup-on-android).
- **Trips and packs** keep your original list when you discard a linked draft. The editors keep your work if a save fails. You can move a pack between trips or unlink it.
- **Scan receipt** offers another photo or manual entry when it cannot read a total. **Alerts** shows when Android has paused notifications and how to allow them.
- **Overview** waits for the first entry before showing Recent. Daily check-in highlights today and confirms a saved day. The printer uses each theme’s chosen receipt, or Classic if you prefer.

## Updating from 1.2

1. In 1.2, select a month and choose **Settings → Data actions → Export this month as CSV**. Repeat for any other months you need. Share a copy of each important group trip. Version 1.2 has no full backup.
2. Open [the Carry ARM64 APK](https://github.com/tbrnsb/TBRN-Carry/releases/download/v2.0.0/TBRN-Carry-v2.0.0-arm64.apk) on your phone. Choose **Update**. For a new installation, choose **Install**.
3. Check your totals and journeys. In **Settings → Data and backup**, choose **Back up all data**. Store that file somewhere private. You can restore a v2 backup on another v2 installation.

**If Android reports a package conflict, keep your current app installed.** The public 1.0, 1.1 and 1.2 releases share a signing certificate. Some private test builds use a different one. Check the [update guide](docs/development.md#android-updates) before you proceed.

## From a purchase to a monthly review

You could record income, set budgets and split trip expenses in 1.2. In 2.0 you can plan a payday before you spend it, set money aside for savings or investing and check a purchase against the bills still due.

- **Scan receipt** sits beside Details on Android. Take a photo or choose one from your gallery. Check the suggested total, tap it to fill the amount, then edit or save the entry. [Try a sample receipt](docs/v2/receipt-test.png) with a Rs. 565 total.
- **Transactions** opens with a receipt for the month. Save a new entry to run the printer. You can mute it and pick ivory or theme-coloured paper in Appearance.
- **Debts** sit behind the handshake. The badge counts unsettled payments. Link a payment you’ve recorded to clear the reminder without counting the money twice.
- **View insights** shows where the money went and when the balance changed. Tap a category to see its entries. In **Review**, trace a total to its records and export a monthly or annual PDF.

<p align="center">
  <img src="docs/v2/expense.png" width="31%" alt="An expense with Scan receipt at the right of Details">
  <img src="docs/v2/money-plan.png" width="31%" alt="Money plan">
  <img src="docs/v2/review.png" width="31%" alt="Monthly review">
</p>

## Take a trip

Open **Trips** to plan a route with stops, or return to a draft. You can attach a packing list before leaving, record a path and add photos or expenses at a stop. Replay a recorded journey at your own pace. Compare the GPS trace with a road match where offline coverage exists.

Choose **Journey book** for a picture to share, or share a trip file so a friend can import the expenses. Review names and addresses before sending. When someone reimburses you, tick the payment in the group summary to keep your income total intact.

<p align="center">
  <img src="docs/v2/trips.png" width="31%" alt="Trips with a planned journey">
  <img src="docs/v2/pack.png" width="31%" alt="Packing checklist on Pack">
  <img src="docs/v2/places.png" width="31%" alt="Saved places on the Places tab">
</p>

**Pack** now offers editable presets. Start with Everyday Essentials or save your own list for the next trip. In **Places**, pin a favourite, pick a background for its card and set a destination alert. You can save a place from a map link even when you’ve turned location access off.

## Dates, reminders and personal touches

- Switch to Bikram Sambat to follow Nepali month boundaries. Mark birthdays, choose event icons and keep due dates in the agenda.
- Choose a theme, make your own categories and set the scenery behind Overview. You can import [custom designs](examples/README.md), choose a schedule and control which celebrations appear.
- On Android, add widgets for the month, recent entries, spending trends, reminders, an active trip, a budget or a commute. Hide amounts before you pin a widget to a shared screen.
- Try **Settings → Help → Tutorial** to practise with separate records. You can replay a section without touching your own ledger.

[Read the user guide](docs/guide.md) · [Back to TBRN Carry](README.md)

## Earlier releases

## [1.2.0] - 2026-10-16

A feature release, and every one of the features is usable the moment it
ships: nothing here changes stored data, and every checklist, trip and
transaction written by 1.1.1 loads exactly as it did.

### Added

- **The journey sheet suggests the places you have already saved.** "Where are
  you starting?" and "Where are you going?" filter your saved places as you
  type, and a locate button fills either field with your current place — with
  a word on screen when there is no current place yet, instead of the silence
  it gave the first time.
- **A checklist can be saved as a preset.** "Save as preset", in the checklist's
  own menu, copies it into a reusable template — the packing list it came from
  stays exactly where it was, still linked to its trip.
- **Presets have a home on the Smart Packing screen.** They sit in their own
  "Presets" section below your real lists, with the item count and a way to
  delete one, so saving one never looks like the list vanished.
- **"Add from preset" folds a template into a new trip.** One pick brings the
  template's items into the packing list you are building, skipping anything
  you have already listed.
- **"Remind me" on the journey sheet sets a single reminder for the trip's
  start.** It opens on the planned start time when there is one; a time that
  has already passed today rolls to tomorrow rather than firing never; and the
  confirmation names the exact time — or says plainly that the reminder could
  not be set.

### Fixed

- **Reminders are scheduled in your own timezone, and fire once.** The
  scheduler never loaded the timezone database, so every time was quietly
  interpreted as UTC and a 10:00 reminder landed at the wrong hour; it also
  asked the OS to repeat the alert *daily*, so one trip's "leave now" never
  stopped. Reminders now load the zone data first, fire exactly once, and —
  if Android refuses the alarm because "Alarms & reminders" is off — say so
  plainly instead of promising an alert that was dropped.
- **The place screen's arrival-alert row was the odd one out.** It was the
  app's one remaining `SwitchListTile`: its label started 16 pixels left of
  every other row in the app, and its switch floated in the middle of a
  two-line block instead of sitting on the label it toggles. It now shares the
  geometry of every other settings row, locked by tests that measure against a
  real one.

## [1.1.1] - 2026-10-14

A bug-fix and small-features release. Nothing here breaks existing data: every
record written by 1.1.0 loads exactly as it did, and no storage format changed.

### Fixed

- **Notifications were dropped in silence on Android 13 and newer.** Those
  versions require an app to ask permission before it may show a notification,
  and the app never asked — so every arrival alert, trip reminder and budget
  alert was discarded by the system before it appeared, while the per-place
  toggle read ON the whole time. The permission is now requested, so an alert
  you can switch on is an alert that can reach you.
- **Turning on a place's alerts did not ask the phone for permission.** Only
  the Settings page ever put the request on screen, so a place switched on from
  its own screen could read enabled on a phone that had never been asked. The
  first switch-on now asks.
- **Settings could report a phone with notifications ON as "Off"** — and never
  looked again. The row read the permission once and kept that answer for as
  long as the screen stayed up, and a read that timed out was painted as a
  plain "Off", indistinguishable from alerts really being blocked. It now tells
  "Unknown" from "Off" and lets you check again.
- **A solo trip could never be made shared again.** The one control that could
  do it, "This trip is shared after all", sat inside the shared section — which
  drew nothing at all for a trip declared solo — so the flag set at creation
  could not be undone from anywhere in the app. A solo trip now gets that
  control.
- **The per-place notification switch did not redraw.** The tap was saved, but
  the switch kept showing its old state, so a place you had just turned ON
  still read OFF until something else redrew the screen.
- **"Clear packed items" deleted every ticked item with one mis-tap.** It was
  the only destructive action in the app that did not ask first, and it cannot
  be undone. It now asks.
- **Ending a trip whose id matched nothing ended whichever trip happened to be
  running.** A stale screen, a trip already ended elsewhere, or one deleted
  since could close an unrelated journey with no error and no undo. An id that
  matches nothing now ends nothing.
- **Deleting a trip did not promote another running trip.** The active-trip
  slot was merely cleared, so with another unfinished trip still on the list
  the app went quiet — no active card, no "Heading home?" prompt, no reminders
  — for a trip that was genuinely under way. The slot is recomputed now, and
  the other trip is picked up.
- **Income categories were still offered when adding an expense.** The first
  pass cleaned the pickers but not the history-derived "Recent" row, which
  brought its own mixed list to the top of the sheet — so a row could still be
  filed on the wrong half of the ledger by the shortest route on the screen.
- **The colour picker's "stops offering colours already in use" rule removed
  nothing.** The built-in colours and the swatch list did not overlap, so
  nothing was ever filtered out and the income and expense grids came out
  identical. The grid now differs by kind, and colour names no longer repeat —
  eleven colours were called "orange", and the swatch the palette calls amber
  was labelled "orange".
- **Journeys could not be deleted at all.** A trip you were finished with had
  no way off the phone.
- **A journey that owned a real checklist listed its items twice** — tickable
  on the trip's own screen, and again as untickable chips on the checklists
  list, where the same bag appeared packed in one place and not the other.
- **The checklist's per-item delete button had no accessible name**, four
  icon-only controls drew 40x40 hit boxes where 48x48 is the standard, and
  lists that reorder were rebuilt without keys — so items could jump when they
  moved.
- **A packing list typed while creating a journey never appeared in the Pack tab.**
  Items written while starting a trip were kept as plain text on the journey, with
  no ticks and no place in the Pack tab, and the trip's own "Pack for this trip"
  button stayed on screen for good — tapping it answered "Already packed for this
  trip" to someone who had never been able to tick anything. A journey created
  with items now gets a real checklist in the same breath as the journey.
- **Your own checklists sat below two decorative cards.** The location reminder and
  everyday essentials rendered above "All Checklists", so a packed journey looked
  like its list was missing. Your lists come first now.
- **A custom category saved as Income was offered when adding an Expense.** The
  two lists were flattened into one before the pickers ever saw them, so a row
  could be filed on the wrong half of the ledger — which then misreported the
  balance, the charts and every budget while looking right.
- **Renaming a category did not reach the transaction history.** Past transactions
  kept reading the old name while the picker offered the new one, and searching for
  the new name could not find the old rows. Categories now carry the names they
  were previously called, so history follows a rename. Nothing is rewritten and no
  transaction is migrated.
- **Adding a transaction could take ten seconds.** The save was queued behind a GPS
  fix and a proximity question. The row is written first and the coordinates
  backfilled, so the ledger updates immediately and a fix that never arrives costs
  only a missing pin.
- **Four palettes shipped a card tier identical to the page colour.** In Catppuccin
  Latte, Gruvbox, Solitude and Catppuccin Mocha, `surfaceMid` was the page colour
  itself, so the Budgets, Journeys and Active Journey cards rendered as nothing.
- **The same name could not be an expense category and an income category.** The
  second was silently refused, leaving the income side pointing at the expense
  record.
- **A running journey read as "0m".** Its duration only counted once the trip had
  ended, so every active trip showed a precise-looking wrong answer and the running
  total across journeys under-reported by however long you had been away.

### Added

- **"Heading home?"** Replaces "Complete journey". It walks your packing list,
  lets you tick it off, and ends the trip — blocked while anything is unticked,
  with an explicit "End anyway" rather than a silently disabled button.
- **Journey durations count up while a trip is open**, and read in days, so a
  week is "7d 2h" rather than "168h 0m".
- **A journey can be declared solo** at creation. The shared block does not
  disappear — it draws its "Shared" header with "Solo" beside it, one line
  saying there is nothing to split and nobody to add, and the single control
  "This trip is shared after all", which turns sharing back on. What stays
  hidden is the roster, the add field and the splitting UI, because those
  belong to a trip that is going to be shared. The start-trip checkbox reads
  "Nobody to add, nothing to split."
- **Arrival notifications, per saved place.** You are told when you reach a place,
  at a 1 km radius rather than the place's own tighter one. On by default, and
  switchable per place.
- **A Settings row that says whether the phone will show this app's alerts.**
  It reads the permission rather than assuming it, and when alerts are blocked
  it opens the system settings page — the only place they can be switched back
  on.
- **"Where to?" on a travel expense.** Free text, so a taxi fare can name a
  destination you never saved as a place — which is what makes "what did getting
  to Riverside cost" answerable.
- **A journey's start time can be corrected.** A trip planned for nine that left
  at eleven was wrong for good, with no way to tell it apart from one that really
  did leave at nine.
- **The custom category colour picker stops offering colours already in use** —
  any built-in of that kind, and any other custom category of that kind. The same
  colour is still allowed on income and expense, since those are separate charts.

### Removed

- **The packing suggestions.** They matched the destination against a keyword
  list, so a trip called "Riverside" matched nothing and received the same eight
  generic items every unrecognised name received. They also rendered above your
  own list, which is part of why a packed trip looked unpacked.

## [1.1.0] - 2026-10-04

Nothing in this release breaks your existing data. Every record written by 1.0.0
loads exactly as it did, and the app's storage format is unchanged.

### Added

- **Every transaction now remembers where you were.** Latitude, longitude and the
  time the reading was taken are saved with the transaction — whether or not you
  have ever named that spot.
- **Income records its location too.** Money arriving somewhere is recorded the
  same way money leaving it is. Before this, only expenses carried a position, so
  a place you were paid at was invisible to everything that reads a location.
- **"Are you at [place]?"** When a transaction lands inside the radius of a place
  you have saved, the app asks whether to link it. Say yes and the two are
  counted together; say no and it keeps its own coordinates, and you are not
  asked again about that place for a while.
- **"You have been spending here a lot."** After four transactions near a spot you
  have not named, the app offers to save it as a place. It opens the same Add
  Place form you already know, with the coordinates filled in — you are only asked
  what to call it.
- **Saved places have a screen of their own.** Tapping a place shows how many
  transactions happened there, how much you spent and received, a breakdown by
  category, and the full history — each row opens the transaction.
- **Everything links to everything.** Tap a place name on a transaction to see
  everything recorded there. Tap a journey to open the trip. The history on a
  place opens the transaction. Previously those names were text and led nowhere.
- **Open in Maps from a transaction**, for any transaction that carries a
  position.
- **Twenty themes across four families**, up from a handful — including a full
  Gruvbox palette with its own second accent colour.
- **Budget periods.** A limit per category and per trip, each over a week, a
  month, or a year.
- **Search has its own screen**, filtering by description text, amount range and
  category.
- **Trash.** Deleting a transaction is now reversible.
- **CSV import**, the reverse of the export already in Settings. Rows are
  previewed before anything is added.

### Fixed

- **"Open in maps" never worked on Android 11 or newer.** The app had not told
  Android which map schemes it wanted to use, so the system refused to say which
  apps could handle them. It reported "no maps app found" on a phone with Google
  Maps sitting on it.
- **A place with an ampersand in its name lost its label** on the map pin. The
  name was pasted into the link without escaping, so a place called "Cafe & Bar"
  arrived with only "Cafe " on it.
- **Transactions were recording no location at all on most phones.** The reading
  required the "Allow all the time" permission, but Android's normal grant is
  "Allow while using the app" — so on the great majority of devices the capture
  quietly did nothing. This is why places had nothing recorded against them.
- **Custom income categories could not be chosen.** They were saved correctly, but
  the income form only ever listed the six built-in categories, so a category you
  had added in Settings simply was not there to pick.
- **"You have been spending here a lot" never appeared.** It was counting
  distinct *days* rather than transactions, so five expenses recorded in one
  sitting counted as a single day against a threshold of four.
- **An unrelated filter could silence that prompt.** Leaving "Income" selected
  hid every expense from the count, and picking a day in the calendar narrowed the
  count to that day — either stopped the prompt appearing, with no visible reason.
- **The heatmap had no weekday labels.** Seven columns of coloured squares with
  nothing to say which was Monday was a texture, not a calendar.
- **Chart pages could draw over their own headings** at larger text sizes, and
  the running balance chart left a gap underneath.
- **The Settings page had three different row heights**, so it never looked like
  one list.
- **Search results could get stuck.** Search for something that matched nothing,
  then go back, and the transaction list stayed empty with no way to undo it.
- **Category colours looked pasted on.** They were tuned against a single light
  palette and looked wrong on the others. They are now re-derived for whichever
  surface they are drawn on, and the closest pair of greens was pulled apart so
  Gear and Freelance can be told apart.

## [1.0.0] - 2026-10-02

### Added

- Shared trip expenses. One payer fronts a cost, everyone shares it, and the app
  works out the fewest payments that settle the trip up.
- Income and expense transactions, in categories you can add to or name yourself.
- Packing checklists, with suggestions based on where you are going.
- Local storage with Hive. No account, no server, no sync.
- CSV export, from Settings.

### Fixed

- The calendar shows the month you are actually looking at.
- A day in the past can be picked.
- Charts no longer leave an empty gap underneath them.
- The bottom dock follows the palette you pick, instead of staying on one theme.

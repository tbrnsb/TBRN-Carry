# The practice tour

On a fresh install, finishing appearance setup opens the practice tour. It
starts with Around the app, followed by Transactions, Journey, Pack and Settings. Each mission
spotlights a real control on a real screen, waits for you to use it, then moves
to the next control. Tap Next after reading a tip. When the tour asks you to do something, tap the highlighted control.

Everything the tour creates is practice data. It is thrown away when the
mission ends, so the tour can use the same forms and buttons as the rest of the
app without touching your records.

## First run

Choose a theme or keep the defaults to enter the first tutorial step.

- **Next** advances explain-only steps. The last step of Around the app starts
  Transactions directly. The remaining sections show a completion card.
- **Skip section** starts the next section without marking the current one
  complete.
- **Skip tutorial** returns to the app. Help can replay the tour or an individual
  section.

Returning installs open normally. The startup check uses saved app data and
user settings, the appearance setup marker and previous tour history.

## The missions

The [tour steps](../lib/tutorial/tutorial_steps.dart) contain the wording and the controls each mission uses.

### Around the app

Five explain-only steps, one per dock tab.

| Step | Title |
|---|---|
| 1 | Transactions |
| 2 | Trips |
| 3 | Overview |
| 4 | Pack |
| 5 | Places |

The last Next opens Transactions.

### Transactions

| Step | Action |
|---|---|
| 1 | Open Transactions |
| 2 | Your money at a glance (Next) |
| 3 | Tap + to add an expense |
| 4 | Tap Money out |
| 5 | Tap Save expense |
| 6 | Open When it changed |
| 7 | Open Where it went |
| 8 | Receipt and scenery settings (Next) |

The last step points to Appearance and Overview islands. Choose Journey to continue or Done to leave practice. Your own ledger stays separate.

The expense sheet opens with practice values already filled in, so Save is a
real tap and not a blank form.

### Journey

| Step | Action |
|---|---|
| 1 | Open Trips |
| 2 | Open Goa |
| 3 | Tap Start now |
| 4 | Mark arrived |
| 5 | Tap Complete |

Use the destination to mark arrival after starting the trip. On completion you can continue with Pack.

### Pack

| Step | Action |
|---|---|
| 1 | Open Pack |
| 2 | Tap New pack |
| 3 | Name your pack |
| 4 | Add one item |
| 5 | Link the trip |
| 6 | Pick the trip |
| 7 | Create the pack |
| 8 | Open your pack |
| 9 | Tick it off |

Next opens Settings.

### Settings

1. Tap the gear. Practice opens the full list so each target has a fixed location.
2. Review Widgets and tap Next.
3. Open Categories to finish the tour.

Outside practice, the gear opens the topic directory. Search from the top of
the page, tap the Appearance pass or choose All settings for the full list.

## What practice only means

A practice session opens a second storage instance. It uses the same Hive
directory as the real one, with a `practice_` prefix on every box name. The
three providers that can write during a mission, transactions, journeys and
checklists, are mounted over that instance. Nothing else is redirected.

The guarantees that follow from this:

- Real records and totals are not read into the practice screens and are not
  changed by them.
- A backup reads the real boxes only. Practice rows never reach a backup file.
- Notifications and reminders are suppressed while a practice session is open.
- GPS and place capture are gated off while a practice session is open.
- Android home widgets are not refreshed from practice data.
- The custom category registry is not republished or migrated by practice data.
- The practice boxes are emptied when the mission ends through Done, Next or
  Skip.
- If the app dies mid-mission, the `tutorial.v1.session_open` marker makes the
  next launch empty the practice boxes before anything is shown.

Tour progress is not saved. A killed app does not resume in the middle of a
mission. The next launch opens the app normally.

## Try the controls

Open **Settings → Help → Tutorial → Try the controls** for five short examples. Print a sample coffee receipt, settle a repayment, change a payday icon, choose a landscape and try a place card. These examples run in a [separate sheet](../lib/screens/settings/practice_controls.dart). The sheet holds its own choices and print counter. Closing it discards them. The sample printer stays silent.

## Replay from Help

Three chapters in Help carry a Try it action: Recording money, Journeys and
Packing. Tapping it pops back to Home and starts that one mission from the real
Home screen. The mission runs once and ends with the same complete card.

A replay also opens a practice session, so every guarantee above applies.

If a tour is already on screen, Try it shows "Finish this tour first." and
leaves the running mission where it is.

## Keys and resetting

The tour stores only four preferences.

| Key | Type | Meaning |
|---|---|---|
| `tutorial.v1.prompt_dismissed` | bool | The first-run tour started or the legacy prompt was answered. |
| `tutorial.v1.completed` | list of strings | Mission ids that reached the complete card. |
| `tutorial.v1.last_mission` | string | The last mission started or finished. Diagnostics only. |
| `tutorial.v1.session_open` | bool | Present only while a practice session is open. |

Practice data lives in the prefixed Hive boxes, not in these keys. Clearing the
keys alone does not create records and does not delete any.

To clear saved tour progress, choose Reset tour in Help. Use Replay tour or a
chapter's Try it action to practice again.

## Accessibility and edge cases

- Steps name a control, not a coordinate. Rotating the device, opening the
  keyboard or changing the text scale re-resolves the control without an edit.
- The bubble is a live region and reads as "Step N of M: title. body". The
  practice badge, the section name and counter, and the Skip action stay
  visible. Explain-only steps also show Next.
- At 1.6x text, the instruction scrolls inside 42% of the usable height. The
  header and Skip do not scroll away.
- With the keyboard open, the bubble is positioned above the keyboard and Skip
  stays reachable.
- If a control is missing, one of two fallbacks is shown. A step with a Home tab
  gets Show me and Skip. A step inside a modal gets one line of recovery advice
  and Skip.
- The back arrow is always tappable. Every other point outside the spotlit
  control is blocked while the scrim is up.
- Skip is available in every phase, including the complete card and both
  fallbacks.

## Tests

Check the sample sheet, then compare tutorial screens with the saved images.

```sh
flutter test --no-pub -j 1 test/practice_controls_test.dart test/tutorial_golden_test.dart
```

Review the differences before updating any reference image. The test uses fixed pages and fonts, including a 1.6× text setting for Transactions.

The rest of the tour's tests:

```bash
flutter test test/tutorial_isolation_test.dart
flutter test test/tutorial_controller_test.dart test/tutorial_first_run_test.dart
flutter test test/tutorial_provider_init_test.dart
flutter test test/tutorial_missions_test.dart
flutter test test/tutorial_overlay_test.dart test/tutorial_help_test.dart
```

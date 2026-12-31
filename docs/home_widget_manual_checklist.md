# Home widget — manual device checklist

The widgets are RemoteViews, so Flutter widget tests cannot lay them out. The
snapshot, the renderer and the cache are unit-tested; the launcher behaviour
below is **NOT VERIFIED** unless it was run on a device or emulator and the
result recorded here.

## At a glance

- [ ] Upgrade an installation with the old Month widget. Confirm its placement is retained and it opens Overview.
- [ ] Open Settings → Widgets. Check the gallery immediately shows the current island and preserves global privacy.
- [ ] Resize from one to four columns and rows. Short tiles show the date. Larger tiles show the net and, where applicable, the secondary balance.
- [ ] Compare the preview with a placed widget in dark and light mode. Check that the illustration has no outline, the card corners are intact and the caption fits.
- [ ] Turn on Hide money for At a glance alone, then check global privacy. Use TalkBack to confirm hidden values are absent from the spoken description.
- [ ] Try the two [sample designs](../examples/README.md). Hide a celebration, pick another variant and check the next refresh.
- [ ] Pick Mountains · day and night. Add a timed island for 11:30 am to 1:15 pm on a day without a celebration. Check the morning landscape, the imported illustration at noon and the evening landscape after 7 pm. Allow a launcher refresh after each boundary.
- [ ] Repeat with a 7 pm to 1:15 am scene. Check that the next sunrise still appears and Hide money keeps the caption and amounts out of TalkBack.
- [ ] Cross Poush 1 with the app closed. The widget should advance on the next launcher update. Check that the previous month’s balance is absent until the app refreshes.
- [ ] After eight days without refreshing, look for plain scenery with the weekday. Reopening the app should replenish the scene schedule.

## Money widget

- [ ] Add the Money widget from the launcher's widget picker.
- [ ] Balance matches the app's all-time `income − expenses` (my ledger only).
- [ ] Cash / Online / Other split matches this month's expenses.
- [ ] Donut shows this month's In and Out totals.
- [ ] Sparkline shows the last 30 days of running balance.
- [ ] The five rows are the newest five live transactions, with category dots.
- [ ] `Add expense` opens the expense form directly (not the Expense/Income chooser).
- [ ] Back from the form returns to the home screen, and the widget refreshes.

## Journey widget

- [ ] Add the Journey widget.
- [ ] With no active journey it says `No active journey` and hides the rows.
- [ ] With a running trip it shows destination, dates, spend, pack progress and next stop.
- [ ] The five checklist rows match the trip's checklist, with ✓ for packed.
- [ ] `Open journey` opens that trip's detail screen, not a blank screen.

## Refresh and privacy

- [ ] Adding, editing or deleting a transaction refreshes the widget.
- [ ] Starting, changing or completing a journey refreshes it.
- [ ] Ticking a checklist item refreshes it.
- [ ] Changing the palette or brightness refreshes the colours on the next update.
- [ ] Killing the app leaves the last snapshot visible, with its updated time.
- [ ] Turning on `Hide amounts on home widget` replaces money with `••••` and
      leaves descriptions, categories and checklist names visible.
- [ ] Turning it off restores the amounts.

## Build

- [ ] `flutter build apk --debug` passes.
- [ ] The widget receivers appear in the launcher's widget picker.
- [ ] A 2×2 resize does not clip a section; the recommended sizes are 4×4
      (Money) and 4×3 (Journey).

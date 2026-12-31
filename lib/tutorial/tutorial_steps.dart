import 'package:flutter/foundation.dart';

import 'package:daily_companion/models/index.dart';

/// One spotlit control, a short title, a plain explanation, and the real action
/// that moves an action step on.
@immutable
class TutorialStep {
  const TutorialStep({
    required this.id,
    required this.target,
    required this.text,
    required this.body,
    required this.signal,
    required this.recoveryTab,
    this.recoveryHint,
    this.reopenStepId,
    this.acceptsText = false,
  });

  final String id;

  /// The registry name of the control this step spotlights.
  final String target;

  /// At most six words: the step's title, and the only instruction on screen.
  final String text;

  /// One or two plain sentences: what this is and why, at most 25 words.
  final String body;

  /// The action signal that advances this step. Null for a next-only step,
  /// which advances from the bubble's Next button instead.
  final String? signal;

  /// Whether this step only explains its target and advances with Next.
  bool get nextOnly => signal == null;

  /// The Home destination that recovers this step when its control is gone.
  /// Null for a control inside a route that closes (a sheet or a picker).
  final int? recoveryTab;

  /// An earlier step to rewind to when this step's control disappears with its
  /// route.
  ///
  /// A modal step cannot be reopened with its state intact, but it can be
  /// walked back: after the user closes the sheet, the tour returns to the
  /// control that opened it (the + button, the trip row) instead of leaving a
  /// hint the scrim makes unactable. Null means [recoveryTab]/[recoveryHint]
  /// handle recovery.
  final String? reopenStepId;

  /// One line shown when [recoveryTab] is null and [reopenStepId] is null.
  final String? recoveryHint;

  /// Whether this step's control is a text field the user types into.
  ///
  /// Focus containment behind the scrim would also make the field itself
  /// un-focusable, so these few steps keep traversal open while their own
  /// screen reader tree is still excluded.
  final bool acceptsText;

  bool get isModal => recoveryTab == null;
}

/// A mission and the copy its complete card shows.
@immutable
class TutorialMission {
  const TutorialMission({
    required this.id,
    required this.label,
    required this.completeTitle,
    required this.completeBody,
    required this.steps,
    this.nextMissionId,
    this.autoNext = false,
  });

  final String id;

  /// The section name the bubble header shows, e.g. "Around the app".
  final String label;

  final String completeTitle;
  final String completeBody;
  final List<TutorialStep> steps;

  /// The mission the prompt's Start chain moves to next. Null for the last one,
  /// and ignored by a Help start.
  final String? nextMissionId;

  /// Whether the prompt chain leaves this mission for [nextMissionId] as soon
  /// as its last Next is pressed, without showing a complete card. The Around
  /// the app warm-up uses this to run straight into Money.
  final bool autoNext;

  TutorialMission? get nextMission => TutorialMissions.byId(nextMissionId);
}

/// The data a Money mission hands the expense sheet so Save is a real tap and
/// not a blank form.
@immutable
class ExpensePrefill {
  const ExpensePrefill({
    this.amount = 250,
    this.category = ExpenseCategory.food,
    this.description = 'Practice coffee',
  });

  final double amount;
  final ExpenseCategory category;
  final String description;
}

/// The Around the app warm-up and the four missions, in the order the prompt
/// chains them.
///
/// Data only. Targets and signals stay literal here so the source scan in the
/// mission tests can prove every signal is named by a step and every step's
/// signal exists at exactly one call site.
class TutorialMissions {
  TutorialMissions._();

  static const String aroundId = 'around';
  static const String moneyId = 'money';
  static const String journeyId = 'journey';
  static const String packId = 'pack';
  static const String settingsId = 'settings';

  static const TutorialMission around = TutorialMission(
    id: aroundId,
    label: 'Around the app',
    completeTitle: 'You’ve seen all five tabs',
    completeBody: 'Start with a sample purchase, then check where it appears.',
    nextMissionId: moneyId,
    autoNext: true,
    steps: [
      TutorialStep(
        id: 'around.transactions',
        target: 'nav.money',
        text: 'Transactions',
        body: 'Log money in and out. Open Money plan to set a spending limit for a category.',
        signal: null,
        recoveryTab: 0,
      ),
      TutorialStep(
        id: 'around.trips',
        target: 'nav.trips',
        text: 'Trips',
        body: 'Record a route and stops. On a shared trip, you can split the costs with friends.',
        signal: null,
        recoveryTab: 1,
      ),
      TutorialStep(
        id: 'around.overview',
        target: 'nav.overview',
        text: 'Overview',
        body: 'Check your balance and today’s agenda. Tap the date to open the calendar.',
        signal: null,
        recoveryTab: 2,
      ),
      TutorialStep(
        id: 'around.pack',
        target: 'nav.pack',
        text: 'Pack',
        body: 'Make a checklist for a trip. Tap the remaining count to see what you still need.',
        signal: null,
        recoveryTab: 3,
      ),
      TutorialStep(
        id: 'around.places',
        target: 'nav.places',
        text: 'Places',
        body: 'Save a place with its own icon. You’ll see that pin on the map.',
        signal: null,
        recoveryTab: 4,
      ),
    ],
  );

  static const TutorialMission money = TutorialMission(
    id: moneyId,
    label: 'Transactions',
    completeTitle: 'You found the coffee',
    completeBody: 'You can check purchases by date or category. Your own ledger stays separate.',
    nextMissionId: journeyId,
    steps: [
      TutorialStep(
        id: 'money.tab',
        target: 'nav.money',
        text: 'Open Transactions',
        body: 'Try a coffee purchase with sample money. You’ll find it in two charts.',
        signal: 'nav.money',
        recoveryTab: 0,
      ),
      TutorialStep(
        id: 'money.summary',
        target: 'money.summary',
        text: 'Your money at a glance',
        body: 'Check this month’s income and spending. You’ll see a new total after you save the coffee.',
        signal: null,
        recoveryTab: 0,
      ),
      TutorialStep(
        id: 'money.add',
        target: 'transactions.add',
        text: 'Tap + to add an expense',
        body: 'Use this button for both purchases and income.',
        signal: 'money.addOpened',
        recoveryTab: 0,
      ),
      TutorialStep(
        id: 'money.out',
        target: 'expense.out',
        text: 'Tap Money out',
        body: 'Choose Money out for a purchase. Choose Money in for a payment you receive.',
        signal: 'money.expenseChosen',
        recoveryTab: null,
        reopenStepId: 'money.add',
      ),
      TutorialStep(
        id: 'money.save',
        target: 'expense.save',
        text: 'Tap Save expense',
        body: 'Check the sample amount and Food category. Your own ledger stays separate.',
        signal: 'money.expenseSaved',
        recoveryTab: null,
        reopenStepId: 'money.add',
      ),
      TutorialStep(
        id: 'money.when',
        target: 'charts.tabWhen',
        text: 'Open When it changed',
        body: 'Look for today’s bar. It includes the coffee you just logged.',
        signal: 'money.whenOpened',
        recoveryTab: 0,
      ),
      TutorialStep(
        id: 'money.where',
        target: 'charts.tabWhere',
        text: 'Open Where it went',
        body: 'Find Food to see how much you spent on meals and drinks.',
        signal: 'money.whereOpened',
        recoveryTab: 0,
      ),
      TutorialStep(
        id: 'money.makeItYours',
        target: 'settings.open',
        text: 'Receipt and scenery settings',
        body: 'Choose Classic or Match theme in Appearance → Receipt style. Pick your scenery in Overview islands.',
        signal: null,
        recoveryTab: 0,
      ),
    ],
  );

  static const TutorialMission journey = TutorialMission(
    id: journeyId,
    label: 'Journey',
    completeTitle: 'You reached Goa',
    completeBody: 'You recorded when you left Home and arrived in Goa.',
    nextMissionId: packId,
    steps: [
      TutorialStep(
        id: 'journey.tab',
        target: 'nav.trips',
        text: 'Open Trips',
        body: 'Try the sample trip from Home to Goa.',
        signal: 'nav.trips',
        recoveryTab: 1,
      ),
      TutorialStep(
        id: 'journey.card',
        target: 'journeys.upcomingCard',
        text: 'Open Goa',
        body: 'Select the upcoming trip to see its stops.',
        signal: 'journey.opened',
        recoveryTab: 1,
      ),
      TutorialStep(
        id: 'journey.start',
        target: 'journey.startNow',
        text: 'Tap Start now',
        body: 'Start the journey as you leave Home.',
        signal: 'journey.started',
        recoveryTab: 1,
      ),
      TutorialStep(
        id: 'journey.goa',
        target: 'journey.arriveNext',
        text: 'Mark arrived',
        body: 'You’ve reached Goa. Mark your arrival to record the time.',
        signal: 'journey.goaArrived',
        recoveryTab: 1,
      ),
      TutorialStep(
        id: 'journey.complete',
        target: 'journey.confirmComplete',
        text: 'Tap Complete',
        body: 'Finish the journey to see your travel time and costs.',
        signal: 'journey.completed',
        recoveryTab: null,
      ),
    ],
  );

  static const TutorialMission pack = TutorialMission(
    id: packId,
    label: 'Pack',
    completeTitle: 'You packed your first item',
    completeBody: 'Open a trip to find its linked packing list.',
    nextMissionId: settingsId,
    steps: [
      TutorialStep(
        id: 'pack.tab',
        target: 'nav.pack',
        text: 'Open Pack',
        body: 'Make a packing list for Goa.',
        signal: 'nav.pack',
        recoveryTab: 3,
      ),
      TutorialStep(
        id: 'pack.new',
        target: 'pack.emptyAdd',
        text: 'Tap New pack',
        body: 'Create a list for this trip.',
        signal: 'pack.formOpened',
        recoveryTab: 3,
      ),
      TutorialStep(
        id: 'pack.name',
        target: 'pack.name',
        text: 'Name your pack',
        body: 'Try “Weekend bag” or use your own name.',
        signal: 'pack.named',
        recoveryTab: 3,
        acceptsText: true,
      ),
      TutorialStep(
        id: 'pack.item',
        target: 'pack.itemRow',
        text: 'Add one item',
        body: 'Type “Charger” and add it to your list.',
        signal: 'pack.itemAdded',
        recoveryTab: 3,
        acceptsText: true,
      ),
      TutorialStep(
        id: 'pack.link',
        target: 'pack.linkRow',
        text: 'Link the trip',
        body: 'Choose a journey so you can open this list from the trip.',
        signal: 'pack.linkOpened',
        recoveryTab: 3,
      ),
      TutorialStep(
        id: 'pack.trip',
        target: 'pack.journeyOption',
        text: 'Pick the trip',
        body: 'Select the Goa trip.',
        signal: 'pack.journeyLinked',
        recoveryTab: null,
        reopenStepId: 'pack.link',
      ),
      TutorialStep(
        id: 'pack.save',
        target: 'pack.save',
        text: 'Create the pack',
        body: 'Save your list to return to Pack.',
        signal: 'pack.saved',
        recoveryTab: 3,
      ),
      TutorialStep(
        id: 'pack.open',
        target: 'pack.card',
        text: 'Open your pack',
        body: 'Open your new list to check what you still need.',
        signal: 'pack.opened',
        recoveryTab: 3,
      ),
      TutorialStep(
        id: 'pack.tick',
        target: 'pack.itemTick',
        text: 'Tick it off',
        body: 'Tap the item after you pack it. Tap again to undo.',
        signal: 'pack.itemTicked',
        recoveryTab: 3,
      ),
    ],
  );

  static const TutorialMission settings = TutorialMission(
    id: settingsId,
    label: 'Settings',
    completeTitle: 'You finished the tour',
    completeBody:
        'To practise again, open Settings → How this works → Tutorial.',
    steps: [
      TutorialStep(
        id: 'settings.open',
        target: 'settings.open',
        text: 'Open Settings',
        body: 'Use the gear to open All settings.',
        signal: 'settings.open',
        recoveryTab: 2,
      ),
      TutorialStep(
        id: 'settings.widgets',
        target: 'settings.widgets',
        text: 'Widgets',
        body: 'On Android, you can add a budget or a favourite route to your home screen.',
        // Next-only; Next advances to Categories on the Settings route while
        // the row itself opens the Widgets page. The row lives on the pushed
        // Settings route, not on any Home tab, so a tab fallback would claim it
        // is on Overview and loop. Rewind to the gear that opened Settings
        // instead; that step's own recovery is Overview, which works.
        signal: null,
        recoveryTab: null,
        reopenStepId: 'settings.open',
      ),
      TutorialStep(
        id: 'settings.categories',
        target: 'settings.categories',
        text: 'Categories',
        body: 'Open Categories to see your spending or add a custom category.',
        signal: 'settings.categories',
        recoveryTab: 2,
      ),
    ],
  );

  static const List<TutorialMission> all = [
    around,
    money,
    journey,
    pack,
    settings,
  ];

  static TutorialMission? byId(String? id) {
    if (id == null) return null;
    for (final mission in all) {
      if (mission.id == id) return mission;
    }
    return null;
  }
}

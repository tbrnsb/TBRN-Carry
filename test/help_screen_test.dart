import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/content/manual.dart';
import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_card.dart';
import 'package:daily_companion/widgets/app_section.dart';
import 'package:daily_companion/widgets/edition.dart';

import 'test_viewports.dart';

/// The manual: four flat groups, no numbers or leading icons, nothing open on
/// arrival, one Tertiary action per chapter that has a screen, and a check for
/// the chapters that action has taken you into.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Widget app() => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.darkFor(AppPalette.solitude),
    home: const HelpScreen(),
  );

  /// The chapter row, not the Tutorial card's section button.
  ///
  /// A card label and a chapter can share a word ("Journeys"). The card is not
  /// a chapter: scoping through the ExpansionTile keeps the manual assertions
  /// about the manual.
  Finder chapter(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(ExpansionTile));

  Finder groupHeading(String title) =>
      find.descendant(of: find.byType(AppSection), matching: find.text(title));

  Future<void> showTutorial(WidgetTester tester) async {
    if (!isDaypass) {
      await tester.tap(find.byTooltip('Practice tour'));
      await settle(tester);
    }
  }

  testWidgets('the guide is four groups in order, with nothing expanded', (
    tester,
  ) async {
    // Lay out the full index, including the new chapters, for order checks.
    usePhoneLayout(tester, const Size(412, 4500));
    await tester.pumpWidget(app());
    await settle(tester);

    expect(find.text('How this works'), findsOneWidget);
    expect(find.byKey(const ValueKey('help-search')), findsOneWidget);

    // Four groups, in reading order. The data chapter is filed under tools;
    // "Your data" is a chapter now, not a fifth header.
    const groups = [
      'Start here',
      'Transactions',
      'Trips and packing',
      'Places and tools',
    ];
    double top(String text) => tester.getTopLeft(groupHeading(text)).dy;
    for (var i = 0; i < groups.length - 1; i++) {
      expect(
        top(groups[i]),
        lessThan(top(groups[i + 1])),
        reason: '${groups[i]} must come before ${groups[i + 1]}',
      );
    }
    expect(find.text('Your data'), findsOneWidget);

    // The intro under the search now says what the list is.
    expect(
      find.text(
        'A short guide to each part. Search for a task, or open a chapter.',
      ),
      findsOneWidget,
    );

    // NOTHING OPENS ON ITS OWN. The first chapter's body is not on screen
    // until the reader asks for it.
    expect(
      find.textContaining('Your money and trips live on this phone'),
      findsNothing,
    );
    for (final tile in tester.widgetList<ExpansionTile>(
      find.byType(ExpansionTile),
    )) {
      expect(tile.initiallyExpanded, isFalse);
    }
  });

  testWidgets('a closed chapter shows its summary under the title', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    final basics = appManual.firstWhere((s) => s.title == 'The basics');
    expect(
      find.text(basics.summary),
      findsOneWidget,
      reason: 'the closed row must say what the chapter is for',
    );
    final summary = tester.widget<Text>(find.text(basics.summary));
    expect(summary.maxLines, 2);

    // Opening takes the summary away and shows the body, as before.
    await tester.tap(find.text('The basics'));
    await settle(tester);
    expect(find.text(basics.summary), findsNothing);
    expect(
      find.textContaining('Your money and trips live on this phone'),
      findsOneWidget,
    );
  });

  testWidgets('Quick start is first and offers no fake action', (tester) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    final searchTop = tester
        .getTopLeft(find.byKey(const ValueKey('help-search')))
        .dy;
    final startHereTop = tester.getTopLeft(groupHeading('Start here')).dy;
    final card = find.byKey(const ValueKey('help-tutorial-card'));
    if (isDaypass) {
      expect(tester.getTopLeft(card).dy, lessThan(searchTop));
    } else {
      expect(find.byTooltip('Practice tour'), findsOneWidget);
    }
    expect(searchTop, lessThan(startHereTop));

    expect(find.text('Quick start'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Quick start')).dy,
      lessThan(tester.getTopLeft(find.text('The basics')).dy),
    );

    await tester.tap(find.text('Quick start'));
    await settle(tester);

    // Three short tasks, and no screen behind the chapter, so no Open.
    expect(find.textContaining('Open Transactions and tap +'), findsOneWidget);
    expect(
      find.textContaining('Start a trip with New journey'),
      findsOneWidget,
    );
    // Scope the no-action claim to the Quick start chapter. The Tutorial card
    // is outside it and legitimately owns the page's replay buttons.
    final quickStart = chapter('Quick start');
    expect(quickStart, findsOneWidget);
    expect(
      find.descendant(of: quickStart, matching: find.text('Open')),
      findsNothing,
    );
    expect(
      find.descendant(of: quickStart, matching: find.byType(AppButton)),
      findsNothing,
    );
    await showTutorial(tester);
    expect(find.byKey(const ValueKey('help-replay-full')), findsOneWidget);
  });

  testWidgets(
    'searching a word that only a summary carries finds the chapter',
    (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      await tester.pumpWidget(app());
      await settle(tester);

      // Derive the target instead of naming a word: the copywriter may change
      // the summaries, and this test is about the search index, not one string.
      (ManualSection, String)? hit;
      for (final section in appManual) {
        final titleAndBody = '${section.title} ${section.paragraphs.join(' ')}'
            .toLowerCase();
        for (final match in RegExp(
          r"[a-z]{5,}",
        ).allMatches(section.summary.toLowerCase())) {
          final word = match.group(0)!;
          if (!titleAndBody.contains(word)) {
            hit = (section, word);
            break;
          }
        }
        if (hit != null) break;
      }

      expect(
        hit,
        isNotNull,
        reason: 'no summary carries a word the body does not',
      );
      final (section, word) = hit!;

      await tester.enterText(find.byKey(const ValueKey('help-search')), word);
      await settle(tester);

      expect(
        chapter(section.title),
        findsOneWidget,
        reason: 'a summary word must find its chapter: "$word"',
      );
    },
  );

  testWidgets('the guide is capped at 760 and centred on a wide window', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(1200, 900));
    await tester.pumpWidget(app());
    await settle(tester);

    final guide = find.byKey(const ValueKey('help-guide'));
    expect(guide, findsOneWidget);

    final size = tester.getSize(guide);
    expect(size.width, lessThanOrEqualTo(760));
    expect(size.width, moreOrLessEquals(760, epsilon: 0.5));
    expect(
      tester.getCenter(guide).dx,
      moreOrLessEquals(600, epsilon: 0.5),
      reason: 'a wide window must centre the guide, not left-align it',
    );
    expect(find.byKey(const ValueKey('help-search')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chapters have no number, no leading icon and no card', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    // The manual's icon is not rendered, and no number replaces it.
    expect(find.byIcon(Icons.home_rounded), findsNothing);
    final numbered = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          RegExp(r'^\s*\d+[.)]?\s*$').hasMatch(widget.data ?? ''),
    );
    expect(numbered, findsNothing);

    final basics = find.ancestor(
      of: find.text('The basics'),
      matching: find.byType(ExpansionTile),
    );
    for (final tile in tester.widgetList<ExpansionTile>(
      find.byType(ExpansionTile),
    )) {
      expect(
        tile.leading,
        isNull,
        reason: 'a chapter has a leading icon again',
      );
    }
    // One mark on the right — the chevron. Nothing on the left.
    expect(
      find.descendant(of: basics, matching: find.byType(Icon)),
      findsOneWidget,
    );

    // No cards, no bordered containers, only the hairlines between rows.
    expect(find.byType(Card), findsNothing);
    expect(find.byType(AppCard), findsNothing);
    expect(find.byType(Divider), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The basics is heavier than the feature chapters', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    final basics = tester.widget<Text>(find.text('The basics'));
    final feature = tester.widget<Text>(find.text('Recording money'));

    double weight(Text text) =>
        text.style!.fontVariations!.firstWhere((v) => v.axis == 'wght').value;

    expect(weight(basics), greaterThan(weight(feature)));
    expect(
      tester.getTopLeft(find.text('The basics')).dy,
      lessThan(tester.getTopLeft(find.text('Recording money')).dy),
    );
  });

  testWidgets('searching the guide still filters by title and body', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    // "Backup" is in the Your data chapter's BODY, not its title.
    await tester.enterText(find.byKey(const ValueKey('help-search')), 'backup');
    await settle(tester);

    expect(chapter('Your data'), findsOneWidget);
    // The Tutorial card keeps its Journeys button while the manual filters
    // that chapter out. Scope the assertion to the chapter rows.
    expect(chapter('Journeys'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('help-tutorial-card')),
        matching: find.text('Journeys'),
      ),
      findsOneWidget,
      reason: 'searching the guide must not hide the tour card',
    );
    expect(find.text('Nothing in the guide matches "backup".'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('help-search')), 'zzzz');
    await settle(tester);
    expect(find.textContaining('Nothing in the guide'), findsOneWidget);
  });

  testWidgets('Packing offers Open and Try it, both Tertiary', (tester) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    await tester.scrollUntilVisible(
      find.text('Packing'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Packing'));
    await settle(tester);

    final packing = find.ancestor(
      of: find.text('Packing'),
      matching: find.byType(ExpansionTile),
    );
    // The mission chapter has two actions: the real screen, and the replay.
    final open = find.descendant(
      of: packing,
      matching: find.widgetWithText(AppButton, 'Open'),
    );
    final tryIt = find.descendant(
      of: packing,
      matching: find.widgetWithText(AppButton, 'Try it'),
    );
    expect(open, findsOneWidget);
    expect(tryIt, findsOneWidget);
    expect(tester.widget<AppButton>(open).level, AppButtonLevel.tertiary);
    expect(tester.widget<AppButton>(tryIt).level, AppButtonLevel.tertiary);

    // A chapter with a screen but no mission still offers only Open.
    await tester.scrollUntilVisible(
      find.text('Widgets'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Widgets'));
    await settle(tester);
    await tester.tap(find.text('Widgets'));
    await settle(tester);

    final widgets = find.ancestor(
      of: find.text('Widgets'),
      matching: find.byType(ExpansionTile),
    );
    expect(
      find.descendant(
        of: widgets,
        matching: find.widgetWithText(AppButton, 'Open'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: widgets,
        matching: find.widgetWithText(AppButton, 'Try it'),
      ),
      findsNothing,
    );
  });

  testWidgets('a chapter whose subject is a flow offers no fake action', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    await tester.tap(find.text('The basics'));
    await settle(tester);

    // The claim is about this chapter's content, not the Tutorial card above
    // the guide, which always owns replay actions.
    final basics = chapter('The basics');
    expect(basics, findsOneWidget);
    expect(
      find.descendant(of: basics, matching: find.text('Open')),
      findsNothing,
    );
    expect(
      find.descendant(of: basics, matching: find.byType(AppButton)),
      findsNothing,
    );
    await showTutorial(tester);
    expect(find.byKey(const ValueKey('help-replay-full')), findsOneWidget);
  });

  testWidgets('opening a chapter marks it done with a check on the right', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    await tester.pumpWidget(app());
    await settle(tester);

    const done = ValueKey('help-complete-Widgets');
    await tester.scrollUntilVisible(
      find.text('Widgets'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Widgets'));
    await settle(tester);
    await tester.tap(find.text('Widgets'));
    await settle(tester);
    expect(find.byKey(done), findsNothing);

    // Widgets opens the gallery, which needs no providers: a real screen
    // behind the chapter's one action.
    final widgetsChapter = chapter('Widgets');
    final open = find.descendant(
      of: widgetsChapter,
      matching: find.widgetWithText(AppButton, 'Open'),
    );
    expect(open, findsOneWidget);
    await tester.ensureVisible(open);
    await settle(tester);
    await tester.tap(open);
    await settle(tester);
    expect(find.byType(WidgetsScreen), findsOneWidget);

    await tester.pageBack();
    await settle(tester);
    expect(find.byKey(done), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('at the smallest phone and 1.3x text', () {
    testWidgets('360dp and 1.3x text does not overflow, open or closed', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(app());
      await settle(tester);

      // The Tutorial card makes the guide taller; the first group is below the
      // fold at 360dp/1.3x. Scroll to it before asserting.
      await tester.scrollUntilVisible(
        groupHeading('Start here'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      expect(groupHeading('Start here'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Packing'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Packing'));
      await settle(tester);
      await tester.tap(find.text('Packing'));
      await settle(tester);
      expect(
        find.descendant(
          of: chapter('Packing'),
          matching: find.widgetWithText(AppButton, 'Open'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The leader's one geometric promise: the value ends where the row's content
/// ends, and the dots take every pixel between the label and the value.
///
/// The row is measured with the app's real face. Under the Ahem test font
/// every glyph is a full em wide, so a short label such as `Food` is wider
/// than it is on a device and the dead space this file exists to catch
/// disappears into the measurement error.
Widget _app(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.darkFor(AppPalette.solitude),
  home: Scaffold(body: child),
);

Future<void> _phone(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// The right edge the row's content is allowed to reach.
double _contentRight(WidgetTester tester) =>
    tester.getRect(find.byType(LeaderRow)).right - AppSpacing.md;

/// The one Text in the row whose data is the pre-composed dot run.
Finder _leaderFinder() => find.byWidgetPredicate(
  (widget) => widget is Text && (widget.data?.startsWith('. ') ?? false),
);

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
  });

  for (final width in const [360.0, 412.0]) {
    group('at ${width.toInt()}dp', () {
      testWidgets('a short label leaves no dead space after the value', (
        tester,
      ) async {
        await _phone(tester, width);
        await tester.pumpWidget(
          _app(
            const LeaderRow(
              label: 'Food',
              value: 'Rs. 1,250.50',
              showLeader: true,
            ),
          ),
        );
        await tester.pump();

        final label = tester.getRect(find.text('Food'));
        final value = tester.getRect(find.text('Rs. 1,250.50'));
        final leader = tester.getRect(_leaderFinder());

        // The value ends flush with the row's right content edge...
        expect(value.right, closeTo(_contentRight(tester), 1.0));
        // ...the dots END the 8dp before the value and START 8dp after the
        // label: the Expanded fills the gap, the padding is the only inset.
        expect(leader.right, closeTo(value.left - 8, 1.0));
        expect(leader.left, closeTo(label.right + 8, 1.0));
        // ...and the row ends where the dots say it should, not mid-row.
        final row = tester.getRect(find.byType(LeaderRow));
        expect(leader.left, greaterThan(label.right));
        expect(leader.right, lessThan(value.left));
        expect(value.left - label.right, greaterThan(row.width * 0.2));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the leader is baseline-aligned with both texts', (
        tester,
      ) async {
        await _phone(tester, width);
        await tester.pumpWidget(
          _app(
            const LeaderRow(
              label: 'Food',
              value: 'Rs. 1,250.50',
              showLeader: true,
            ),
          ),
        );
        await tester.pump();

        // The outer row and the label+leader group inside it are both
        // baseline rows; the outer one is the row itself.
        final row = tester.widget<Row>(
          find
              .descendant(
                of: find.byType(LeaderRow),
                matching: find.byType(Row),
              )
              .first,
        );
        expect(row.crossAxisAlignment, CrossAxisAlignment.baseline);
        expect(row.textBaseline, TextBaseline.alphabetic);

        // Same size + same font on both sides of the dots means a shared
        // baseline puts their line boxes on one top edge.
        final label = tester.getRect(find.text('Food'));
        final leader = tester.getRect(_leaderFinder());
        expect(leader.top, closeTo(label.top, 0.6));
      });

      testWidgets('an onSlip row keeps the value flush', (tester) async {
        await _phone(tester, width);
        await tester.pumpWidget(
          _app(
            const ReceiptSlip(
              child: LeaderRow(
                label: 'Income',
                labelMeta: 'this month',
                value: 'Rs. 80.20',
                onSlip: true,
                showLeader: true,
              ),
            ),
          ),
        );
        await tester.pump();

        final value = tester.getRect(find.text('Rs. 80.20'));
        // An on-slip row draws no horizontal padding of its own: the slip's
        // 20dp content padding is the one left edge, and the value still ends
        // at the slip's content right edge.
        final slipRight =
            tester.getRect(find.byType(ReceiptSlip)).right -
            ReceiptSlip.contentPadding;
        expect(value.right, closeTo(slipRight, 1.0));
        expect(
          tester.getRect(_leaderFinder()).right,
          closeTo(value.left - 8, 1.0),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('a Recent-style row keeps the AmountText flush', (
        tester,
      ) async {
        await _phone(tester, width);
        await tester.pumpWidget(
          _app(
            const LeaderRow(
              leading: SizedBox(width: 34, height: 34),
              label: 'Lakeside dinner',
              labelMeta: 'Food · Nov 18',
              valueWidget: AmountText(
                1250.50,
                role: AmountRole.inline,
                tone: AmountTone.primary,
              ),
              showLeader: true,
            ),
          ),
        );
        await tester.pump();

        final amount = tester.getRect(find.byType(AmountText));
        expect(amount.right, closeTo(_contentRight(tester), 1.0));
        expect(
          tester.getRect(_leaderFinder()).right,
          closeTo(amount.left - 8, 1.0),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('a dense day-total row keeps the value flush', (
        tester,
      ) async {
        await _phone(tester, width);
        await tester.pumpWidget(
          _app(
            const LeaderRow(
              label: 'Today',
              dense: true,
              valueWidget: AmountText(
                0,
                role: AmountRole.inline,
                tone: AmountTone.negative,
              ),
            ),
          ),
        );
        await tester.pump();

        final amount = tester.getRect(find.byType(AmountText));
        expect(amount.right, closeTo(_contentRight(tester), 1.0));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a long label ellipsizes and the value stays flush', (
        tester,
      ) async {
        const longLabel = 'Groceries for the whole week at the market';
        await _phone(tester, width);
        await tester.pumpWidget(
          _app(const LeaderRow(label: longLabel, value: 'Rs. 12,345.67')),
        );
        await tester.pump();

        final label = tester.getRect(find.text(longLabel));
        final value = tester.getRect(find.text('Rs. 12,345.67'));
        final content = tester.getRect(find.byType(LeaderRow));
        final contentWidth = content.width - AppSpacing.md * 2;

        // The label was cut, not allowed to push the money out of the row.
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(longLabel),
        );
        expect(paragraph.didExceedMaxLines, isTrue);
        expect(label.width, lessThan(contentWidth * 0.75 + 1));
        expect(label.right, lessThanOrEqualTo(value.left));

        // The value still ends the row.
        expect(value.right, closeTo(_contentRight(tester), 1.0));
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('a plain row is 44 high with 10 vertical padding', (
    tester,
  ) async {
    await _phone(tester, 360);
    await tester.pumpWidget(
      _app(
        const LeaderRow(label: 'Food', value: 'Rs. 1,250.50', showLeader: true),
      ),
    );
    await tester.pump();

    expect(LeaderRow.minRowHeight, 44);
    expect(LeaderRow.rowPadding, 10);
    final row = tester.getRect(find.byType(LeaderRow));
    expect(row.height, greaterThanOrEqualTo(44));
    // The geometry is stated on the row's own padding, not inferred from a
    // glyph box whose leading varies with the face.
    final padding = tester.widget<Padding>(
      find
          .descendant(
            of: find.byType(LeaderRow),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(
      padding.padding,
      const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: LeaderRow.rowPadding,
      ),
    );
    final label = tester.getRect(find.text('Food'));
    expect(label.top - row.top, closeTo(10, 1.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tappable row clears the 48dp target floor', (tester) async {
    await _phone(tester, 360);
    var taps = 0;
    await tester.pumpWidget(
      _app(
        LeaderRow(
          label: 'Food',
          value: 'Rs. 1,250.50',
          showLeader: true,
          onTap: () => taps++,
        ),
      ),
    );
    await tester.pump();

    expect(LeaderRow.minTapHeight, 48);
    final row = tester.getRect(find.byType(LeaderRow));
    expect(
      row.height,
      greaterThanOrEqualTo(48),
      reason:
          'the row with an onTap is the tap target, so it carries the floor',
    );

    // The label keeps its reading line: the four extra pixels land below it,
    // so a tappable row does not re-space the text it shares a section with.
    final label = tester.getRect(find.text('Food'));
    expect(label.top - row.top, closeTo(10, 1.5));

    // The whole 48dp box is live, not just the glyph line: the floor is on the
    // InkWell's own child.
    await tester.tapAt(row.center);
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tappable row cannot be asked below 48', (tester) async {
    await _phone(tester, 360);
    await tester.pumpWidget(
      _app(
        LeaderRow(
          label: 'Food',
          value: 'Rs. 1,250.50',
          minHeight: 40,
          onTap: () {},
        ),
      ),
    );
    await tester.pump();

    // A caller may make a printed line denser, but not a target smaller.
    expect(tester.getSize(find.byType(LeaderRow)).height, 48);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an on-slip row drops its horizontal padding', (tester) async {
    await _phone(tester, 360);
    await tester.pumpWidget(
      _app(
        const ReceiptSlip(
          child: LeaderRow(label: 'Income', value: 'x', onSlip: true),
        ),
      ),
    );
    await tester.pump();

    final padding = tester.widget<Padding>(
      find
          .descendant(
            of: find.byType(LeaderRow),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(
      padding.padding,
      const EdgeInsets.symmetric(horizontal: 0, vertical: LeaderRow.rowPadding),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the leader and the slip keep their own pitch tokens', (
    tester,
  ) async {
    await _phone(tester, 360);
    await tester.pumpWidget(
      _app(
        const LeaderRow(label: 'Food', value: 'Rs. 1,250.50', showLeader: true),
      ),
    );
    await tester.pump();

    final tokens = AppTokens.of(tester.element(find.byType(LeaderRow)));
    expect(tokens.leaderPitch, 4);
    // The slip's cut edge keeps its coarser rhythm.
    expect(tokens.perforationPitch, 8);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showLeader: false draws no dots and still right-aligns', (
    tester,
  ) async {
    await _phone(tester, 360);
    await tester.pumpWidget(
      _app(const LeaderRow(label: 'Places', value: '4', showLeader: false)),
    );
    await tester.pump();

    expect(_leaderFinder(), findsNothing);
    expect(find.text('Places'), findsOneWidget);
    // The value still ends at the content edge.
    expect(
      tester.getRect(find.text('4')).right,
      closeTo(_contentRight(tester), 1.0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('1.3x text keeps a short row flush and unbroken at 360dp', (
    tester,
  ) async {
    await _phone(tester, 360);
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: const LeaderRow(label: 'Food', value: 'Rs. 1,250.50'),
        ),
      ),
    );
    await tester.pump();

    final label = tester.getRect(find.text('Food'));
    final value = tester.getRect(find.text('Rs. 1,250.50'));
    expect(label.right, lessThanOrEqualTo(value.left));
    expect(value.right, closeTo(_contentRight(tester), 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('1.3x text leaves All categories and a date unclipped at 360dp', (
    tester,
  ) async {
    // The two labels the 1.3x audit caught: the budget aggregate (with its
    // category dot) and a day header. The old 0.5 cap cut the first to
    // "All cate..." and the header's year cut the second to "Nov 18, ...".
    await _phone(tester, 360);
    Widget row(String label, {bool leading = false, bool signed = false}) =>
        LeaderRow(
          leading: leading ? const SizedBox(width: 10, height: 10) : null,
          label: label,
          valueWidget: AmountText(
            1250.50,
            role: AmountRole.inline,
            sign: signed ? AmountSign.signed : AmountSign.plain,
            isExpense: signed,
          ),
        );

    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Column(
            children: [
              row('All categories', leading: true),
              row('Nov 18', signed: true),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    for (final label in ['All categories', 'Nov 18']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$label" must render in full at 1.3x on 360dp',
      );
    }

    // The value still ends at the row's content edge: the wider label cap
    // shortened the dots, it did not push money off the row.
    final rows = find.byType(LeaderRow);
    final amounts = find.byType(AmountText);
    expect(rows, findsNWidgets(2));
    expect(amounts, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      expect(
        tester.getRect(amounts.at(i)).right,
        closeTo(tester.getRect(rows.at(i)).right - AppSpacing.md, 1.0),
      );
    }
    expect(tester.takeException(), isNull);
  });
}

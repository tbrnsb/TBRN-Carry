import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

Widget _app(Widget child, {double textScale = 1.0}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.darkFor(AppPalette.solitude),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: Column(mainAxisSize: MainAxisSize.min, children: [child]),
    ),
  ),
);

Expense _expense() => Expense(
  id: 'row-1',
  amount: 1250.50,
  category: ExpenseCategory.food,
  description: 'Lakeside dinner',
  date: DateTime(2026, 11, 18, 20, 30),
);

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
  });

  Future<void> phone(WidgetTester tester, {double width = 360}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('the row is 54dp with a 34dp category tile', (tester) async {
    await phone(tester);
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense(),
          currencySymbol: 'Rs. ',
          title: 'Lakeside dinner',
          meta: 'Food, 8:30 PM',
        ),
      ),
    );
    await tester.pump();

    final row = tester.getRect(find.byType(TransactionRow));
    expect(row.height, closeTo(54, 0.5));

    final amount = tester.widget<AmountText>(find.byType(AmountText));
    expect(amount.role, AmountRole.ledger);
    expect(amount.sign, AmountSign.signed);

    // The tile is 34dp; the icon is 18 and centred inside it.
    final tile = find.ancestor(
      of: find.byIcon(_expense().categoryMeta.icon),
      matching: find.byType(Container),
    );
    expect(tester.getSize(tile.first).width, 34);
    expect(tester.getSize(tile.first).height, 34);
    final icon = tester.widget<Icon>(find.byIcon(_expense().categoryMeta.icon));
    expect(icon.size, 18);

    final title = tester.widget<Text>(find.text('Lakeside dinner'));
    final meta = tester.widget<Text>(find.text('Food, 8:30 PM'));
    expect(title.style?.fontSize, greaterThan(meta.style!.fontSize!));
    expect(title.style?.fontWeight, FontWeight.w600);
    expect(meta.style?.fontSize, greaterThanOrEqualTo(13));
    final amountText = tester.widget<Text>(find.text('-Rs. 1,250.50'));
    expect(amountText.style?.fontSize, 14);
    expect(amountText.style?.fontWeight, FontWeight.w500);

    // No leader text in this row.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && (widget.data?.startsWith('. ') ?? false),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the amount leaves room for the title and menu beside Add', (
    tester,
  ) async {
    // A 360dp screen minus both page margins and the floating button inset.
    await phone(tester, width: 268);
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense().copyWith(amount: 12345678.90),
          currencySymbol: 'Rs. ',
          title: 'Lakeside dinner',
          meta: 'Food, 8:30 PM',
          horizontalPadding: AppSpacing.xs,
          endAction: IconButton(
            icon: const Icon(Icons.more_vert),
            onPressed: () {},
          ),
        ),
        textScale: 1.6,
      ),
    );
    final menu = tester.getRect(find.byType(IconButton));
    expect(menu.right, lessThanOrEqualTo(268 - AppSpacing.xs));
    expect(menu.width, greaterThanOrEqualTo(48));
    expect(tester.getSize(find.text('Lakeside dinner')).width, greaterThan(0));
    expect(
      tester.getRect(find.byType(FittedBox).first).right,
      lessThanOrEqualTo(menu.left),
    );
  });

  testWidgets('an old row keeps its own symbol after the currency changes', (
    tester,
  ) async {
    await phone(tester);
    final oldRow = _expense().copyWith(displaySymbol: 'Rs. ');
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: oldRow,
          // The current currency is dollars; the row's stored mark wins.
          currencySymbol: '\$',
          title: 'Lakeside dinner',
          meta: 'Food, 8:30 PM',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('-Rs. 1,250.50'), findsOneWidget);
    expect(find.textContaining('1,250.50 \$'), findsNothing);
  });

  testWidgets('a row with a currency code keeps that code\'s symbol', (
    tester,
  ) async {
    await phone(tester);
    final usdRow = _expense().copyWith(currency: Currency.usd);
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: usdRow,
          // The screen is showing rupees; the row was written in dollars.
          currencySymbol: 'Rs. ',
          title: 'Lakeside dinner',
          meta: 'Food, 8:30 PM',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('-1,250.50 \$'), findsOneWidget);
    expect(find.textContaining('Rs.'), findsNothing);
  });

  testWidgets('a row with no override uses the current suffix symbol', (
    tester,
  ) async {
    await phone(tester);
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense(),
          currencySymbol: '\$',
          title: 'Lakeside dinner',
          meta: 'Food, 8:30 PM',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('-1,250.50 \$'), findsOneWidget);
  });

  testWidgets('1.3x on a 360dp phone keeps title, meta and amount intact', (
    tester,
  ) async {
    await phone(tester);
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense(),
          currencySymbol: 'Rs. ',
          title: 'Lakeside dinner',
          meta: 'Food, 8:30 PM',
        ),
        textScale: 1.3,
      ),
    );
    await tester.pump();

    for (final text in ['Lakeside dinner', 'Food, 8:30 PM']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$text" must render in full at 1.3x on 360dp',
      );
    }
    // The amount stays one line and ends at the row's right edge.
    final amount = find.text('-Rs. 1,250.50');
    expect(amount, findsOneWidget);
    final paragraphs = tester.renderObject<RenderParagraph>(amount);
    expect(paragraphs.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1.6x on a 360dp phone does not overflow the 54dp row', (
    tester,
  ) async {
    await phone(tester);
    const longTitle =
        'Dinner with the whole family at the lakeside restaurant by the pier';
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense(),
          currencySymbol: 'Rs. ',
          title: longTitle,
          meta: 'Food, 8:30 PM, Online',
        ),
        textScale: 1.6,
      ),
    );
    await tester.pump();

    expect(tester.getRect(find.byType(TransactionRow)).width, 360);
    final amount = tester.renderObject<RenderParagraph>(
      find.text('-Rs. 1,250.50'),
    );
    expect(amount.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long title ellipsizes 12dp before a whole amount at 1.3x', (
    tester,
  ) async {
    await phone(tester);
    const longTitle =
        'Dinner with the whole family at the lakeside restaurant by the pier';
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense(),
          currencySymbol: 'Rs. ',
          title: longTitle,
          meta: 'Food, 8:30 PM',
        ),
        textScale: 1.3,
      ),
    );
    await tester.pump();

    // The TITLE is the thing that gives way...
    final title = tester.renderObject<RenderParagraph>(find.text(longTitle));
    expect(
      title.didExceedMaxLines,
      isTrue,
      reason: 'a title this long has to ellipsize, not push the amount out',
    );

    // ...and the AMOUNT is whole: one line, not squeezed.
    final amountFinder = find.text('-Rs. 1,250.50');
    expect(amountFinder, findsOneWidget);
    final amount = tester.renderObject<RenderParagraph>(amountFinder);
    expect(amount.didExceedMaxLines, isFalse);

    // The reading line stops exactly 12dp before the money: 12dp of right
    // padding on the flexible title is the whole gap now.
    final titleRect = tester.getRect(find.text(longTitle));
    final amountRect = tester.getRect(amountFinder);
    expect(amountRect.left - titleRect.right, closeTo(AppSpacing.sm, 0.6));
    expect(amountRect.right, closeTo(360 - AppSpacing.md, 0.5));
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 412.0]) {
    testWidgets(
      'a long title keeps a 12dp gap before a whole amount on ${width.toInt()}dp',
      (tester) async {
        await phone(tester, width: width);
        const longTitle =
            'Dinner with the whole family at the lakeside restaurant by the pier';
        await tester.pumpWidget(
          _app(
            TransactionRow(
              transaction: _expense(),
              currencySymbol: 'Rs. ',
              title: longTitle,
              meta: 'Food, 8:30 PM',
            ),
          ),
        );
        await tester.pump();

        final titleWidget = tester.widget<Text>(find.text(longTitle));
        expect(titleWidget.maxLines, 1);
        expect(titleWidget.overflow, TextOverflow.ellipsis);
        final title = tester.renderObject<RenderParagraph>(
          find.text(longTitle),
        );
        expect(
          title.didExceedMaxLines,
          isTrue,
          reason: 'the title gives way, never the amount',
        );

        final amountFinder = find.text('-Rs. 1,250.50');
        final amount = tester.renderObject<RenderParagraph>(amountFinder);
        expect(amount.didExceedMaxLines, isFalse);

        final titleRect = tester.getRect(find.text(longTitle));
        final amountRect = tester.getRect(amountFinder);
        expect(
          amountRect.left - titleRect.right,
          closeTo(AppSpacing.sm, 0.6),
          reason:
              'the title at ${width.toInt()}dp must end exactly 12dp before '
              'the amount starts',
        );
        expect(amountRect.right, closeTo(width - AppSpacing.md, 0.5));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the day header puts the date left and the signed net right', (
    tester,
  ) async {
    await phone(tester);
    await tester.pumpWidget(
      _app(
        const TransactionDayHeader(
          label: 'Yesterday',
          total: -1250.50,
          currencySymbol: 'Rs. ',
        ),
      ),
    );
    await tester.pump();

    final label = tester.getRect(find.text('Yesterday'));
    final total = tester.getRect(find.text('-Rs. 1,250.50'));
    expect(label.left, lessThan(total.left));
    expect(total.right, closeTo(360 - AppSpacing.md, 0.5));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && (widget.data?.startsWith('. ') ?? false),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a day header states income as a plus and a zero without a sign',
    (tester) async {
      await phone(tester);
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              TransactionDayHeader(
                label: 'Payday',
                total: 5000,
                currencySymbol: 'Rs. ',
              ),
              TransactionDayHeader(
                label: 'Even',
                total: 0,
                currencySymbol: 'Rs. ',
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      // A positive net names itself as money in.
      final income = tester.widget<AmountText>(
        find.descendant(
          of: find.widgetWithText(TransactionDayHeader, 'Payday'),
          matching: find.byType(AmountText),
        ),
      );
      expect(income.sign, AmountSign.signed);
      expect(income.isExpense, isFalse);
      expect(income.tone, AmountTone.positive);
      expect(find.text('+Rs. 5,000.00'), findsOneWidget);

      // Zero has no direction at all: no plus, no minus, ordinary ink.
      final zero = tester.widget<AmountText>(
        find.descendant(
          of: find.widgetWithText(TransactionDayHeader, 'Even'),
          matching: find.byType(AmountText),
        ),
      );
      expect(zero.sign, AmountSign.plain);
      expect(zero.tone, AmountTone.primary);
      expect(find.text('Rs. 0.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the day header is shorter and underlines the whole day', (
    tester,
  ) async {
    await phone(tester);
    await tester.pumpWidget(
      _app(
        const TransactionDayHeader(
          label: 'Yesterday',
          total: -1250.50,
          currencySymbol: 'Rs. ',
        ),
      ),
    );
    await tester.pump();

    final header = find.byKey(const ValueKey('day-header-rule'));
    expect(header, findsOneWidget);
    // Shorter than the old 44dp header; its 38dp floor plus the two text
    // lines and the 8dp vertical inset settle at 40.
    expect(tester.getSize(header).height, lessThan(44));
    expect(tester.getSize(header).height, greaterThanOrEqualTo(38));

    final roles = DesignRoles.of(tester.element(header));
    final container = tester.widget<Container>(header);
    final border = (container.decoration! as BoxDecoration).border! as Border;
    expect(border.bottom.color, roles.line);
    expect(border.bottom.width, 1);

    // The density pass: 13/500 date, 16/700 total.
    final label = tester.widget<Text>(find.text('Yesterday'));
    expect(label.style?.fontSize, 13);
    final total = tester.widget<Text>(find.text('-Rs. 1,250.50'));
    expect(total.style?.fontSize, 16);
    expect(total.style?.fontWeight, FontWeight.w700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the title is the flexible 12dp-gapped part of the row', (
    tester,
  ) async {
    await phone(tester);
    const longTitle =
        'Dinner with the whole family at the lakeside restaurant by the pier';
    await tester.pumpWidget(
      _app(
        TransactionRow(
          transaction: _expense(),
          currencySymbol: 'Rs. ',
          title: longTitle,
          meta: 'Food, 8:30 PM',
        ),
      ),
    );
    await tester.pump();

    final title = tester.widget<Text>(find.text(longTitle));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);

    // Expanded → 12dp right padding → the title text. The amount is NOT a
    // flexible child, so it keeps its intrinsic width and only the title gives
    // way.
    final padding = tester.widget<Padding>(
      find
          .ancestor(of: find.text(longTitle), matching: find.byType(Padding))
          .first,
    );
    expect(padding.padding, const EdgeInsets.only(right: AppSpacing.sm));
    expect(
      find.ancestor(of: find.text(longTitle), matching: find.byType(Expanded)),
      findsWidgets,
    );
    expect(
      find.ancestor(
        of: find.byType(AmountText),
        matching: find.byType(Expanded),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}

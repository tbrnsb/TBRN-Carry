import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/leader_row.dart';
import 'package:daily_companion/widgets/receipt_slip.dart';

Widget _app(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.darkFor(AppPalette.solitude),
  home: Scaffold(body: child),
);

PerforationClipper _slipClipper(WidgetTester tester) {
  final clip = tester.widget<ClipPath>(
    find.byWidgetPredicate(
      (widget) => widget is ClipPath && widget.clipper is PerforationClipper,
    ),
  );
  return clip.clipper! as PerforationClipper;
}

void main() {
  test('the slip clipper only re-clips when pitch or radius changes', () {
    const a = PerforationClipper(pitch: 8, radius: 6);
    const same = PerforationClipper(pitch: 8, radius: 6);
    const differentPitch = PerforationClipper(pitch: 10, radius: 6);
    const differentRadius = PerforationClipper(pitch: 8, radius: 4);

    expect(a.shouldReclip(same), isFalse);
    expect(a.shouldReclip(differentPitch), isTrue);
    expect(a.shouldReclip(differentRadius), isTrue);
  });

  testWidgets('ReceiptSlip keeps one clipper across rebuilds', (tester) async {
    late StateSetter rebuild;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return const ReceiptSlip(child: Text('Balance'));
          },
        ),
      ),
    );

    final first = _slipClipper(tester);
    rebuild(() {});
    await tester.pump();
    final second = _slipClipper(tester);

    expect(
      identical(first, second),
      isTrue,
      reason:
          'a fresh clipper would make RenderCustomClip throw away its cached '
          'path on every rebuild',
    );
  });

  testWidgets('the leader dots are excluded from semantics', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const LeaderRow(label: 'Food', value: 'Rs. 1,250.50', showLeader: true),
      ),
    );
    await tester.pump();

    // The dots are a decorative run of ". " pairs. If they reach the semantics
    // tree a screen reader announces hundreds of them after the row.
    expect(find.bySemanticsLabel(RegExp(r'^\. \. ')), findsNothing);
    expect(find.bySemanticsLabel('Food'), findsOneWidget);
    expect(find.bySemanticsLabel('Rs. 1,250.50'), findsOneWidget);

    semantics.dispose();
  });

  testWidgets('an amount is announced as one plain currency string', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(const AmountText(1250.5)));
    await tester.pump();

    expect(tester.getSemantics(find.byType(AmountText)).label, 'Rs. 1,250.50');

    semantics.dispose();
  });
}

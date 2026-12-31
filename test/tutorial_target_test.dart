import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/tutorial/tutorial_target.dart';

/// The registry's three promises: global bounds, route-current resolution for a
/// duplicate name, and null once the last mount is gone.
void main() {
  setUp(TutorialRegistry.reset);
  tearDown(TutorialRegistry.reset);

  testWidgets('rectOf equals the target bounds', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: TutorialTarget(
            name: 'page-target',
            child: SizedBox(
              key: ValueKey('page-target-child'),
              width: 120,
              height: 48,
            ),
          ),
        ),
      ),
    );

    final bounds = tester.getRect(
      find.byKey(const ValueKey('page-target-child')),
    );
    expect(TutorialRegistry.rectOf('page-target'), bounds);
    expect(TutorialRegistry.resolve('page-target'), isNotNull);
  });

  testWidgets('a duplicate name resolves to the route on top', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Column(
            children: [
              const TutorialTarget(
                name: 'dup',
                child: SizedBox(
                  key: ValueKey('page-target'),
                  width: 80,
                  height: 40,
                ),
              ),
              TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const Center(
                    child: TutorialTarget(
                      name: 'dup',
                      child: SizedBox(
                        key: ValueKey('modal-target'),
                        width: 140,
                        height: 60,
                      ),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ],
          ),
        ),
      ),
    );

    expect(
      TutorialRegistry.rectOf('dup'),
      tester.getRect(find.byKey(const ValueKey('page-target'))),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Both mounts are alive; the modal's route is the current one.
    expect(find.byKey(const ValueKey('page-target')), findsOneWidget);
    expect(
      TutorialRegistry.rectOf('dup'),
      tester.getRect(find.byKey(const ValueKey('modal-target'))),
    );
  });

  testWidgets('an unmounted target resolves to null', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: TutorialTarget(
          name: 'gone',
          child: SizedBox(width: 20, height: 20),
        ),
      ),
    );
    expect(TutorialRegistry.rectOf('gone'), isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(TutorialRegistry.resolve('gone'), isNull);
    expect(TutorialRegistry.rectOf('gone'), isNull);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_overlay.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_button.dart';

import 'test_viewports.dart';

/// §9.5: deterministic baselines for the tour.
///
/// No practice session, no providers, no clock and no real records. The page
/// under the scrim is a fixed fake whose named controls are the only thing the
/// overlay cares about, so a golden changes only when the tour's own layout
/// changes.
void main() {
  setUpAll(() async {
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  setUp(TutorialRegistry.reset);
  tearDown(TutorialRegistry.reset);

  testWidgets('money step solitude dark', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_money_step_solitude_dark',
      palette: AppPalette.solitude,
      variant: ThemeVariant.dark,
      mission: TutorialMissions.money,
      stepIndex: 2,
    );
  });

  testWidgets('money step solitude light', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_money_step_solitude_light',
      palette: AppPalette.solitude,
      variant: ThemeVariant.light,
      mission: TutorialMissions.money,
      stepIndex: 2,
    );
  });

  testWidgets('around step solitude dark', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_around_step_solitude_dark',
      palette: AppPalette.solitude,
      variant: ThemeVariant.dark,
      mission: TutorialMissions.around,
      stepIndex: 0,
    );
  });

  testWidgets('journey step dot dark', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_journey_step_dot_dark',
      palette: AppPalette.dot,
      variant: ThemeVariant.dark,
      mission: TutorialMissions.journey,
      stepIndex: 3,
    );
  });

  testWidgets('journey step dot light', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_journey_step_dot_light',
      palette: AppPalette.dot,
      variant: ThemeVariant.light,
      mission: TutorialMissions.journey,
      stepIndex: 3,
    );
  });

  testWidgets('pack step dot dark', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_pack_step_dot_dark',
      palette: AppPalette.dot,
      variant: ThemeVariant.dark,
      mission: TutorialMissions.pack,
      stepIndex: 4,
    );
  });

  testWidgets('pack step dot light', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_pack_step_dot_light',
      palette: AppPalette.dot,
      variant: ThemeVariant.light,
      mission: TutorialMissions.pack,
      stepIndex: 4,
    );
  });

  testWidgets('complete solitude dark', (tester) async {
    await _captureComplete(
      tester,
      name: 'tutorial_complete_solitude_dark',
      palette: AppPalette.solitude,
      variant: ThemeVariant.dark,
    );
  });

  testWidgets('complete solitude light', (tester) async {
    await _captureComplete(
      tester,
      name: 'tutorial_complete_solitude_light',
      palette: AppPalette.solitude,
      variant: ThemeVariant.light,
    );
  });

  testWidgets('money step 1.6x solitude dark', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_money_step_1_6x_solitude_dark',
      palette: AppPalette.solitude,
      variant: ThemeVariant.dark,
      mission: TutorialMissions.money,
      stepIndex: 2,
      scale: 1.6,
    );
  });

  testWidgets('money step 1.6x solitude light', (tester) async {
    await _captureStep(
      tester,
      name: 'tutorial_money_step_1_6x_solitude_light',
      palette: AppPalette.solitude,
      variant: ThemeVariant.light,
      mission: TutorialMissions.money,
      stepIndex: 2,
      scale: 1.6,
    );
  });
}

ThemeData _theme(AppPalette palette, ThemeVariant variant) =>
    variant == ThemeVariant.dark
    ? AppTheme.darkFor(palette)
    : AppTheme.lightFor(palette);

/// The real scope above a MaterialApp, with the overlay above the Navigator the
/// way `main.dart` mounts it. The page is per mission so each golden reads as
/// the screen the mission actually teaches.
Widget _harness(
  TutorialController controller, {
  required AppPalette palette,
  required ThemeVariant variant,
  required Widget page,
  double scale = 1.0,
}) {
  return TutorialScope(
    controller: controller,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: controller.navigatorKey,
      theme: _theme(palette, variant),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(scale),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            TutorialOverlay(controller: controller),
          ],
        ),
      ),
      home: page,
    ),
  );
}

/// The page for the mission a step belongs to.
Widget _pageFor(TutorialMission mission) => switch (mission.id) {
  TutorialMissions.aroundId => const _AroundPage(),
  TutorialMissions.moneyId => const _MoneyPage(),
  TutorialMissions.journeyId => const _JourneyPage(),
  TutorialMissions.packId => const _PackPage(),
  _ => const _NeutralPage(),
};

/// Home with the five dock targets the warm-up spotlights.
class _AroundPage extends StatelessWidget {
  const _AroundPage();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('TBRN Carry')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(
            'This week',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: AppSpacing.md),
          const Card(
            child: ListTile(title: Text('Spent'), trailing: Text('NPR 1,250')),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final entry in const [
                ('nav.money', 'Transactions'),
                ('nav.trips', 'Trips'),
                ('nav.overview', 'Overview'),
                ('nav.pack', 'Pack'),
                ('nav.places', 'Places'),
              ])
                TutorialTarget(
                  name: entry.$1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 10,
                    ),
                    child: Text(entry.$2, style: AppType.label(scheme)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The neutral page for the prompt and the complete card.
class _NeutralPage extends StatelessWidget {
  const _NeutralPage();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('TBRN Carry')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(
            'This week',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                const ListTile(
                  title: Text('Spent'),
                  trailing: Text('NPR 1,250'),
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                const ListTile(title: Text('Upcoming'), trailing: Text('Goa')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Transactions: the header, the summary and the add button, nothing else.
class _MoneyPage extends StatelessWidget {
  const _MoneyPage();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Transactions')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(
            'May 2026',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: AppSpacing.md),
          TutorialTarget(
            name: 'money.summary',
            child: const Card(
              child: ListTile(
                title: Text('Spent'),
                trailing: Text('NPR 1,250'),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: TutorialTarget(
        name: 'transactions.add',
        child: FloatingActionButton(
          onPressed: () {},
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

/// Journey: the route and the arrival control on the destination.
class _JourneyPage extends StatelessWidget {
  const _JourneyPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Journey')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          const Card(child: ListTile(title: Text('Home → Goa'))),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: TutorialTarget(
              name: 'journey.arriveNext',
              child: AppButton.secondary(
                label: 'Mark arrived',
                onPressed: () {},
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pack: the name, one item and the trip link row.
class _PackPage extends StatelessWidget {
  const _PackPage();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Pack')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Card(
            child: Column(
              children: [
                const ListTile(title: Text('Goa bag')),
                Divider(height: 1, color: scheme.outlineVariant),
                const ListTile(title: Text('Sunscreen')),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TutorialTarget(
            name: 'pack.linkRow',
            child: const Card(
              child: ListTile(
                title: Text('Journey · Goa'),
                trailing: Icon(Icons.chevron_right),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _mount(
  WidgetTester tester,
  TutorialController controller, {
  required AppPalette palette,
  required ThemeVariant variant,
  required Widget page,
  required double scale,
}) async {
  usePhoneLayout(tester, TestViewports.phonePortrait);
  await tester.pumpWidget(
    _harness(
      controller,
      palette: palette,
      variant: variant,
      page: page,
      scale: scale,
    ),
  );
  await tester.pump();
}

Future<void> _captureStep(
  WidgetTester tester, {
  required String name,
  required AppPalette palette,
  required ThemeVariant variant,
  required TutorialMission mission,
  required int stepIndex,
  double scale = 1.0,
}) async {
  final controller = TutorialController();
  addTearDown(controller.dispose);
  controller.debugBegin(mission, source: TutorialSource.prompt);
  await _mount(
    tester,
    controller,
    palette: palette,
    variant: variant,
    page: _pageFor(mission),
    scale: scale,
  );

  for (var i = 0; i < stepIndex; i++) {
    final previous = mission.steps[i];
    if (previous.nextOnly) {
      await controller.next();
    } else {
      controller.signal(previous.signal!);
    }
    await tester.pump();
  }

  expect(controller.stepIndex, stepIndex);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('tutorial-bubble')), findsOneWidget);
  expectNoOverflow(tester);

  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/tutorial/$name.png'),
  );
}

Future<void> _captureComplete(
  WidgetTester tester, {
  required String name,
  required AppPalette palette,
  required ThemeVariant variant,
}) async {
  final controller = TutorialController();
  addTearDown(controller.dispose);
  final mission = TutorialMissions.pack;
  controller.debugBegin(mission, source: TutorialSource.prompt);
  await _mount(
    tester,
    controller,
    palette: palette,
    variant: variant,
    page: const _NeutralPage(),
    scale: 1.0,
  );

  for (final step in mission.steps) {
    controller.signal(step.signal!);
    await tester.pump();
  }

  expect(controller.phase, TutorialPhase.complete);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('tutorial-complete')), findsOneWidget);
  expectNoOverflow(tester);

  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/tutorial/$name.png'),
  );
}

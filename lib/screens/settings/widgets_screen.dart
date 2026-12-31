import '../../models/island.dart';

import 'package:flutter/material.dart';

import 'nudge_voice_screen.dart';

import 'package:provider/provider.dart';

import '../../models/home_widget_snapshot.dart';
import '../../services/commute_provider.dart';
import '../../providers/schedule_provider.dart';
import '../../models/planning_widget.dart';
import '../../widgets/planning_widget_preview.dart';
import '../commutes/commutes_screen.dart';
import '../budgets/money_plan_screen.dart';
import '../../providers/journey_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../services/home_widget_service.dart';
import '../../services/widget_pinning.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_button.dart';
import '../../models/widget_style.dart';
import '../../theme/app_palettes.dart';

import '../../widgets/widget_preview.dart';
part 'widget_shelf.dart';
part 'widget_editor.dart';

/// Launcher cards at the selected footprint, laid out in actual dp.
class WidgetSizesScreen extends StatefulWidget {
  const WidgetSizesScreen({super.key});

  @override
  State<WidgetSizesScreen> createState() => _WidgetSizesScreenState();
}

class _WidgetSizesScreenState extends State<WidgetSizesScreen> {
  WidgetMiniatureSize _size = WidgetMiniatureSize.twoByTwo;

  static const _presets = [
    (WidgetMiniatureKind.overview, 'Overview', 'At a glance'),
    (WidgetMiniatureKind.money, 'Money', 'Transactions'),
    (WidgetMiniatureKind.graph, 'Graph', 'Graphs'),
    (WidgetMiniatureKind.nudge, 'Nudge', 'Nudge'),
    (WidgetMiniatureKind.journey, 'Journey', 'Journey'),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider?>();
    final transactions = context.watch<TransactionProvider?>();
    final journeys = context.watch<JourneyProvider?>();
    final commutes = context.watch<CommuteProvider?>();
    final route = commutes?.widgetRoute;
    final money = transactions?.money();
    final pin = settings?.pinnedBudget;
    final schedules = context.watch<ScheduleProvider?>();
    final snapshot = settings != null && transactions != null
        ? HomeWidgetSnapshotBuilder.build(
            settings: settings,
            transactions: transactions,
            journeys: journeys,
          )
        : null;
    final bs =
        settings?.widgetStyle(LauncherCard.budget) ?? const WidgetStyle();
    final cs =
        settings?.widgetStyle(LauncherCard.commute) ?? const WidgetStyle();
    final budgetHidden = bs.hidden || settings?.hideWidgetAmounts == true;
    final commuteHidden = cs.hidden || settings?.hideWidgetAmounts == true;
    return Scaffold(
      appBar: AppBar(title: const Text('All sizes')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width =
              constraints.maxWidth - AppSpacing.screenPadding.horizontal;
          final cell = (width / _size.columns).clamp(72.0, 80.0);

          final sizePicker = DropdownMenu<WidgetMiniatureSize>(
            key: ValueKey(_size),
            label: const Text('Preview size'),
            menuHeight: 352,
            initialSelection: _size,
            requestFocusOnTap: false,
            onSelected: (size) {
              if (size != null) setState(() => _size = size);
            },
            dropdownMenuEntries: [
              for (final size in WidgetMiniatureSize.values)
                DropdownMenuEntry(value: size, label: size.label),
            ],
          );
          return ListView(
            padding: AppSpacing.screenPadding,
            children: [
              sizePicker,
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Resize after adding the widget to your home screen.',
                style: AppType.meta(Theme.of(context).colorScheme),
              ),
              const SizedBox(height: AppSpacing.md),
              for (final (kind, label, launcherLabel) in _presets)
                _Preview(
                  key: ValueKey(kind),
                  kind: kind,
                  label: label,
                  launcherLabel: launcherLabel,
                  size: _size,
                  cell: cell,
                  snapshot: snapshot,
                  state: settings?.hideWidgetAmounts == true
                      ? WidgetPreviewState.private
                      : WidgetPreviewState.normal,
                  provider:
                      'com.tbrnsb.daily_companion.Tbrn${label}WidgetProvider',
                ),
              if (money != null && settings != null) ...[
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Budget'),
                  subtitle: Text(
                    budgetHidden
                        ? 'Amounts hidden'
                        : 'Everyday · ${planMoney(money.plan.currency, money.everyday)}',
                  ),
                  trailing: TextButton(
                    onPressed: () => _pin(context, 'Budget'),
                    child: const Text('Add'),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Theme(
                    data: bs.forCard(Theme.of(context), LauncherCard.budget),
                    child: PlanningWidgetPreview.budget(
                      radius: bs.corners.radius,
                      size: _size,
                      cell: cell,
                      plan: planningWidget(
                        money: money,
                        schedules: schedules?.schedules ?? const [],
                        now: DateTime.now(),
                        hidden: budgetHidden,
                        pinned: pin,
                      ),
                      hidden: budgetHidden,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (money.categories.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey('pin-$pin'),
                    decoration: const InputDecoration(
                      labelText: 'Show first on wide widgets',
                    ),
                    isExpanded: true,
                    initialValue: money.categories.containsKey(pin) ? pin : '',
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Most spent'),
                      ),
                      for (final id in money.categories.keys)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            planCategory(id),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) => settings.pinBudget(id == '' ? null : id),
                  )
                else
                  TextButton(
                    onPressed: () => MoneyPlanScreen.open(context),
                    child: const Text('Plan categories to pin one'),
                  ),
                const SizedBox(height: 12),
                const Text(
                  'Resize to see category balances, bills and savings.',
                ),
              ],
              if (commutes != null) ...[
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Commute'),
                  subtitle: Text(
                    commuteHidden
                        ? 'Route hidden'
                        : commutes.widgetRoute?.name ??
                              'Choose a favourite route',
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const CommutesScreen(),
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: () => _pin(context, 'Commute'),
                    child: const Text('Add'),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Theme(
                    data: cs.forCard(Theme.of(context), LauncherCard.commute),
                    child: PlanningWidgetPreview.commute(
                      radius: cs.corners.radius,
                      size: _size,
                      cell: cell,
                      route: route,
                      prediction: route == null || commuteHidden
                          ? null
                          : commutes.predictionFor(route.id, DateTime.now()),
                      hidden: commuteHidden,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _pin(BuildContext context, String name) async {
    if (await WidgetPinning.request(
          'com.tbrnsb.daily_companion.Tbrn${name}WidgetProvider',
        ) ||
        !context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Long-press your home screen, open Widgets and choose $name under TBRN Carry.',
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    super.key,
    required this.kind,
    required this.label,
    required this.launcherLabel,
    required this.provider,
    required this.size,
    required this.cell,
    required this.snapshot,
    required this.state,
  });

  final WidgetMiniatureKind kind;
  final String label;
  final String launcherLabel;
  final String provider;
  final WidgetMiniatureSize size;
  final double cell;
  final HomeWidgetSnapshot? snapshot;
  final WidgetPreviewState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final add = AppButton.tertiary(
      key: ValueKey('widget-add-$provider'),
      label: 'Add',
      onPressed: () => _add(context),
    );
    final custom =
        context.watch<SettingsProvider?>()?.widgetStyle(
          LauncherCard.values.byName(kind.name),
        ) ??
        const WidgetStyle();
    final preview = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: WidgetMiniature(
        key: ValueKey('widget-preview-$provider-${size.label}'),
        kind: kind,
        size: size,
        cell: cell,
        snapshot: snapshot,
        state: custom.hidden ? WidgetPreviewState.private : state,
        radius: custom.corners.radius,
        illustrated: custom.illustrated,
      ),
    );
    final card = LauncherCard.values.byName(kind.name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, color: scheme.outlineVariant),
          Row(
            children: [
              Expanded(
                child: Text(card.label, style: AppType.rowTitle(scheme)),
              ),
              add,
            ],
          ),
          Theme(data: custom.forCard(Theme.of(context), card), child: preview),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    if (await WidgetPinning.request(provider) || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add it from the launcher'),
        content: Text(
          'Long-press an empty spot on your home screen, choose '
          'Widgets, and pick $launcherLabel under TBRN Carry.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }
}

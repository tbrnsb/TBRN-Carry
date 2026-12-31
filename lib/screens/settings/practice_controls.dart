import 'package:flutter/material.dart';

import '../../models/calendar_event.dart';
import '../../models/place_card.dart';
import '../../providers/settings_provider.dart';
import '../locations/place_card_surface.dart';
import '../overview/fieldbook_cover.dart';
import '../transactions/receipt_printer.dart';

/// Keep samples local to this sheet. Even the printer listens to a separate
/// counter so that trying a coffee cannot trigger the real ledger or audio.
class PracticeControls extends StatefulWidget {
  const PracticeControls({super.key});

  static Future<void> open(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => const PracticeControls(),
  );

  @override
  State<PracticeControls> createState() => _PracticeControlsState();
}

class _PracticeControlsState extends State<PracticeControls> {
  final _cups = ValueNotifier<int>(0);
  int _page = 0;
  bool _worn = false, _paid = false;
  String _payday = CalendarEvent.payday.defaultChoice;
  String _view = 'mountains-cycle';
  int _card = 0;

  static const _lessons = [
    (
      'Print a receipt',
      'Add a sample coffee to print a receipt. Try Weathered to see the printer after a break. This sample runs without sound.',
    ),
    (
      'Settle a debt',
      'Mark the sample payment to Asha. In Transactions, use the handshake to link a payment you’ve already recorded.',
    ),
    (
      'Choose a payday icon',
      'Choose an icon for payday. In Calendar, use the sliders to change birthday and debt icons too.',
    ),
    (
      'Change the view',
      'Pick a scene to preview it. In Settings → Overview islands, choose Change every day to rotate scenes.',
    ),
    (
      'Give a place a card',
      'Try a design below. Choose Place card when you add a place, or tap the brush to change it later.',
    ),
  ];

  @override
  void dispose() {
    _cups.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final lesson = _lessons[_page];
    final last = _page == _lessons.length - 1;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: ValueKey(_page),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Practice · ${_page + 1} of ${_lessons.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close practice',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                lesson.$1,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 18),
            ...switch (_page) {
              0 => _printer(theme),
              1 => _debts(theme),
              2 => _icons(theme),
              3 => _scenery(c),
              _ => [_place()],
            },
            const SizedBox(height: 14),
            Text(lesson.$2, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 20),
            Row(
              children: [
                if (_page > 0)
                  Expanded(
                    child: TextButton(
                      onPressed: () => setState(() => _page--),
                      child: const Text('Back'),
                    ),
                  ),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('controls-next'),
                    onPressed: () {
                      if (last) {
                        Navigator.pop(context);
                      } else {
                        setState(() => _page++);
                      }
                    },
                    child: Text(last ? 'Done' : 'Next'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _printer(ThemeData theme) => [
    ReceiptPrinter(
      recorded: _cups,
      active: true,
      idleDays: _worn ? 60 : 0,
      child: ColoredBox(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Coffee × ${_cups.value}',
                style: theme.textTheme.titleMedium,
              ),
              const Divider(height: 24),
              Text(
                'Rs. ${250 * _cups.value}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        OutlinedButton(
          onPressed: () => setState(() => _cups.value++),
          child: const Text('Add sample coffee'),
        ),
        FilterChip(
          label: const Text('Weathered'),
          selected: _worn,
          onSelected: (v) => setState(() => _worn = v),
        ),
      ],
    ),
  ];

  List<Widget> _debts(ThemeData theme) {
    final c = theme.colorScheme;
    return [
      Material(
        color: c.primaryContainer,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Badge.count(
                backgroundColor: c.primary,
                textColor: c.onPrimary,
                count: 1,
                isLabelVisible: !_paid,
                child: Icon(
                  _paid ? Icons.check_circle_outline : Icons.handshake_outlined,
                  size: 32,
                  color: c.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _paid ? 'Paid Asha' : 'Repay Asha',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: c.onPrimaryContainer,
                      ),
                    ),
                    Text(
                      'Rs. 500',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: c.onPrimaryContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () => setState(() => _paid = !_paid),
        child: Text(_paid ? 'Undo sample payment' : 'Mark sample paid'),
      ),
    ];
  }

  List<Widget> _icons(ThemeData theme) {
    final c = theme.colorScheme;
    return [
      Material(
        color: c.primaryContainer,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(
                CalendarEvent.payday.choices[_payday],
                size: 36,
                color: c.onPrimaryContainer,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Payday · $_payday',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: c.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        alignment: WrapAlignment.spaceEvenly,
        children: [
          for (final entry in CalendarEvent.payday.choices.entries)
            IconButton.filledTonal(
              tooltip: entry.key,
              isSelected: _payday == entry.key,
              icon: Icon(entry.value),
              style: IconButton.styleFrom(
                backgroundColor: _payday == entry.key
                    ? c.primary
                    : c.surfaceContainerHighest,
                foregroundColor: _payday == entry.key
                    ? c.onPrimary
                    : c.onSurface,
              ),
              onPressed: () => setState(() => _payday = entry.key),
            ),
        ],
      ),
    ];
  }

  List<Widget> _scenery(ColorScheme c) => [
    ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: c.primaryContainer,
        child: CustomPaint(
          painter: PassPainter(
            c.primaryContainer,
            FieldbookCover.silhouette(c),
            c.tertiary,
            scenery: _view,
            hour: DateTime.now().hour,
          ),
          size: const Size(double.infinity, 104),
        ),
      ),
    ),
    const SizedBox(height: 10),
    Wrap(
      spacing: 6,
      children: [
        for (final entry in SettingsProvider.backdrops.entries)
          if (entry.key != 'rotate')
            ChoiceChip(
              label: Text(entry.value),
              selected: _view == entry.key,
              onSelected: (_) => setState(() => _view = entry.key),
            ),
      ],
    ),
  ];

  Widget _place() => FutureBuilder<List<PlaceCardDesign>>(
    future: PlaceCardDesign.bundled,
    builder: (context, snap) {
      if (snap.hasError) return const Text('Couldn’t load the sample cards.');
      if (!snap.hasData) {
        return const SizedBox(
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final cards = snap.requireData;
      final design = cards[_card];
      final (paper, ink) = placeCardColors(
        Theme.of(context).colorScheme,
        'original',
        design,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlaceCardSurface(
            paper: paper,
            ink: ink,
            artwork: design.id,
            custom: design,
            mirror: false,
            strength: .28,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 32, 18, 32),
              child: Text(
                'Garden of Dreams',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: ink, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              for (final (i, d) in cards.indexed)
                ChoiceChip(
                  label: Text(d.name),
                  selected: i == _card,
                  onSelected: (_) => setState(() => _card = i),
                ),
            ],
          ),
        ],
      );
    },
  );
}

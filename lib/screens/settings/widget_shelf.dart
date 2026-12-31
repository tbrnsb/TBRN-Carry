part of 'widgets_screen.dart';

class WidgetsScreen extends StatelessWidget {
  const WidgetsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider?>();
    final ledger = context.watch<TransactionProvider?>();
    final journeys = context.watch<JourneyProvider?>();
    final schedules = context.watch<ScheduleProvider?>();
    final commutes = context.watch<CommuteProvider?>();
    final snapshot = settings != null && ledger != null
        ? HomeWidgetSnapshotBuilder.build(
            settings: settings,
            transactions: ledger,
            journeys: journeys,
          )
        : null;
    final hidden = settings?.hideWidgetAmounts ?? false;
    final theme = Theme.of(context);
    final wide =
        MediaQuery.sizeOf(context).width >= 370 &&
        MediaQuery.textScalerOf(context).scale(14) <= 15.5;
    Widget card(LauncherCard kind) {
      final style = settings?.widgetStyle(kind) ?? const WidgetStyle();
      final hide = hidden || style.hidden;
      final compact =
          wide &&
          [
            LauncherCard.money,
            LauncherCard.graph,
            LauncherCard.journey,
            LauncherCard.budget,
          ].contains(kind);
      return Semantics(
        button: true,
        child: InkWell(
          key: ValueKey('shelf-${kind.name}'),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) =>
                _WidgetEditor(card: kind, snapshot: snapshot, style: style),
          ),
          borderRadius: BorderRadius.circular(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final size = compact
                      ? WidgetMiniatureSize.twoByTwo
                      : WidgetMiniatureSize.fourByTwo;
                  final preview = _launcherPreview(
                    card: kind,
                    size: size,
                    cell: 80,
                    style: style,
                    hide: hide,
                    snapshot: snapshot,
                    settings: settings,
                    ledger: ledger,
                    commutes: commutes,
                    schedules: schedules,
                  );
                  return RepaintBoundary(
                    child: IgnorePointer(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Theme(
                          data: style.forCard(theme, kind),
                          child: preview,
                        ),
                      ),
                    ),
                  );
                },
              ),
              SizedBox(
                height: hide ? 74 : 50,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            kind.label,
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (hide)
                            Text(
                              kind == LauncherCard.overview
                                  ? 'Scene only'
                                  : 'Hidden',
                              style: theme.textTheme.labelSmall,
                            ),
                        ],
                      ),
                    ),
                    CircleAvatar(
                      radius: 14,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.add_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget pair(LauncherCard a, LauncherCard b) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: card(a)),
              const SizedBox(width: 12),
              Expanded(child: card(b)),
            ],
          )
        : Column(children: [card(a), card(b)]);
    return Scaffold(
      appBar: AppBar(title: const Text('Widgets')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 570),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
            children: [
              if (settings != null) ...[
                SwitchListTile(
                  title: const Text('Hide amounts'),
                  subtitle: const Text('Applies to all widgets'),
                  value: hidden,
                  onChanged: settings.setHideWidgetAmounts,
                ),
                ListTile(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: const Text('Nudge voice'),
                  subtitle: Text(settings.nudgeVoice.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const NudgeVoiceScreen(),
                    ),
                  ),
                ),
              ],
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Home screen',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const WidgetSizesScreen(),
                      ),
                    ),
                    child: const Text('All sizes'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              card(LauncherCard.overview),
              const SizedBox(height: 6),
              pair(LauncherCard.money, LauncherCard.graph),
              const SizedBox(height: 6),
              card(LauncherCard.nudge),
              const SizedBox(height: 6),
              pair(LauncherCard.journey, LauncherCard.budget),
              const SizedBox(height: 6),
              card(LauncherCard.commute),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../services/local_roads.dart';
import '../../theme/app_theme.dart';

String travelLabel(RoadMode? mode) => switch (mode) {
  RoadMode.walking => 'Walking',
  RoadMode.cycling => 'Cycling',
  RoadMode.driving => 'Driving',
  null => 'Recorded GPS',
};

class RouteControls extends StatelessWidget {
  const RouteControls({
    super.key,
    required this.distance,
    required this.duration,
    this.fixStatus,
    required this.status,
    required this.configure,
    required this.gaps,
    required this.showGaps,
    required this.joins,
    this.compare,
  });
  final String distance, duration, status;
  final String? fixStatus;
  final int gaps, joins;
  final VoidCallback configure, showGaps;
  final VoidCallback? compare;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(distance, style: AppType.screenTitleOf(context)),
                  Text(duration, style: AppType.body(colors)),
                  if (fixStatus != null)
                    Text(fixStatus!, style: AppType.meta(colors)),
                ],
              ),
              if (joins > 0)
                Text('Dashes mark time at a stop', style: AppType.meta(colors)),
              Row(
                children: [
                  Flexible(
                    child: TextButton.icon(
                      key: const ValueKey('route-method'),
                      onPressed: configure,
                      icon: const Icon(Icons.tune_rounded),
                      label: Text(status),
                    ),
                  ),
                  if (gaps > 0)
                    TextButton.icon(
                      key: const ValueKey('map-gap-details'),
                      onPressed: showGaps,
                      icon: const Icon(Icons.gps_off_outlined),
                      label: Text(gaps == 1 ? '1 gap' : '$gaps gaps'),
                    ),
                  if (compare != null)
                    IconButton(
                      key: const ValueKey('map-compare-roads'),
                      onPressed: compare,
                      tooltip: 'Compare paths',
                      icon: const Icon(Icons.compare_outlined),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> chooseRoadMode(
  BuildContext context,
  RoadMode? selected,
  int adjusted,
  bool failed,
  ValueChanged<RoadMode?> choose,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('How to draw the route', style: AppType.screenTitleOf(context)),
        const SizedBox(height: 8),
        const Text(
          'Offline Nepal roads can align nearby GPS points as you travel. Uncertain points stay where they were recorded. Your distance and original path stay unchanged.',
        ),
        if (selected != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              failed
                  ? 'Road data unavailable. Tap a travel mode to retry.'
                  : adjusted == 0
                  ? 'Showing recorded GPS. No points adjusted yet.'
                  : '$adjusted visible ${adjusted == 1 ? "point" : "points"} aligned to roads.',
            ),
          ),
        const SizedBox(height: 12),
        for (final mode in <RoadMode?>[...RoadMode.values, null])
          ListTile(
            selected: mode == selected,
            contentPadding: EdgeInsets.zero,
            leading: Icon(switch (mode) {
              RoadMode.walking => Icons.directions_walk,
              RoadMode.cycling => Icons.directions_bike,
              RoadMode.driving => Icons.directions_car_outlined,
              null => Icons.gps_fixed,
            }),
            title: Text(travelLabel(mode)),
            trailing: mode == selected ? const Icon(Icons.check_rounded) : null,
            onTap: () {
              Navigator.pop(context);
              choose(mode);
            },
          ),
      ],
    ),
  ),
);

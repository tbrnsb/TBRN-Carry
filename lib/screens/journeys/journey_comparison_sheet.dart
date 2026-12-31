import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/journey_comparison.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

/// Opens the any-two-stops comparison sheet for [journey].
///
/// The sheet is read-only: it derives every figure from the stored stops and
/// the recorded track, so it works the same on a running trip and on a filed
/// one.
Future<void> showJourneyComparisonSheet(
  BuildContext context, {
  required Journey journey,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => JourneyComparisonSheet(journey: journey),
  );
}

/// Compare any two stops without inventing a path between them.
///
/// From/To are the DISPLAY route's stops, so a folded `Reached X` waypoint is
/// not offered twice. The rows below are the live answer: total time, the
/// intermediate stops and their names, the time spent at them, the moving
/// time, and the recorded distance (or "No path recorded").
class JourneyComparisonSheet extends StatefulWidget {
  const JourneyComparisonSheet({super.key, required this.journey});

  final Journey journey;

  @override
  State<JourneyComparisonSheet> createState() => _JourneyComparisonSheetState();
}

class _JourneyComparisonSheetState extends State<JourneyComparisonSheet> {
  String? _fromId;
  String? _toId;

  List<JourneyStop> get _route => widget.journey.displayRouteStops;

  @override
  void initState() {
    super.initState();
    final route = _route;
    if (route.isNotEmpty) {
      _fromId = route.first.id;
      _toId = route.length > 1 ? route.last.id : null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final route = _route;
    final track = context.watch<JourneyTrackProvider?>()?.trackFor(
      widget.journey.id,
    );
    final comparison = _fromId != null && _toId != null
        ? compareJourneyStops(
            widget.journey,
            track,
            fromStopId: _fromId!,
            toStopId: _toId!,
          )
        : JourneyComparison.error('Choose two stops to compare.');

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Compare stops',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Times and distance are read from this trip’s record.',
              style: AppType.meta(scheme),
            ),
            const SizedBox(height: AppSpacing.md),
            if (route.length > 2)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < route.length - 1; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('${i + 1} → ${i + 2}'),
                          tooltip: '${route[i].name} to ${route[i + 1].name}',
                          selected:
                              route[i].id == _fromId &&
                              route[i + 1].id == _toId,
                          onSelected: (_) => setState(() {
                            _fromId = route[i].id;
                            _toId = route[i + 1].id;
                          }),
                        ),
                      ),
                    ActionChip(
                      label: const Text('Whole trip'),
                      onPressed: () => setState(() {
                        _fromId = route.first.id;
                        _toId = route.last.id;
                      }),
                    ),
                  ],
                ),
              ),
            _StopPicker(
              key: const ValueKey('compare-from'),
              label: 'From',
              value: _fromId,
              route: route,
              onChanged: (value) => setState(() => _fromId = value),
            ),
            const SizedBox(height: AppSpacing.sm),
            _StopPicker(
              key: const ValueKey('compare-to'),
              label: 'To',
              value: _toId,
              route: route,
              onChanged: (value) => setState(() => _toId = value),
            ),
            const SizedBox(height: AppSpacing.md),
            if (comparison.hasError)
              Container(
                key: const ValueKey('compare-error'),
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: AppRadii.surfaceRadius,
                ),
                child: Text(
                  comparison.error!,
                  style: AppType.body(scheme).copyWith(color: scheme.error),
                ),
              )
            else ...[
              _ResultRow(
                key: const ValueKey('compare-total'),
                label: 'Total time',
                value: _durationText(comparison.elapsed),
              ),
              _ResultRow(
                key: const ValueKey('compare-stops-row'),
                label: 'Stops in between',
                value: _stopsText(comparison),
              ),
              _ResultRow(
                key: const ValueKey('compare-dwell'),
                label: 'Time at stops',
                value: _durationText(comparison.dwell),
              ),
              _ResultRow(
                key: const ValueKey('compare-moving'),
                label: 'Moving time',
                value: _durationText(comparison.moving),
              ),
              _ResultRow(
                key: const ValueKey('compare-distance'),
                label: 'Distance',
                value: comparison.distanceMeters == null
                    ? 'No path recorded'
                    : AppFormat.distance(comparison.distanceMeters!),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
          ],
        ),
      ),
    );
  }

  String _durationText(Duration? duration) {
    if (duration == null) return '—';
    return AppFormat.duration(duration.inMinutes.toDouble());
  }

  String _stopsText(JourneyComparison comparison) {
    final stops = comparison.intermediateStops;
    if (stops.isEmpty) return 'None';
    final names = stops.map((stop) => stop.name).join(', ');
    return '${stops.length} · $names';
  }
}

class _StopPicker extends StatelessWidget {
  const _StopPicker({
    super.key,
    required this.label,
    required this.value,
    required this.route,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<JourneyStop> route;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      // The field is rebuilt as the selection changes; `initialValue` seeds
      // the form state and the dropdown owns the selection afterwards.
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final stop in route)
          DropdownMenuItem(
            value: stop.id,
            child: Text(
              '${stop.name} · ${stopRoleLabel(stop.role)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: route.length < 2 ? null : onChanged,
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppType.meta(scheme)),
          const SizedBox(height: 2),
          Text(value, style: AppType.rowTitle(scheme)),
        ],
      ),
    );
  }
}

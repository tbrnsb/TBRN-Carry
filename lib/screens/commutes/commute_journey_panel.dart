import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/commute.dart';
import '../../models/index.dart';
import '../../providers/journey_track_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/commute_analysis.dart';
import '../../services/commute_provider.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';
import '../../widgets/widgets.dart';
import 'commute_widgets.dart';

class CommuteJourneyPanel extends StatelessWidget {
  const CommuteJourneyPanel({
    super.key,
    required this.journey,
    this.onEnableLocation,
  });
  final Journey journey;
  final VoidCallback? onEnableLocation;

  String _activeGpsLabel({
    required CommuteRecordingMode mode,
    required JourneyTrackProvider tracks,
    required JourneyTrack? track,
    required bool recordingEnabled,
  }) {
    if (mode == CommuteRecordingMode.estimated) return 'No GPS recording';
    final usingReference = mode == CommuteRecordingMode.usual;
    if (!usingReference && !recordingEnabled) {
      return 'GPS path recording is off';
    }
    final pausedLabel = usingReference
        ? 'Location checks paused'
        : 'GPS path recording paused';
    if (journey.currentWaypoint != null) return pausedLabel;

    if (tracks.trackingJourneyId != null &&
        tracks.trackingJourneyId != journey.id) {
      return 'Trip location is inactive';
    }
    final hasFix = track?.points.isNotEmpty == true;
    final gap = track?.gaps.lastOrNull;
    return switch (tracks.status) {
      TrackStatus.permissionDenied => 'Location permission needed',
      TrackStatus.serviceDisabled => 'Phone location is off',
      TrackStatus.error => 'Trip location unavailable',
      TrackStatus.idle => 'GPS has not started',
      TrackStatus.paused => pausedLabel,
      TrackStatus.tracking when usingReference => 'Location checks active',
      TrackStatus.tracking when !tracks.isRecordingPath =>
        'GPS path recording is off',
      TrackStatus.tracking when tracks.error != null =>
        'Could not save the GPS path',
      TrackStatus.tracking
          when gap?.isOpen == true && gap?.reason == 'signal unavailable' =>
        'GPS signal lost',
      TrackStatus.tracking when !hasFix => 'Waiting for a GPS fix',
      TrackStatus.tracking => 'Recording GPS path',
    };
  }

  Future<void> _delete(BuildContext context, CommuteProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this recording?'),
        content: const Text(
          'The GPS path will be removed. Journey times and expenses will stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete recording'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await provider.tracks.deleteTrack(journey.id);
    if (context.mounted && provider.tracks.trackFor(journey.id) != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete the recording.')),
      );
    }
  }

  Future<void> _share(
    BuildContext context,
    CommuteProvider provider,
    JourneyTrack track,
  ) async {
    final segments = provider
        .sharingSegments(journey, track)
        .where((piece) => piece.length >= 2)
        .toList();
    final messenger = ScaffoldMessenger.of(context);
    if (segments.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('There is no shareable path beyond the hidden areas.'),
        ),
      );
      return;
    }
    try {
      final file = await writeCommuteGpx(segments);
      if (!context.mounted) return;
      final anchor = context.findRenderObject();
      final bounds = anchor is RenderBox && anchor.hasSize
          ? anchor.localToGlobal(Offset.zero) & anchor.size
          : null;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/gpx+xml')],
          sharePositionOrigin: bounds,
          subject: 'Commute recording',
        ),
      );
    } on Exception {
      if (context.mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not share the recording.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final commute = journey.commute;
    final provider = context.watch<CommuteProvider?>();
    if (commute == null || provider == null) return const SizedBox.shrink();
    final route = provider.routeById(commute.routeId);
    final mode = commute.mode;
    final now = clock.now();
    final active = journey.isRunning;
    final tracks = context.watch<JourneyTrackProvider?>() ?? provider.tracks;
    final recordingEnabled = context.select<SettingsProvider?, bool>(
      (settings) => settings?.recordTripPath ?? true,
    );
    final actual = tracks.trackFor(journey.id);
    final usableTrack = actual != null && !actual.isEmpty;
    final ref = mode == CommuteRecordingMode.usual
        ? commute.referenceJourneyId
        : null;
    final reference = ref == null ? null : tracks.trackFor(ref);
    final shown = reference ?? actual;
    final sampled = provider.sampledDwell(journey);
    final stopped = commuteStoppedTime(journey, now: now);
    final prediction = mode == CommuteRecordingMode.estimated
        ? null
        : provider.predictionFor(
            commute.routeId,
            journey.startTime,
            excluding: journey.id,
          );
    final arrived = provider.arrived(journey);
    final eta = active && !arrived
        ? prediction?.arrival(
            journey.startTime,
            now,
            stopped: stopped > sampled ? stopped : sampled,
          )
        : null;
    final roles = DesignRoles.of(context);
    final colors = Theme.of(context).colorScheme;
    final modeLabel = switch (mode) {
      CommuteRecordingMode.full =>
        active ? 'Full route mode' : 'Full recording',
      CommuteRecordingMode.usual => 'Usual route',
      CommuteRecordingMode.switched => 'Partial recording',
      CommuteRecordingMode.estimated => 'Estimated journey',
    };
    final pathLabel = switch (mode) {
      CommuteRecordingMode.usual =>
        reference == null
            ? 'Reference path unavailable'
            : 'Reused reference path',
      CommuteRecordingMode.estimated => 'No GPS recording',
      CommuteRecordingMode.switched =>
        usableTrack
            ? 'GPS path after switching'
            : 'Waiting for a recorded path',
      CommuteRecordingMode.full =>
        usableTrack ? 'Recorded GPS path' : 'No GPS path available',
    };
    final gpsLabel = active
        ? _activeGpsLabel(
            mode: mode,
            tracks: tracks,
            track: actual,
            recordingEnabled: recordingEnabled,
          )
        : null;
    final history = prediction == null
        ? null
        : [
            CommuteFact(
              label: 'Usual duration',
              value: commuteDuration(prediction.typical),
            ),
            CommuteFact(
              label: 'Fastest',
              value: commuteDuration(prediction.fastest),
            ),
            CommuteFact(
              label: 'Previous trip',
              value: commuteDuration(prediction.previous),
            ),
          ];
    return Padding(
      padding: active
          ? const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.md)
          : const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: AppSection(
        title: active && route != null
            ? '$modeLabel · ${route.methodAndVariant}'
            : modeLabel,
        children: [
          if (!active && route != null)
            Text(
              route.methodAndVariant,
              style: AppType.meta(colors).copyWith(color: roles.sub),
            ),
          // The active journey header already gives the exact departure.
          if (!active)
            CommuteFact(
              label: mode == CommuteRecordingMode.estimated
                  ? 'Left around'
                  : 'Started',
              value: DateFormat.jm().format(journey.startTime),
            ),
          if (mode == CommuteRecordingMode.estimated && journey.endTime != null)
            CommuteFact(
              label: 'Arrived around',
              value: DateFormat.jm().format(journey.endTime!),
            ),
          if (eta != null)
            CommuteFact(
              label: 'Expected arrival',
              value: DateFormat.jm().format(eta),
            ),
          if (arrived)
            CommuteFact(label: 'At destination', value: journey.destination),
          if (gpsLabel != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text(
                gpsLabel,
                key: const ValueKey('commute-gps-status'),
                style: AppType.meta(colors).copyWith(color: roles.text),
              ),
            ),
            if ((tracks.status == TrackStatus.permissionDenied ||
                    tracks.status == TrackStatus.idle ||
                    tracks.status == TrackStatus.error) &&
                mode != CommuteRecordingMode.estimated &&
                (recordingEnabled || mode == CommuteRecordingMode.usual) &&
                onEnableLocation != null)
              AppButton.tertiary(
                label: tracks.status == TrackStatus.permissionDenied
                    ? 'Enable trip location'
                    : 'Retry GPS',
                icon: Icons.location_on_outlined,
                onPressed: onEnableLocation,
              ),
            if (!arrived && prediction == null)
              Text(
                'Arrival estimates need three comparable journeys.',
                style: AppType.meta(colors).copyWith(color: roles.sub),
              ),
            if ((actual?.interruptions ?? 0) > 0)
              CommuteFact(label: 'GPS gaps', value: '${actual!.interruptions}'),
          ],
          if (!active && history != null) ...history,
          if (stopped > Duration.zero)
            CommuteFact(label: 'Time stopped', value: commuteDuration(stopped)),
          if (sampled > Duration.zero && stopped == Duration.zero)
            CommuteFact(
              label: 'Estimated time stopped',
              value: commuteDuration(sampled),
            ),
          if (active && mode == CommuteRecordingMode.usual) ...[
            if (provider.hasDeviation(journey)) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'You may have deviated from the usual route.',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            AppButton.secondary(
              label: 'Switch to full recording',
              icon: Icons.gps_fixed_rounded,
              onPressed: () async {
                if (await enableFullCommuteRecording(context) &&
                    context.mounted) {
                  await provider.switchToFull(journey);
                }
              },
            ),
          ],
          if (active && history != null)
            ExpansionTile(
              key: const PageStorageKey('commute-history'),
              tilePadding: EdgeInsets.zero,
              title: Text('Past commutes', style: AppType.body(colors)),
              children: history,
            ),
          if (!active ||
              mode == CommuteRecordingMode.usual ||
              (shown != null && !shown.isEmpty)) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              pathLabel,
              style: AppType.label(colors).copyWith(color: roles.text),
            ),
          ],
          if (shown != null && !shown.isEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            _PathPreview(
              track: shown,
              label: pathLabel,
              reference: reference != null,
            ),
            CommuteFact(
              label: reference != null
                  ? 'Reference distance'
                  : 'Recorded distance',
              value: shown.distanceText,
            ),
          ],
          if (!active && actual != null)
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                if (usableTrack)
                  AppButton.tertiary(
                    label: 'Share recording',
                    icon: Icons.ios_share_rounded,
                    onPressed: () => _share(context, provider, actual),
                  ),
                AppButton.tertiary(
                  label: 'Delete recording',
                  icon: Icons.delete_outline_rounded,
                  onPressed: () => _delete(context, provider),
                ),
              ],
            ),
          Divider(height: AppSpacing.lg, color: roles.line),
        ],
      ),
    );
  }
}

class _PathPreview extends StatelessWidget {
  const _PathPreview({
    required this.track,
    required this.label,
    required this.reference,
  });
  final JourneyTrack track;
  final String label;
  final bool reference;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return Semantics(
      image: true,
      label: '$label, ${track.distanceText}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: roles.line),
          borderRadius: BorderRadius.circular(16),
          color: roles.surface,
        ),
        child: SizedBox(
          height: 130,
          width: double.infinity,
          child: CustomPaint(
            painter: _PathPainter(track, roles.primary, reference),
          ),
        ),
      ),
    );
  }
}

class _PathPainter extends CustomPainter {
  const _PathPainter(this.track, this.color, this.reference);
  final JourneyTrack track;
  final Color color;
  final bool reference;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 28 || size.height <= 28) return;
    final segments = track.simplifiedSegments(limit: 300);
    final first = segments.firstOrNull?.firstOrNull;
    if (first == null) return;
    final longitudeScale = math
        .cos(first.latitude * math.pi / 180)
        .abs()
        .clamp(0.0001, 1.0);
    Offset project(TrackPoint point) => Offset(
      (((point.longitude - first.longitude + 540) % 360) - 180) *
          longitudeScale,
      first.latitude - point.latitude,
    );
    var left = 0.0;
    var right = 0.0;
    var top = 0.0;
    var bottom = 0.0;
    final lines = [
      for (final segment in segments)
        [for (final point in segment) project(point)],
    ];
    for (final line in lines) {
      for (final point in line) {
        left = math.min(left, point.dx);
        right = math.max(right, point.dx);
        top = math.min(top, point.dy);
        bottom = math.max(bottom, point.dy);
      }
    }
    final scale = math.min(
      (size.width - 28) / math.max(right - left, 0.00001),
      (size.height - 28) / math.max(bottom - top, 0.00001),
    );
    Offset toCanvas(Offset point) =>
        size.center(Offset.zero) +
        (point - Offset((left + right) / 2, (top + bottom) / 2)) * scale;
    final trace = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final line in lines) {
      if (line.isEmpty) continue;
      final path = Path()..addPolygon(line.map(toCanvas).toList(), false);
      if (reference) {
        for (final measure in path.computeMetrics()) {
          for (var distance = 0.0; distance < measure.length; distance += 9) {
            canvas.drawPath(
              measure.extractPath(
                distance,
                math.min(distance + 4, measure.length),
              ),
              trace,
            );
          }
        }
      } else {
        canvas.drawPath(path, trace);
      }
    }
    canvas.drawCircle(
      toCanvas(project(track.points.first)),
      4,
      Paint()..color = color,
    );
    canvas.drawCircle(toCanvas(project(track.points.last)), 5, trace);
  }

  @override
  bool shouldRepaint(_PathPainter oldDelegate) =>
      track != oldDelegate.track ||
      color != oldDelegate.color ||
      reference != oldDelegate.reference;
}

Future<File> writeCommuteGpx(List<List<TrackPoint>> segments) async {
  final file = File(
    '${(await Directory.systemTemp.createTemp('tbrn_commute_')).path}/commute.gpx',
  );
  final gpx = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<gpx version="1.1" creator="TBRN Carry" xmlns="http://www.topografix.com/GPX/1/1"><trk>',
  );
  for (final segment in segments) {
    gpx.write('<trkseg>');
    for (final point in segment) {
      gpx.write(
        '<trkpt lat="${point.latitude}" lon="${point.longitude}">'
        '<time>${point.at.toUtc().toIso8601String()}</time></trkpt>',
      );
    }
    gpx.write('</trkseg>');
  }
  gpx.write('</trk></gpx>');
  return file.writeAsString(gpx.toString());
}

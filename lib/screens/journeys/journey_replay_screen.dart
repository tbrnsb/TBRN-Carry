import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../models/index.dart';
import '../../services/app_haptics.dart';
import '../../services/journey_replay.dart';
import '../../utils/format.dart';
import '../../widgets/press_scale.dart';
import '../map/offline_road_layer.dart';

class JourneyReplayScreen extends StatefulWidget {
  const JourneyReplayScreen({
    super.key,
    required this.replay,
    required this.title,
  });
  final JourneyReplay replay;
  final String title;

  static void open(BuildContext context, Journey trip, JourneyTrack track) {
    final replay = JourneyReplay.from(trip, track);
    if (replay == null) {
      AppHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Semantics(
            container: true,
            liveRegion: true,
            child: const Text('No connected GPS movement to replay.'),
          ),
        ),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => JourneyReplayScreen(replay: replay, title: trip.title),
      ),
    );
  }

  @override
  State<JourneyReplayScreen> createState() => _JourneyReplayScreenState();
}

class _JourneyReplayScreenState extends State<JourneyReplayScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _map = MapController();
  late final _progress = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _locations = [
    for (final p in widget.replay.points) LatLng(p.latitude, p.longitude),
  ];
  late final _fit = CameraFit.bounds(
    bounds: LatLngBounds.fromPoints(_locations),
    padding: const EdgeInsets.all(32),
    maxZoom: 17,
  );
  late final _clock = DateFormat(
    DateUtils.isSameDay(
          widget.replay.points.first.at.toLocal(),
          widget.replay.points.last.at.toLocal(),
        )
        ? 'h:mm:ss a'
        : 'MMM d, h:mm:ss a',
  );
  int _speed = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _progress.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _progress.isAnimating) {
      setState(() => _progress.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progress.dispose();
    _map.dispose();
    super.dispose();
  }

  void _play() {
    if (_progress.value == 1) _progress.reset();
    _progress.animateTo(
      1,
      duration: widget.replay.duration * ((1 - _progress.value) / _speed),
    );
  }

  void _seek(double value) {
    _progress.value = value.clamp(0, 1);
  }

  void _step(int direction) {
    AppHaptics.select();
    final current = _progress.value;
    var target =
        ((direction == 1 ? (current * 10).floor() : (current * 10).ceil()) +
            direction) /
        10;
    // Include even brief interruptions in a manual tour.
    for (final hold in widget.replay.holds) {
      if ((hold - current) * direction > 0 && (target - hold) * direction > 0) {
        target = hold;
      }
    }
    _seek(target);
  }

  String _status(ReplayFrame frame) {
    final pause = frame.pause;
    if (pause == null) return widget.title;
    final elapsed = pause.elapsed;
    final length = elapsed.inSeconds < 60
        ? '${elapsed.inSeconds}s'
        : elapsed.inMinutes < 60
        ? '${elapsed.inMinutes} min'
        : AppFormat.duration(elapsed.inSeconds / 60);
    return '${pause.label} · $length';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Journey replay'),
        actions: [
          IconButton(
            tooltip: 'Fit route',
            icon: const Icon(Icons.fit_screen_outlined),
            onPressed: () {
              AppHaptics.tap();
              _map.fitCamera(_fit);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCameraFit: _fit,
                  backgroundColor: colors.surfaceContainerLow,
                ),
                children: [
                  const OfflineRoadLayer(compact: true),
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: Builder(
                        builder: (context) {
                          final camera = MapCamera.of(context);
                          return CustomPaint(
                            painter: _RoutePainter(
                              widget.replay,
                              _progress,
                              _locations
                                  .map(camera.latLngToScreenOffset)
                                  .toList(growable: false),
                              colors,
                            ),
                            child: const SizedBox.expand(),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ColoredBox(
              color: colors.surfaceContainerLow,
              child: Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    '© OpenStreetMap contributors',
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            AnimatedBuilder(
              animation: _progress,
              builder: (context, _) {
                final frame = widget.replay.at(_progress.value);
                final time = _clock.format(frame.time.toLocal());
                final playing = _progress.isAnimating;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _status(frame),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                spacing: 8,
                                children: [
                                  Text(
                                    time,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    AppFormat.distance(frame.metres),
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          if (reduced)
                            IconButton(
                              tooltip: 'Step back',
                              disabledColor: colors.onSurface.withValues(
                                alpha: .24,
                              ),
                              icon: const Icon(Icons.skip_previous_rounded),
                              onPressed: _progress.value == 0
                                  ? null
                                  : () => _step(-1),
                            )
                          else
                            PressScale(
                              scale: 0.94,
                              child: IconButton.filled(
                                tooltip: playing
                                    ? 'Pause'
                                    : _progress.value == 1
                                    ? 'Replay'
                                    : 'Play',
                                icon: Icon(
                                  playing
                                      ? Icons.pause_rounded
                                      : _progress.value == 1
                                      ? Icons.replay_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                                onPressed: () {
                                  AppHaptics.tap();
                                  setState(() {
                                    if (playing) {
                                      _progress.stop();
                                    } else {
                                      _play();
                                    }
                                  });
                                },
                              ),
                            ),
                          Expanded(
                            child: Semantics(
                              label: 'Journey position',
                              child: Slider(
                                value: _progress.value,
                                onChanged: _seek,
                                semanticFormatterCallback: (value) =>
                                    _clock.format(
                                      widget.replay.at(value).time.toLocal(),
                                    ),
                              ),
                            ),
                          ),
                          if (reduced)
                            IconButton(
                              tooltip: 'Step forward',
                              disabledColor: colors.onSurface.withValues(
                                alpha: .24,
                              ),
                              icon: const Icon(Icons.skip_next_rounded),
                              onPressed: _progress.value == 1
                                  ? null
                                  : () => _step(1),
                            )
                          else
                            TextButton(
                              onPressed: () {
                                AppHaptics.select();
                                setState(() {
                                  _speed = _speed == 4 ? 1 : _speed + 1;
                                  if (playing) _play();
                                });
                              },
                              child: Text(
                                '$_speed×',
                                semanticsLabel: 'Playback speed $_speed times',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// Only reproject when the camera changes. Playback extends the ink by the
// newly visited points, while seeking backwards restarts the prefix.
class _RoutePainter extends CustomPainter {
  _RoutePainter(this.replay, this.progress, this.points, this.colors)
    : super(repaint: progress) {
    _extend(_guide, 0, points.length - 1);
  }
  final JourneyReplay replay;
  final Animation<double> progress;
  final List<Offset> points;
  final ColorScheme colors;
  final _guide = Path();
  final _ink = Path();
  int _last = -1;

  void _extend(Path path, int first, int last) {
    for (var i = first; i <= last; i++) {
      final p = points[i];
      if (i == 0 || replay.breaks.containsKey(i)) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = replay.at(progress.value);
    final i = frame.index;
    if (i < _last) {
      _ink.reset();
      _last = -1;
    }
    _extend(_ink, _last + 1, i);
    _last = i;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      _guide,
      pen
        ..strokeWidth = 8
        ..color = colors.surface,
    );
    canvas.drawPath(
      _guide,
      pen
        ..strokeWidth = 4
        ..color = colors.outline,
    );
    canvas.drawPath(
      _ink,
      pen
        ..strokeWidth = 5
        ..color = colors.primary,
    );
    var cursor = points[i];
    if (frame.fraction > 0) {
      cursor = Offset.lerp(points[i], points[i + 1], frame.fraction)!;
      canvas.drawLine(points[i], cursor, pen);
    }
    pen.style = PaintingStyle.fill;
    for (final end in [points.first, points.last]) {
      canvas.drawCircle(end, 6, pen..color = colors.onSurface);
      canvas.drawCircle(end, 3.5, pen..color = colors.surface);
    }
    canvas.drawCircle(cursor, 11, pen..color = colors.surface);
    canvas.drawCircle(cursor, 8, pen..color = colors.primary);
    canvas.drawCircle(cursor, 3, pen..color = colors.onPrimary);
  }

  @override
  bool shouldRepaint(_RoutePainter oldDelegate) => true;
}

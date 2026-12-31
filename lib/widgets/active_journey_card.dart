import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/journey_track_provider.dart';
import '../screens/journeys/route_sketch.dart';
import '../services/commute_provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_card.dart';
import 'package:daily_companion/widgets/app_motion.dart';
import 'package:daily_companion/widgets/route_strip.dart';

/// The same active pass opens a trip from Today and Trips.
class ActiveJourneyCard extends StatelessWidget {
  const ActiveJourneyCard({
    super.key,
    required this.journey,
    required this.onOpen,
    required this.onHeadingHome,
    required this.onComplete,
    this.overview = false,
    this.spent = 0,
    this.currencySymbol = AppFormat.rupeeSymbol,
    this.packLabel,
  });

  final bool overview;
  final Journey journey;
  final VoidCallback onOpen;

  /// "Heading home": the packing recap that ends the trip and can start the
  /// return leg.
  final VoidCallback onHeadingHome;

  /// "Complete": stamps the end without the recap.
  final VoidCallback onComplete;

  /// What the trip has cost so far, and the symbol it is written in.
  final double spent;
  final String currencySymbol;

  /// "Pack 4/9", or null when the trip has no pack with items in it. Supplied
  /// by the screen from the checklist provider so Overview and Trips cannot
  /// count the same pack differently.
  final String? packLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final darkTicket = overview && scheme.brightness == Brightness.dark;
    final ink = darkTicket ? scheme.onSurface : scheme.onPrimaryContainer;
    final face = darkTicket
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: .10),
            scheme.surface,
          )
        : scheme.primaryContainer;
    final meta = AppType.meta(scheme).copyWith(color: ink);
    final day = journey.dayIndex;
    final next = journey.nextStop?.name.trim();
    final title = journey.customTitle.trim();
    final departure = displayDay(
      journey.startTime,
      DateFormat('MMM d, h:mm a'),
      year: false,
      time: 'h:mm a',
    );
    final status = Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PulsingDot(key: const ValueKey('active-journey-dot'), color: ink),
            const SizedBox(width: 8),
            Text(
              'On the road',
              style: AppType.label(scheme).copyWith(color: ink),
            ),
          ],
        ),
        Text(journey.durationText, style: meta),
        if (day != null)
          Text(
            'Day $day of ${journey.dayCount}',
            key: const ValueKey('active-journey-day'),
            style: meta,
          ),
      ],
    );
    final info = InkWell(
      key: overview ? const ValueKey('open-journey') : null,
      onTap: onOpen,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, overview ? 0 : 18, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RouteStrip(
              origin: journey.origin,
              destination: journey.destination,
              placeFirst: true,
              color: ink,
              destinationStyle: AppType.screenTitleOf(context).copyWith(
                color: ink,
                fontSize: overview ? 25 : 29,
                letterSpacing: -.6,
              ),
            ),
            if (title.isNotEmpty && title != journey.destination.trim()) ...[
              const SizedBox(height: 4),
              Text(
                title,
                style: meta,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (next != null &&
                next.isNotEmpty &&
                next.toLowerCase() != journey.destination.trim().toLowerCase())
              Text('Next: $next', style: meta),
            if (!overview)
              _TripStatus(
                key: ValueKey(journey.id),
                journey: journey,
                status: status,
              ),
            if (packLabel != null) ...[
              const SizedBox(height: 4),
              Text(
                packLabel!,
                key: const ValueKey('active-journey-pack'),
                style: meta,
              ),
            ],
            const SizedBox(height: 12),
            _TearLine(ink),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 4,
              children: [
                Text('Left $departure${overview ? '' : '.'}', style: meta),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(overview ? 'Spent' : 'Spent so far', style: meta),
                    AmountText(
                      spent,
                      key: const ValueKey('active-journey-spent'),
                      role: AmountRole.inline,
                      symbol: currencySymbol,
                      color: ink,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return AppCard(
      color: face,
      borderColor: darkTicket ? scheme.primary.withValues(alpha: .32) : face,
      padding: EdgeInsets.zero,
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (overview)
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 4),
              child: Row(
                children: [
                  Expanded(child: status),
                  _actions(ink),
                ],
              ),
            ),
          Semantics(button: true, hint: 'Open journey', child: info),
          if (!overview)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 12),
              child: Row(
                children: [
                  Expanded(
                    child: AppButton.secondary(
                      key: const ValueKey('open-journey'),
                      label: 'View journey',
                      inkColor: ink,
                      onPressed: onOpen,
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    key: const ValueKey('journey-quick-expense'),
                    tooltip: 'Add trip expense',
                    icon: Icon(Icons.post_add_rounded, color: ink),
                    onPressed: () => AddExpenseSheet.show(
                      context,
                      initialJourneyId: journey.id,
                    ),
                  ),
                  _actions(ink),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _actions([Color? color]) => PopupMenuButton<String>(
    key: const ValueKey('journey-overflow'),
    tooltip: 'Trip actions',
    icon: Icon(Icons.more_horiz_rounded, size: 20, color: color),
    padding: EdgeInsets.zero,
    onSelected: (value) {
      switch (value) {
        case 'heading-home':
          onHeadingHome();
        case 'complete':
          onComplete();
      }
    },
    itemBuilder: (context) => const [
      PopupMenuItem<String>(
        key: ValueKey('heading-home'),
        value: 'heading-home',
        child: Text('Heading home'),
      ),
      PopupMenuItem<String>(
        key: ValueKey('complete-journey'),
        value: 'complete',
        child: Text('Complete'),
      ),
    ],
  );
}

/// Keep the pass compact until the owner asks to see the recorded line.
/// Reuse the privacy-filtered sketch and its separate strokes for GPS gaps.
class _TripStatus extends StatefulWidget {
  const _TripStatus({super.key, required this.journey, required this.status});
  final Journey journey;
  final Widget status;

  @override
  State<_TripStatus> createState() => _TripStatusState();
}

class _TripStatusState extends State<_TripStatus> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final trip = widget.journey;
    final track = context.select<JourneyTrackProvider?, JourneyTrack?>(
      (tracks) => tracks?.trackFor(trip.id),
    );
    if (track == null || track.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: widget.status,
      );
    }
    final colors = Theme.of(context).colorScheme;
    final lines = _open
        ? summarySketch(trip, track, context.watch<CommuteProvider?>())
        : null;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: widget.status),
            IconButton(
              key: const ValueKey('trip-route-toggle'),
              tooltip: _open ? 'Hide recorded route' : 'Show recorded route',
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(
                _open ? Icons.expand_less_rounded : Icons.route_outlined,
                color: colors.onPrimaryContainer,
              ),
            ),
          ],
        ),
        if (lines != null)
          if (lines.any((line) => line.length > 1))
            Material(
              key: const ValueKey('trip-route-preview'),
              color: colors.surface,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Wrap(
                      spacing: 12,
                      children: [
                        Text('Recorded route', style: AppType.label(colors)),
                        Text(track.distanceText, style: AppType.meta(colors)),
                        if (track.interruptions > 0)
                          Text('GPS gaps', style: AppType.meta(colors)),
                      ],
                    ),
                  ),
                  GridPaper(
                    color: colors.outline.withValues(alpha: .17),
                    interval: 24,
                    divisions: 1,
                    subdivisions: 1,
                    child: CustomPaint(
                      painter: RouteSketch(
                        lines,
                        colors.primary,
                        colors.surface,
                      ),
                      size: const Size(double.infinity, 130),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Endpoints hidden',
                      style: AppType.meta(colors),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              'Too little route to show with endpoints hidden.',
              style: AppType.meta(colors)
                  .copyWith(color: colors.onPrimaryContainer),
            ),
      ],
    );
    if (!AppMotion.enabled(context)) return content;
    return AnimatedSize(
      duration: AppMotion.fast,
      alignment: Alignment.topCenter,
      curve: Curves.easeOutCubic,
      child: content,
    );
  }
}

/// The perforation separates live route information from its time and cost.
class _TearLine extends StatelessWidget {
  const _TearLine(this.ink);
  final Color ink;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 1),
    painter: _Perforation(ink, Theme.of(context).scaffoldBackgroundColor),
  );
}

class _Perforation extends CustomPainter {
  const _Perforation(this.ink, this.paper);
  final Color ink, paper;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = ink.withValues(alpha: .4);
    for (double x = 0; x < size.width - 4; x += 8) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), paint..strokeWidth = 1);
    }
    paint.color = paper;
    canvas.drawCircle(const Offset(-16, 0), 7, paint);
    canvas.drawCircle(Offset(size.width + 16, 0), 7, paint);
  }

  @override
  bool shouldRepaint(_Perforation old) => ink != old.ink || paper != old.paper;
}

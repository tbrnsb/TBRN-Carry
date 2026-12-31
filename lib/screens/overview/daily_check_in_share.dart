import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/daily_check_in.dart';
import '../../theme/app_theme.dart';
import '../../theme/design_roles.dart';
import '../../tutorial/practice_mode.dart';
import '../../widgets/app_button.dart';
import '../../widgets/edition.dart';
import 'fieldbook_cover.dart';

/// The preview and exported PNG have the same aggregate-only contents.
class DailyCheckInShare extends StatefulWidget {
  const DailyCheckInShare({super.key, required this.summary});

  final CheckInShareSummary summary;

  static Future<void> open(
    BuildContext context, {
    required CheckInShareSummary summary,
  }) async {
    if (PracticeMode.active) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DailyCheckInShare(summary: summary),
    );
  }

  @override
  State<DailyCheckInShare> createState() => _DailyCheckInShareState();
}

class _DailyCheckInShareState extends State<DailyCheckInShare> {
  static const _fileName = 'tbrn-check-in-progress.png';
  final _imageKey = GlobalKey();
  final _actionKey = GlobalKey();
  bool _busy = false;
  String? _error;

  bool get _saveOnly =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  Future<void> _share() async {
    if (_busy || PracticeMode.active) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final boundary = _imageKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) {
        throw StateError('Progress image is unavailable.');
      }
      final image = await boundary.toImage(pixelRatio: 3);
      final ByteData? png;
      try {
        png = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (!mounted ||
          ModalRoute.isCurrentOf(context) != true ||
          PracticeMode.active) {
        return;
      }
      if (png == null) throw StateError('Could not encode the progress image.');
      final bytes = Uint8List.sublistView(png);
      if (_saveOnly) {
        await FilePicker.platform.saveFile(
          dialogTitle: 'Save check-in progress',
          fileName: _fileName,
          type: FileType.custom,
          allowedExtensions: const ['png'],
          bytes: bytes,
        );
      } else {
        final anchor = _actionKey.currentContext?.findRenderObject();
        final bounds = anchor is RenderBox && anchor.hasSize
            ? anchor.localToGlobal(Offset.zero) & anchor.size
            : null;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, mimeType: 'image/png')],
            fileNameOverrides: const [_fileName],
            sharePositionOrigin: bounds,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = _saveOnly
              ? 'Couldn’t save the image. Try again.'
              : 'Couldn’t share the image. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Progress image', style: AppType.screenTitleOf(context)),
            const SizedBox(height: AppSpacing.sm),
            if (isDaypass) ...[
              RepaintBoundary(
                key: _imageKey,
                child: _ProgressImage(summary: widget.summary),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            Text(
              'The image contains only the totals shown here.',
              style: AppType.meta(scheme),
            ),
            if (_error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(message, style: TextStyle(color: scheme.error)),
              ),
            const SizedBox(height: AppSpacing.md),
            if (!isDaypass) ...[
              RepaintBoundary(
                key: _imageKey,
                child: _ProgressImage(summary: widget.summary),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            AppButton.primary(
              key: _actionKey,
              label: _saveOnly ? 'Save image' : 'Share image',
              icon: _saveOnly ? Icons.download_rounded : Icons.share_outlined,
              onPressed: _busy || PracticeMode.active ? null : _share,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressImage extends StatelessWidget {
  const _ProgressImage({required this.summary});

  final CheckInShareSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final count = summary.totalDays;
    final best = summary.bestStreak;
    final milestone = summary.milestone;
    return ColoredBox(
      key: const ValueKey('check-in-share-image'),
      color: scheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldbookCover(
            scenery: best >= 30
                ? 'valley'
                : best >= 7
                ? 'harbour'
                : 'mill',
            footer: Text(
              milestone == null
                  ? 'Daily check-in'
                  : 'Milestone · $milestone days in a row',
              style: AppType.rowTitle(scheme)
                  .copyWith(color: FieldbookCover.footerInk(context)),
            ),
            child: DefaultTextStyle(
              style: AppType.rowTitle(scheme)
                  .copyWith(color: scheme.onPrimaryContainer),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 14,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        const Text('Best streak'),
                        Text(
                          '$count ${count == 1 ? 'check-in' : 'check-ins'}',
                          style: type.labelLarge?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(
                        text: '$best',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 76,
                          height: 1,
                        ),
                        children: [
                          TextSpan(
                            text: best == 1 ? ' day' : ' days',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
            child: _MilestoneRail(best: best),
          ),
        ],
      ),
    );
  }
}

/// An earned marker uses the same filled check state as the daily calendar.
/// The rail shows milestone thresholds, never individual check-in dates.
class _MilestoneRail extends StatelessWidget {
  const _MilestoneRail({required this.best});

  final int best;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    return Row(
      children: [
        for (final milestone in DailyCheckIn.milestones)
          Expanded(
            child: _MilestoneMarker(
              days: milestone,
              earned: best >= milestone,
              style: AppType.meta(scheme).copyWith(color: roles.sub),
            ),
          ),
      ],
    );
  }
}

class _MilestoneMarker extends StatelessWidget {
  const _MilestoneMarker({
    required this.days,
    required this.earned,
    required this.style,
  });

  final int days;
  final bool earned;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return Semantics(
      label: '$days-day milestone, ${earned ? 'earned' : 'available'}',
      excludeSemantics: true,
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Divider(thickness: 1, color: roles.line),
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: earned ? roles.primary : roles.surface2,
                  border: Border.all(color: earned ? roles.primary : roles.sub),
                ),
                child: earned
                    ? Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: roles.onPrimary,
                      )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('$days', style: style),
        ],
      ),
    );
  }
}

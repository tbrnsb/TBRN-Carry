import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/transactions/add_transaction_sheet.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_motion.dart';

/// The Nudge voice screen: one preview of the voice in action, then the five
/// tones as rows.
///
/// The gallery used to end with a row of voice chips, which made choosing a
/// tone a footnote to adding a widget. A voice is a preference in its own
/// right, and it needs room to show what it will say: the preview card is the
/// same sentence in the selected tone, so the choice is made by reading it
/// rather than by decoding a label.
class NudgeVoiceScreen extends StatelessWidget {
  const NudgeVoiceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = _maybeSettings(context);
    final voice = settings?.nudgeVoice ?? NudgeVoice.sassy;
    final roles = DesignRoles.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Nudge voice')),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          _VoicePreview(voice: voice),
          const SizedBox(height: AppSpacing.md),
          for (final option in NudgeVoice.values) ...[
            AnimatedSelectionScale(
              selected: option == voice,
              child: _VoiceRow(
                voice: option,
                selected: option == voice,
                onTap: settings == null
                    ? null
                    : () {
                        AppHaptics.select();
                        settings.setNudgeVoice(option);
                      },
              ),
            ),
            if (option != NudgeVoice.values.last)
              Container(height: 1, color: roles.line),
          ],
        ],
      ),
    );
  }

  SettingsProvider? _maybeSettings(BuildContext context) {
    try {
      return context.watch<SettingsProvider>();
    } on ProviderNotFoundException {
      return null;
    }
  }
}

/// The 170dp card: the face, the selected line, the week strip and the one
/// action the voice is asking for.
class _VoicePreview extends StatelessWidget {
  const _VoicePreview({required this.voice});

  final NudgeVoice voice;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final sampleStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 20,
      fontWeight: FontWeight.w600,
      fontVariations: const [FontVariation('wght', 600)],
      height: 1.25,
      color: roles.text,
    );

    return Container(
      key: const ValueKey('nudge-voice-preview'),
      height: 170,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: roles.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: roles.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              _FaceIcon(colour: roles.sub),
              const SizedBox(width: 14),
              Expanded(
                child: AppMotion.enabled(context)
                    ? AnimatedSwitcher(
                        duration: AppMotion.medium,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: Text(
                          voice.sample,
                          key: ValueKey('nudge-voice-sample-${voice.name}'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: sampleStyle,
                        ),
                      )
                    : Text(
                        voice.sample,
                        key: ValueKey('nudge-voice-sample-${voice.name}'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: sampleStyle,
                      ),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const _WeekStrip(),
              AppButton.primary(
                key: const ValueKey('nudge-voice-log'),
                label: 'Log now',
                height: 36,
                radius: 18,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                onPressed: () => AddTransactionSheet.show(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Seven small squares and their one-letter labels: the same "did I show up?"
/// strip the launcher card carries, before it is a real week.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip();

  /// Monday-first, matching the mock. True is a logged day.
  static const _logged = <bool>[true, false, true, true, false, false, true];
  static const _labels = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 7; i++)
          SizedBox(
            width: 22,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: _logged[i] ? roles.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: _logged[i] ? null : Border.all(color: roles.sub),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _labels[i],
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.sub,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One voice: the radio square, the name, and the line it says.
class _VoiceRow extends StatelessWidget {
  const _VoiceRow({
    required this.voice,
    required this.selected,
    required this.onTap,
  });

  final NudgeVoice voice;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    final body = Row(
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? roles.primary : roles.sub,
              width: selected ? 6 : 2,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                voice.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  fontVariations: const [FontVariation('wght', 600)],
                  color: roles.text,
                ),
              ),
              if (voice.enabled) ...[
                const SizedBox(height: 2),
                Text(
                  voice.sample,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Bricolage',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                    color: roles.sub,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final constraints = BoxConstraints(minHeight: voice.enabled ? 68 : 56);
    final decoration = BoxDecoration(
      color: selected ? roles.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
    );
    final row = AppMotion.enabled(context)
        ? AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: constraints,
            decoration: decoration,
            child: body,
          )
        : Container(
            constraints: constraints,
            decoration: decoration,
            child: body,
          );

    return Semantics(
      button: true,
      selected: selected,
      label: 'Nudge voice ${voice.label}',
      child: InkWell(
        key: ValueKey('nudge-voice-${voice.name}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: row,
      ),
    );
  }
}

/// The 44dp face, drawn rather than picked from a font: the same circle, line
/// eyes and line mouth as the launcher card's coin.
class _FaceIcon extends StatelessWidget {
  const _FaceIcon({required this.colour});

  final Color colour;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(44),
      painter: _FacePainter(colour),
    );
  }
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.colour);

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.scale(size.shortestSide / 32, size.shortestSide / 32);
    final stroke = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(const Offset(16, 16), 14, stroke);
    canvas.drawPath(
      Path()
        ..moveTo(9, 13)
        ..lineTo(13, 13)
        ..moveTo(19, 13)
        ..lineTo(23, 13)
        ..moveTo(13, 21)
        ..lineTo(19, 21),
      stroke,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) => oldDelegate.colour != colour;
}

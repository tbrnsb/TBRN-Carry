import 'package:flutter/material.dart';

/// A large figure set in the display face, with ambiguous punctuation handed
/// to the body face.
///
/// Doto draws its period as a four-dot cross and its comma as a two-dot tail.
/// At hero size a decimal point can read as a plus ("1,730+50"), and at 1x the
/// difference between the two marks is easy to miss. In Dot, a figure's "."
/// and "," are therefore set in Bricolage, where they have the shapes readers
/// expect; the digits stay in Doto. Every other face is untouched.
class FigureText extends StatelessWidget {
  const FigureText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      figureTextSpan(text, style),
      style: style,
      maxLines: maxLines,
      softWrap: false,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

/// An amount field whose punctuation is set the same way as [FigureText], so
/// a typed decimal point does not turn into a plus while it is being edited.
///
/// The composing region is left to the platform: the field's input formatters
/// only admit digits and a period, so there is no composing text to style.
class FigureEditingController extends TextEditingController {
  FigureEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing ||
        style == null ||
        style.fontFamily != _displayFamily ||
        !_ambiguousPunctuation.hasMatch(text)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return figureTextSpan(text, style);
  }
}

const String _displayFamily = 'Doto';
const String _bodyFamily = 'Bricolage';
final RegExp _ambiguousPunctuation = RegExp('[.,]');

bool _isPunctuation(int rune) => rune == 0x2E || rune == 0x2C;

/// Builds the span [FigureText] paints: Doto digits, Bricolage "." and ",".
///
/// Exposed to [FigureEditingController] so the field and the painted figure
/// cannot drift apart.
TextSpan figureTextSpan(String text, TextStyle style) {
  if (text.isEmpty ||
      style.fontFamily != _displayFamily ||
      !_ambiguousPunctuation.hasMatch(text)) {
    return TextSpan(text: text, style: style);
  }

  final punctuationStyle = style.copyWith(
    fontFamily: _bodyFamily,
    fontWeight: FontWeight.w600,
    fontVariations: const [
      FontVariation('wght', 600),
      FontVariation('wdth', 100),
    ],
    letterSpacing: 0,
  );

  final spans = <TextSpan>[];
  var start = 0;
  var inPunctuation = _isPunctuation(text.codeUnitAt(0));
  for (var i = 1; i <= text.length; i++) {
    final atEnd = i == text.length;
    final isPunctuation = !atEnd && _isPunctuation(text.codeUnitAt(i));
    if (atEnd || isPunctuation != inPunctuation) {
      spans.add(
        TextSpan(
          text: text.substring(start, i),
          style: inPunctuation ? punctuationStyle : style,
        ),
      );
      start = i;
      inPunctuation = isPunctuation;
    }
  }

  return TextSpan(style: style, children: spans);
}

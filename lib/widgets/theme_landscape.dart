import 'valley_painter.dart';

import 'package:flutter/material.dart';

import '../screens/overview/fieldbook_cover.dart';
import '../models/island.dart';
import '../theme/app_palettes.dart';
import '../theme/app_theme.dart';

/// A view across the valley drawn with the candidate's own colours.
/// The preview and app brightness can differ during setup.
class ThemeLandscape extends StatelessWidget {
  const ThemeLandscape({
    super.key,
    required this.name,
    required this.scheme,
    required this.onPreview,
  });
  final String name;
  final ColorScheme scheme;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final sky = scheme.primaryContainer;
    final ink = FieldbookCover.lettering(scheme, null, false);
    final height = (MediaQuery.sizeOf(context).height * .204).clamp(
      142.0,
      192.0,
    );
    return Semantics(
      button: true,
      label: 'Preview $name',
      onTap: onPreview,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: height,
          child: AnimatedSwitcher(
            duration: AppMotion.enabled(context)
                ? const Duration(milliseconds: 240)
                : Duration.zero,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: Stack(
              key: ValueKey((name, scheme)),
              fit: StackFit.expand,
              children: [
                ColoredBox(color: sky),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: ValleyPainter(sky, ink, scheme.primary),
                  ),
                ),
                Positioned(
                  top: 15,
                  left: 18,
                  right: 74,
                  height: height * .24,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        name,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'Bricolage',
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontSize: height < 150 ? 30 : 34,
                          letterSpacing: -1,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: CircleAvatar(
                    radius: 19,
                    backgroundColor: scheme.primary,
                    child: Icon(
                      Icons.open_in_full_rounded,
                      size: 18,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(onTap: onPreview),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A compact sample of the light and dark colours of a theme.
class ThemeInks extends StatelessWidget {
  const ThemeInks(this.palette, {super.key}) : file = null;
  const ThemeInks.imported(this.file, {super.key}) : palette = null;
  final AppPalette? palette;
  final DesignFile? file;

  @override
  Widget build(BuildContext context) {
    final family = palette;
    final dark = family == null ? null : AppPalettes.darkFor(family);
    final light = family == null ? null : AppPalettes.lightFor(family) ?? dark;
    final day = file?.roles(Brightness.light);
    final night = file?.roles(Brightness.dark);
    final foreground = light?.primary ?? file!.light!;
    final back =
        dark?.background ?? night?['background'] ?? const Color(0xff17222b);
    final highlight = dark?.primary ?? file!.dark!;
    final sky =
        day?['island'] ??
        Color.lerp(
          light?.background ?? day?['background'] ?? Colors.white,
          highlight,
          .25,
        )!;
    return Container(
      key: ValueKey('settings-swatch-${family?.name ?? file!.fingerprint}'),
      width: 40,
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: highlight,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: AppRadii.controlRadius,
      ),
      child: CustomPaint(
        painter: _MiniLandscape(
          sky,
          back,
          foreground,
          highlight,
          day?['accent'] ?? light?.tertiary ?? dark?.tertiary ?? highlight,
        ),
      ),
    );
  }
}

/// A small valley cut from the same inks as the full-size theme preview.
class _MiniLandscape extends CustomPainter {
  const _MiniLandscape(this.sky, this.ink, this.ridge, this.light, this.sun);
  final Color sky, ink, ridge, light, sun;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 40, size.height / 40);
    final p = Paint();
    c.drawRect(const Rect.fromLTWH(0, 0, 40, 40), p..color = sky);
    c.drawCircle(const Offset(28, 11.5), 5.3, p..color = sun);
    c.drawPath(
      Path()
        ..moveTo(0, 19)
        ..lineTo(12, 8)
        ..lineTo(23, 19)
        ..lineTo(32, 16)
        ..lineTo(40, 21)
        ..lineTo(40, 40)
        ..lineTo(0, 40)
        ..close(),
      p..color = Color.lerp(sky, ridge, .65)!,
    );
    c.drawPath(
      Path()
        ..moveTo(0, 29)
        ..quadraticBezierTo(19, 26, 40, 15)
        ..lineTo(40, 40)
        ..lineTo(0, 40)
        ..close(),
      p..color = ridge,
    );
    c.drawPath(
      Path()
        ..moveTo(0, 19)
        ..cubicTo(15, 20, 21, 35, 40, 30)
        ..lineTo(40, 40)
        ..lineTo(0, 40)
        ..close(),
      p..color = ink,
    );
    c.drawPath(
      Path()
        ..moveTo(0, 33)
        ..quadraticBezierTo(13, 30, 27, 39)
        ..lineTo(27, 40)
        ..lineTo(0, 40)
        ..close(),
      p..color = light,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_MiniLandscape old) =>
      sky != old.sky ||
      ink != old.ink ||
      ridge != old.ridge ||
      light != old.light ||
      sun != old.sun;
}

class ThemeChoice extends StatelessWidget {
  const ThemeChoice({
    super.key,
    required this.title,
    required this.subtitle,
    required this.swatch,
    required this.selected,
    required this.choose,
    required this.preview,
    required this.previewKey,
    this.badge,
  });
  final String title;
  final String? subtitle, badge;
  final Widget swatch;
  final bool selected;
  final VoidCallback choose, preview;
  final Key previewKey;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(14);
    return Material(
      color: selected
          ? Color.alphaBlend(
              scheme.primary.withValues(alpha: .10),
              scheme.surface,
            )
          : Colors.transparent,
      borderRadius: radius,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              selected: selected,
              button: true,
              child: InkWell(
                onTap: choose,
                borderRadius: radius,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
                  child: Row(
                    children: [
                      swatch,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(title, style: AppType.rowTitle(scheme)),
                                if (badge != null)
                                  Text(
                                    badge!,
                                    key: ValueKey('settings-badge-$badge'),
                                    style: AppType.meta(scheme),
                                  ),
                              ],
                            ),
                            if (subtitle != null)
                              Text(subtitle!, style: AppType.meta(scheme)),
                          ],
                        ),
                      ),
                      if (selected)
                        Padding(
                          padding: const EdgeInsets.only(left: 3),
                          child: Icon(
                            Icons.check_circle_rounded,
                            color: scheme.primary,
                            size: 21,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            key: previewKey,
            onPressed: preview,
            tooltip: 'Preview $title',
            icon: const Icon(Icons.visibility_outlined, size: 21),
            color: scheme.onSurfaceVariant,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ],
      ),
    );
  }
}

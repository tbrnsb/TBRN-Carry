import 'theme_landscape.dart';

import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/press_scale.dart';

/// Tells the shared settings rows to render as a document rather than a card.
///
/// The Quiet settings screen has no leading glyphs and no horizontal inset:
/// labels line up with the section heading. The same widgets are used inside
/// cards elsewhere (a place's notify row), so this is a scope rather than a
/// global restyle.
class SettingsQuietScope extends InheritedWidget {
  const SettingsQuietScope({
    super.key,
    required this.quiet,
    required super.child,
  });

  final bool quiet;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsQuietScope>()?.quiet ??
      false;

  @override
  bool updateShouldNotify(SettingsQuietScope oldWidget) =>
      quiet != oldWidget.quiet;
}

/// A settings row that opens a sheet of choices — a dropdown, in the sense
/// people mean when they ask for one.
///
/// WHY A SHEET AND NOT AN INLINE EXPANDED LIST. The screen this replaced put
/// every option on the page: four theme families with a tagline and a swatch
/// strip each, then a variant control, then three currency rows. That is a
/// screen whose length is decided by how many options it has, so adding a
/// currency pushed the data section further down and the thing most people
/// change most often — how their money looks — was below a theme gallery. One
/// row per setting, whatever the number of options, and the page stops being a
/// list of the implementation.
///
/// WHY A SHEET AND NOT A REAL `DropdownButton`. A dropdown's menu is sized to
/// its widest item and laid out in one column, so an option with a swatch strip
/// or a two-line label does not fit, and a native menu cannot show a live
/// preview of a theme. The sheet is the same gesture and the same affordance
/// with room to put the option on more than one line.
class SettingsOptionRow<T> extends StatelessWidget {
  const SettingsOptionRow({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
    this.supporting,
    this.icon,
    this.titleOf,
    this.subtitleOf,
    this.swatchOf,
    this.badgeOf,
    this.onPreview,
    this.selectedOption,
    this.shrinkValue = false,
  });

  /// What this setting is called, in the section's own terms.
  final String label;

  /// The option currently in force, shown on the row.
  final String value;

  /// Everything that can be chosen.
  final List<T> options;

  /// Called with the chosen option. The caller persists it.
  final void Function(T) onSelected;

  /// A line under the label, so a section header can say what the group is for.
  final String? supporting;

  final IconData? icon;

  /// The headline for one option in the sheet.
  final String Function(T)? titleOf;

  /// The second line for one option, when it needs one.
  final String? Function(T)? subtitleOf;

  /// A live colour strip for one option. The Theme row uses this so a user
  /// picks from what a palette actually looks like instead of from a name.
  final Widget Function(T)? swatchOf;

  /// A short tag beside an option's name — "Default" on the fresh-install
  /// family. It annotates the name rather than replacing it, so the family is
  /// still called what it is called.
  final String? Function(T)? badgeOf;

  /// An optional preview action for one option.
  ///
  /// The Theme sheet uses this: each option row carries a 48dp `Preview`
  /// button that opens the full-screen preview OVER the sheet. Selecting the
  /// option still pops the sheet; previewing does not.
  final T? selectedOption;
  final void Function(T)? onPreview;

  /// Lets the value shrink to fit instead of ellipsising.
  ///
  /// False by default, so every other row trims as before. The Number format
  /// row is the exception: its value IS the demonstration — `1,234,567.89` —
  /// and an ellipsis at the decimals hides exactly what the row exists to
  /// show. A single number has no word break, so wrapping it cannot work;
  /// scaling it down a few percent does, and it stays on one flat line.
  final bool shrinkValue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final roles = DesignRoles.of(context);
    final quiet = SettingsQuietScope.of(context);
    final labelStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.text,
          )
        : AppType.body(scheme);
    final supportingStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 13,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.sub,
          )
        : AppType.meta(scheme);
    final valueStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.sub,
          )
        : AppType.body(
            scheme,
          ).copyWith(color: tokens.textSecondary, fontWeight: FontWeight.w600);

    final labelWidget = Text(
      label,
      maxLines: quiet ? null : 2,
      overflow: quiet ? null : TextOverflow.ellipsis,
      style: labelStyle,
    );
    final supportingWidget = supporting == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              supporting!,
              maxLines: quiet ? null : 2,
              overflow: quiet ? null : TextOverflow.ellipsis,
              style: supportingStyle,
            ),
          );

    final labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [labelWidget, ?supportingWidget],
    );

    return Semantics(
      button: true,
      label: '$label, currently $value',
      child: PressScale(
        child: InkWell(
          onTap: () => _open(context),
          borderRadius: BorderRadius.circular(tokens.controlRadius),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: quiet ? (supporting != null ? 56 : 52) : 0,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: quiet ? 0 : AppSpacing.md,
                vertical: quiet ? AppSpacing.xs : AppSpacing.sm,
              ),
              child: Row(
                // CENTRED, with the glyph and the label column pinned back to the
                // top by their own Aligns below.
                //
                // What this fixes: the value sat level with the row's TITLE on a row
                // that is two lines tall, so it read as part of the title -- dead
                // space under it, and nothing beside the caption. Centred, it sits on
                // the row's own axis instead, which is what makes a column of six
                // values look like a column.
                //
                // It was `start` for everything, which is what kept the icon against
                // the FIRST line of the label. A Row cannot centre one child and
                // top-align another, so the Row centres and those two are pinned back.
                //
                // Centring the value ALONE, inside a `start` Row, does nothing: such a
                // Row hands its children a LOOSE height, so a `Center` around the
                // value has no extra space to centre within and the value does not
                // move. That was built, measured on a device, and shifted by zero
                // pixels -- which is why this is at the Row and not on the Text.
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null && !quiet) ...[
                    // Against the FIRST line of the label, as before. The Row now
                    // centres, so the glyph is pinned back up here, and the nudge
                    // keeps it on the label's optical centre rather than its box top.
                    Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          icon,
                          size: 20,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Expanded(
                    flex: 2,
                    // The Row's `center` hands this a TIGHT height -- the real row
                    // height -- so the value measures against what the row actually
                    // is rather than against a two-line guess. `mainAxisSize.min`
                    // keeps the Column to its own two lines, which is the whole point:
                    // the label sits at the TOP of the row while the value sits in
                    // the MIDDLE of it.
                    child: quiet
                        ? labelColumn
                        : Align(
                            alignment: Alignment.topLeft,
                            child: labelColumn,
                          ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // The value in the secondary tone, so the row reads as "this is
                  // what you have" rather than as another label.
                  //
                  // TIGHT, not loose. A loose Flexible that shrink-wraps a short
                  // value leaves its unused flex share AFTER the last child, so
                  // the trailing chevron stopped 59dp short of the row's right
                  // edge and the value column was crooked. Tight forces the
                  // value's slot to its share; the FittedBox still right-aligns
                  // the text inside it, and the chevron sits on the edge.
                  Flexible(
                    fit: FlexFit.tight,
                    child: shrinkValue
                        // SCALE, not trim: the whole value is drawn, a few percent
                        // smaller when the row is tight. FittedBox cannot shrink a
                        // child that already fits, so short values are untouched.
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              value,
                              maxLines: 1,
                              softWrap: false,
                              style: valueStyle,
                            ),
                          )
                        : Text(
                            value,
                            maxLines: quiet ? null : 1,
                            overflow: quiet ? null : TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: valueStyle,
                          ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Padding(
                    padding: EdgeInsets.only(top: quiet ? 0 : 2),
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: quiet ? roles.sub : tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final chosen = await showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => _OptionSheet<T>(
        label: label,
        options: options,
        selected:
            selectedOption ??
            options.firstWhere(
              (o) => (titleOf?.call(o) ?? '$o') == value,
              orElse: () => options.first,
            ),
        titleOf: titleOf,
        subtitleOf: subtitleOf,
        swatchOf: swatchOf,
        badgeOf: badgeOf,
        onPreview: onPreview,
      ),
    );
    if (chosen != null) {
      AppHaptics.select();
      onSelected(chosen);
    }
  }
}

/// The list of choices, at the height its content wants.
class _OptionSheet<T> extends StatelessWidget {
  const _OptionSheet({
    required this.label,
    required this.options,
    required this.selected,
    this.titleOf,
    this.subtitleOf,
    this.swatchOf,
    this.badgeOf,
    this.onPreview,
  });

  final String label;
  final List<T> options;
  final T selected;
  final String Function(T)? titleOf;
  final String? Function(T)? subtitleOf;
  final Widget Function(T)? swatchOf;
  final String? Function(T)? badgeOf;
  final void Function(T)? onPreview;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final themes = swatchOf != null && onPreview != null;

    return SafeArea(
      child: ConstrainedBox(
        // Tall enough for a list, never taller than the screen, and scrolling
        // past that. A fixed height would either clip a long list or leave a
        // short one floating in an empty sheet.
        constraints: BoxConstraints(
          maxHeight:
              MediaQuery.sizeOf(context).height * (swatchOf == null ? .7 : .90),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: !themes
                  ? Text(label, style: AppType.label(scheme))
                  : Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Choose a theme',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, i) {
                  final option = options[i];
                  final title = titleOf?.call(option) ?? '$option';
                  final subtitle = subtitleOf?.call(option);
                  final swatch = swatchOf?.call(option);
                  final badge = badgeOf?.call(option);
                  final isSelected = option == selected;
                  if (themes) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: ThemeChoice(
                        key: ValueKey('settings-option-$title'),
                        title: title,
                        subtitle: subtitle,
                        swatch: swatch!,
                        selected: isSelected,
                        badge: badge,
                        choose: () => Navigator.pop(context, option),
                        preview: () => onPreview!(option),
                        previewKey: ValueKey('settings-option-preview-$title'),
                      ),
                    );
                  }
                  return ListTile(
                    key: ValueKey('settings-option-$title'),
                    leading: swatch,
                    selected: isSelected,
                    title: Text(title, style: AppType.body(scheme)),
                    subtitle: subtitle == null
                        ? null
                        : Text(subtitle, style: AppType.meta(scheme)),
                    trailing: isSelected
                        ? Icon(Icons.check_rounded, color: scheme.primary)
                        : null,
                    onTap: () => Navigator.pop(context, option),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      ),
    );
  }
}

/// A quiet tag beside an option's name ("Default" on the fresh-install
/// family). It annotates the name; it is never the name.
/// A settings row that opens a SCREEN — not a sheet.
///
/// For the two settings that are not a choice from a list: categories and
/// budgets both have their own screen's worth of behaviour, and putting them
/// behind a chevron says "there is more here" where a dropdown would say "pick
/// one of these". A chevron and a sheet are different promises and the row has
/// to keep them apart.
class SettingsNavRow extends StatelessWidget {
  const SettingsNavRow({
    super.key,
    required this.label,
    this.value,
    required this.onTap,
    this.supporting,
    this.icon,
    this.labelSuffix,
    this.valueWrap = false,
  });

  final String label;

  /// An optional widget drawn immediately AFTER [label], inside the label row.
  ///
  /// Used by the App icon row's 24dp preview. Keeping it in the label column
  /// leaves the trailing value and chevron on the same right edge as every
  /// other row, and leaves the row height unchanged.
  final Widget? labelSuffix;

  /// An optional fact on the right (a count). A navigation row whose only
  /// value would be "Open" carries none: the chevron already says it opens.
  final String? value;
  final VoidCallback onTap;
  final String? supporting;
  final IconData? icon;

  /// Gives a value more room when text is enlarged on the settings page.
  final bool valueWrap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final roles = DesignRoles.of(context);
    final quiet = SettingsQuietScope.of(context);
    final labelStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.text,
          )
        : AppType.body(scheme);
    final valueStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            color: roles.sub,
          )
        : AppType.body(scheme).copyWith(color: tokens.textSecondary);

    Widget labelWidget = Text(
      label,
      maxLines: quiet ? null : 2,
      overflow: quiet ? null : TextOverflow.ellipsis,
      style: labelStyle,
    );
    if (labelSuffix != null) {
      labelWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: labelWidget),
          const SizedBox(width: 6),
          labelSuffix!,
        ],
      );
    }

    final supportingWidget = supporting == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              supporting!,
              maxLines: quiet ? null : 2,
              overflow: quiet ? null : TextOverflow.ellipsis,
              style: AppType.meta(scheme)
                  .copyWith(color: quiet ? roles.sub : scheme.onSurfaceVariant),
            ),
          );

    final labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [labelWidget, ?supportingWidget],
    );

    final wideValue =
        valueWrap && quiet && MediaQuery.textScalerOf(context).scale(1) >= 1.3;

    return Semantics(
      button: true,
      label: value == null || value!.isEmpty ? label : '$label, $value',
      child: PressScale(
        child: InkWell(
          key: ValueKey('settings-nav-$label'),
          onTap: () {
            AppHaptics.tap();
            onTap();
          },
          borderRadius: BorderRadius.circular(tokens.controlRadius),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: quiet ? (supporting != null ? 56 : 52) : 0,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: quiet ? 0 : AppSpacing.md,
                vertical: quiet ? AppSpacing.xs : AppSpacing.sm,
              ),
              child: Row(
                // CENTRED, for the same reason and with the same structure as the
                // option row above: the value centres on the row's axis, the label
                // and glyph are pinned back to the top. A `start` Row hands its
                // children a loose height, so centring the value on its own would do
                // nothing at all.
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null && !quiet) ...[
                    Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          icon,
                          size: 20,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Expanded(
                    // A wrapping value needs more room than the label, so the
                    // short "App icon" label gives up its double share rather
                    // than squeezing the two-line value back into one word.
                    flex: wideValue ? 1 : 2,
                    child: quiet
                        ? labelColumn
                        : Align(
                            alignment: Alignment.topLeft,
                            child: labelColumn,
                          ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  if (value != null && value!.isNotEmpty)
                    // TIGHT for the same reason as the option row: the value
                    // takes its share of the row so the chevron lands on the
                    // right edge, and its own alignment keeps short values
                    // against that chevron.
                    Flexible(
                      fit: FlexFit.tight,
                      flex: wideValue ? 2 : 1,
                      child: Text(
                        value!,
                        maxLines: quiet ? null : 1,
                        overflow: quiet ? null : TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: valueStyle,
                      ),
                    ),
                  const SizedBox(width: AppSpacing.xs),
                  Padding(
                    padding: EdgeInsets.only(top: quiet ? 0 : 2),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: quiet ? roles.sub : tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A settings row that is a BINARY TOGGLE — on or off, no third state and no
/// sheet to pick one from.
///
/// WHY IT IS NOT A MODE OF [SettingsOptionRow]. That row needs a list of
/// options and opens a sheet to choose between them; a switch is two states,
/// and a sheet in front of a decision that needs no deliberation is a modal for
/// its own sake. The GEOMETRY is shared on purpose, though — the same
/// [AppSpacing.md] inset, the same label-over-caption stack — because the thing
/// that made the standalone `SwitchListTile` it replaced look wrong on the
/// place screen was precisely that it did not share it. A ListTile brings its
/// own inset and its own idea of where a trailing control goes, and on a card
/// that already had padding the two ideas disagreed with every other row in the
/// app by 16 pixels.
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.supporting,
    this.icon,
  });

  /// What this setting is called, in the section's own terms.
  final String label;

  /// Whether it is on.
  final bool value;

  /// Called with the new state. The caller persists it.
  final ValueChanged<bool> onChanged;

  /// A line under the label, so the row can say what its state MEANS — how far
  /// the arrival radius reaches, or that a feature is off here.
  final String? supporting;

  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final roles = DesignRoles.of(context);
    final quiet = SettingsQuietScope.of(context);

    final labelStyle = quiet
        ? TextStyle(
            fontFamily: 'Bricolage',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            fontVariations: const [FontVariation('wght', 500)],
            height: 1.4,
            color: roles.text,
          )
        : AppType.body(scheme).copyWith(height: 1.5);
    final labelWidget = Text(
      label,
      maxLines: quiet ? null : 1,
      overflow: quiet ? null : TextOverflow.ellipsis,
      style: labelStyle,
    );
    final supportingWidget = supporting == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              supporting!,
              maxLines: quiet ? null : 2,
              overflow: quiet ? null : TextOverflow.ellipsis,
              style: AppType.meta(scheme)
                  .copyWith(color: quiet ? roles.sub : scheme.onSurfaceVariant),
            ),
          );

    // ONE announcement, label and state together, the way [SettingsOptionRow]
    // announces "label, currently value". A switch whose semantics are only the
    // bare role and a position ("switch, on") says what state the row is in
    // without ever saying WHICH setting that is about.
    return Semantics(
      container: true,
      button: true,
      toggled: value,
      label: '$label, currently ${value ? 'on' : 'off'}',
      child: PressScale(
        child: InkWell(
          onTap: () {
            AppHaptics.toggle();
            onChanged(!value);
          },
          borderRadius: BorderRadius.circular(tokens.controlRadius),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: quiet ? (supporting != null ? 56 : 52) : 0,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: quiet ? 0 : AppSpacing.md,
                vertical: quiet ? AppSpacing.xxs : AppSpacing.sm,
              ),
              child: Align(
                // The quiet page centres the row on its 52/56dp band; the card
                // callers keep the block against the first line, which is where
                // a switch belongs beside its two-line label.
                alignment: quiet ? Alignment.centerLeft : Alignment.topLeft,
                child: Row(
                  // CENTRED when the row is one line, START when it is two.
                  //
                  // With no caption there is exactly one label line beside a
                  // 26dp track, and `start` left the track hanging from the
                  // label's box top instead of sharing its centre line — the
                  // switch read as floating above the words it switches. The
                  // no-caption row therefore centres, which puts the label and
                  // the track on one axis (and the 48dp tap target, being taller
                  // than the text, is what the row's band then centres).
                  //
                  // With a caption the block is two lines, and a switch centred
                  // on it belongs to neither: `start` keeps it beside the FIRST
                  // line, which is the line it governs. That was built and
                  // measured on a device, which is why the two cases differ
                  // rather than both centring.
                  crossAxisAlignment: quiet || supporting == null
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    if (icon != null && !quiet) ...[
                      // ON THE FIRST LINE, with the nudge that keeps a 20px glyph on
                      // the label's optical centre rather than its box top — the same
                      // nudge the option row uses.
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          icon,
                          size: 20,
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(
                      flex: 2,
                      // THE LABEL NEVER WRAPS, and it is the wider of the two
                      // columns, for the same reason as in the option row: the label
                      // is what the row IS, so it gets the larger share and the
                      // caption is the one that ellipsises.
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [labelWidget, ?supportingWidget],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // The app's own switch, not Material's: M3 grows the thumb
                    // when the switch is on, so the two states were two shapes.
                    // The row's Semantics above already says which setting this
                    // is and whether it is on, so the switch adds no second
                    // announcement.
                    AppSwitch(
                      value: value,
                      onChanged: onChanged,
                      excludeSemantics: true,
                      // The row already press-scales as one control; the
                      // switch must not scale a second time inside it.
                      pressScale: false,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

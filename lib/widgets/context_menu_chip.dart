import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// A FULL-WIDTH row that opens the same menu — the form's picker shape.
///
/// The chip caps itself at 220dp and sits in a Wrap, which is right for the
/// date chips beside it but wrong for a value as long as a trip's name: the
/// journey and stop pickers read as a full-width field now, labelled
/// "Journey: Pokhara" and "Stop: Unassigned", with a chevron at the right.
/// The menu contents are the same entries the chip offered, so no choice was
/// lost in the move.
class ContextMenuRow<T> extends StatefulWidget {
  const ContextMenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.items = const [],
    this.entries,
    this.searchHint,
    this.searchEntries,
    required this.onChanged,
  });

  final IconData icon;

  /// The text shown in the row — the whole sentence, prefix included.
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final List<DropdownMenuEntry<T>>? entries;
  final ValueChanged<T> onChanged;

  /// When set, the OPEN menu carries a search field with this hint.
  ///
  /// Optional on purpose: the stop and place pickers share this row and have
  /// short lists. A row with no hint has exactly the menu it had before — no
  /// field, no filtering, no state.
  final String? searchHint;

  /// Entries searched while [searchHint] has a query.
  ///
  /// The journey picker lists only the 10 newest completed trips when the
  /// field is empty, but has to reach all of them once the user types. This is
  /// that wider list; null searches [entries].
  final List<DropdownMenuEntry<T>>? searchEntries;

  @override
  State<ContextMenuRow<T>> createState() => _ContextMenuRowState<T>();
}

class _ContextMenuRowState<T> extends State<ContextMenuRow<T>> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<DropdownMenuEntry<T>> get _baseEntries =>
      widget.entries ??
      [
        for (final item in widget.items)
          DropdownMenuEntry<T>(
            value: item.value as T,
            label: (item.child as Text).data ?? '',
          ),
      ];

  /// The rows the open menu draws.
  ///
  /// With no hint (or an empty query) this is the caller's list unchanged. A
  /// query keeps a group heading only when one of its rows matches, so the
  /// menu cannot show an empty section. Disabled rows are headings; every
  /// caller builds its sections that way.
  List<DropdownMenuEntry<T>> get _visibleEntries {
    final query = _query.trim().toLowerCase();
    if (widget.searchHint == null || query.isEmpty) return _baseEntries;

    final source = widget.searchEntries ?? _baseEntries;
    final visible = <DropdownMenuEntry<T>>[];
    DropdownMenuEntry<T>? heading;
    var headingAdded = false;
    for (final entry in source) {
      if (!entry.enabled) {
        heading = entry;
        headingAdded = false;
        continue;
      }
      if (!entry.label.toLowerCase().contains(query)) continue;
      if (heading != null && !headingAdded) {
        visible.add(heading);
        headingAdded = true;
      }
      visible.add(entry);
    }
    return visible;
  }

  void _resetSearch() {
    if (!mounted || _query.isEmpty) return;
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(tokens.card),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
          ),
        ),
        maximumSize: const WidgetStatePropertyAll(
          Size(ContextMenuChip.maxChipWidth * 1.6, double.infinity),
        ),
      ),
      // A search is about ONE opening; reopening starts from the full list.
      onClose: _resetSearch,
      menuChildren: [
        if (widget.searchHint case final hint?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            child: TextField(
              key: const ValueKey('context-menu-search'),
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              style: AppType.body(scheme),
              decoration: InputDecoration(
                hintText: hint,
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        for (final entry in _visibleEntries)
          MenuItemButton(
            onPressed: entry.enabled
                ? () => widget.onChanged(entry.value)
                : null,
            leadingIcon: entry.leadingIcon,
            trailingIcon: entry.value == widget.value
                ? Icon(Icons.check_rounded, size: 18, color: tokens.tertiary)
                : entry.trailingIcon,
            child: Text(
              entry.label,
              style: entry.enabled
                  ? AppType.body(scheme)
                  : AppType.label(scheme).copyWith(color: tokens.textSecondary),
            ),
          ),
      ],
      builder: (context, controller, _) => Semantics(
        button: true,
        label: widget.label,
        child: InkWell(
          borderRadius: BorderRadius.circular(tokens.controlRadius),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: tokens.field,
              borderRadius: BorderRadius.circular(tokens.controlRadius),
              border: Border.all(color: tokens.cardBorder),
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 18, color: tokens.textSecondary),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.body(scheme),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A chip that opens a menu of related choices — a place, a trip, a payer.
///
/// SHARED BY BOTH add sheets, because it used to be private to the expense one.
/// That is how income ended up with no place chip at all: the control was not
/// missing, it was just unreachable from the other sheet. A rule one direction
/// can reach and the other cannot is a rule that will drift, so the control lives
/// somewhere both can use it.
class ContextMenuChip<T> extends StatelessWidget {
  const ContextMenuChip({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.items = const [],
    this.entries,
    required this.onChanged,
  });

  final IconData icon;

  /// The placeholder shown when nothing is chosen yet.
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;

  /// Pre-built entries, for a menu that needs section headings or disabled
  /// rows. When null the menu is built from [items].
  final List<DropdownMenuEntry<T>>? entries;
  final ValueChanged<T> onChanged;

  /// Widest a context chip is allowed to become.
  ///
  /// [DropdownMenu] sizes itself to its longest entry, so a long journey or
  /// place title made the chip claim the whole width available inside the
  /// sheet (measured at 312dp on a 360dp phone) and pushed its siblings onto
  /// their own lines. The chip caps itself instead.
  static const double maxChipWidth = 220;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxChipWidth),
      child: DropdownMenu<T>(
        initialSelection: value,
        onSelected: (v) => onChanged(v as T),
        dropdownMenuEntries:
            entries ??
            items
                .map(
                  (item) => DropdownMenuEntry<T>(
                    value: item.value as T,
                    label: (item.child as Text).data ?? '',
                  ),
                )
                .toList(),
        // Without a cap the selected value is drawn at its natural width,
        // which is what let the menu claim the whole row.
        maxLines: 1,
        // Resolved from the context, not `const`.
        //
        // This replaced the app's whole `inputDecorationTheme` with a bare
        // `InputDecorationTheme` that declared no `fillColor` — so `filled`
        // fell back to false and the chip rendered as an OUTLINED box, while
        // every other input in the app is a borderless tonal fill. It also
        // reset the corners, which is why these chips had sharper corners than
        // the fields beside them.
        // The CHIP's own surface, but the same language as every field in
        // the app: the field fill, a 1px outline at rest, primary on focus.
        inputDecorationTheme: InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: tokens.field,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: 0,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            borderSide: BorderSide(color: tokens.cardBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            borderSide: BorderSide(color: tokens.cardBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            borderSide: BorderSide(color: tokens.primary, width: 1.5),
          ),
        ),
        leadingIcon: Icon(icon, size: 18),
        hintText: label,
        textStyle: Theme.of(context).textTheme.labelLarge,
        menuStyle: MenuStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.controlRadius),
            ),
          ),
          // The open menu gets the same cap, so a long entry scrolls inside a
          // popup rather than producing a popup wider than the screen.
          maximumSize: WidgetStatePropertyAll(
            const Size(maxChipWidth, double.infinity),
          ),
        ),
      ),
    );
  }
}

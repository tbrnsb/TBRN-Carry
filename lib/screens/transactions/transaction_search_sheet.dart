import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/location_provider.dart';
import '../../providers/journey_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../utils/format.dart';
import '../../widgets/civil_picker.dart';

import 'package:flutter/services.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// The part of search that is not the text field: an amount range and a category
/// multi-select.
///
/// Opens as a sheet rather than inline, because three controls plus nine
/// category chips is more than a screen's worth of space above the fold, and
/// pushing the results down to make room would hide the thing being searched.
///
/// Returns the edited query, or null if the user cancelled — which is distinct
/// from "no change", so a cancel is genuinely a cancel and does not silently
/// apply a half-finished edit the way a dismissed day sheet used to.
class TransactionSearchSheet extends StatefulWidget {
  const TransactionSearchSheet({super.key, required this.initial});

  final TransactionSearchQuery initial;

  /// Shows the sheet and resolves to the new query, or null on cancel.
  static Future<TransactionSearchQuery?> show(
    BuildContext context,
    TransactionSearchQuery initial,
  ) {
    return showModalBottomSheet<TransactionSearchQuery>(
      context: context,
      isScrollControlled: true,
      builder: (_) => TransactionSearchSheet(initial: initial),
    );
  }

  @override
  State<TransactionSearchSheet> createState() => _TransactionSearchSheetState();
}

class _TransactionSearchSheetState extends State<TransactionSearchSheet> {
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late Set<String> _categories;
  late TransactionSort _sort;
  late TransactionSearchQuery _scope = widget.initial;
  bool get _datesInverted =>
      _scope.from != null &&
      _scope.through != null &&
      _scope.from!.isAfter(_scope.through!);
  bool get _scoped =>
      _scope.currency != null ||
      _scope.place != null ||
      _scope.journey != null ||
      _scope.from != null ||
      _scope.through != null;

  Future<void> _pick(bool first) async {
    final picked = await pickCivilDate(
      context: context,
      initialDate: (first ? _scope.from : _scope.through) ?? DateTime.now(),
      firstDate: DateTime(1914),
      lastDate: DateTime(2191, 12, 31),
      helpText: first ? 'From date' : 'Through date',
    );
    if (!mounted || picked == null) return;
    setState(
      () => _scope = first
          ? _scope.copyWith(from: picked)
          : _scope.copyWith(through: picked),
    );
  }

  Widget _date(bool first) {
    final d = first ? _scope.from : _scope.through;
    final label = first ? 'From' : 'Through';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        d == null ? '$label date' : '$label · ${AppFormat.shortDate(d)}',
      ),
      onTap: () => _pick(first),
      trailing: d == null
          ? const Icon(Icons.calendar_today_outlined)
          : IconButton(
              tooltip: 'Clear ${label.toLowerCase()} date',
              icon: const Icon(Icons.close),
              onPressed: () => setState(
                () => _scope = _scope.copyWith(
                  clearFrom: first,
                  clearThrough: !first,
                ),
              ),
            ),
    );
  }

  Widget _choice(
    String label,
    String? selected,
    Map<String, String> values,
    ValueChanged<String?> onChange,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey('search-$label-$selected'),
        isExpanded: true,
        initialValue: selected ?? '',
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem(value: '', child: Text('Any')),
          for (final e in values.entries)
            DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => onChange(v == '' ? null : v)),
      ),
    );
  }

  Widget _scopeFields() {
    final ledger = context.watch<TransactionProvider?>();
    final places = context.watch<LocationProvider?>();
    final trips = context.watch<JourneyProvider?>();
    final rows = ledger?.allLiveMyLedgerTransactions() ?? const <Transaction>[];
    final placeIds = {
      if (_scope.place != null) _scope.place!,
      for (final t in rows)
        if (t.locationId?.isNotEmpty == true) t.locationId!,
    };
    final tripIds = {
      if (_scope.journey != null) _scope.journey!,
      for (final t in rows.whereType<Expense>())
        if (t.journeyId?.isNotEmpty == true) t.journeyId!,
    };
    final month = ledger?.currentMonth ?? DateTime.now();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: _scoped,
      title: const Text('Dates, currency, place and trip'),
      children: [
        _date(true),
        _date(false),
        if (_datesInverted)
          Text(
            'End date must be on or after the start.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        TextButton(
          onPressed: () => setState(
            () => _scope = _scope.copyWith(
              from: DateTime(month.year, month.month),
              through: DateTime(month.year, month.month + 1, 0),
            ),
          ),
          child: Text(
            'Use ${AppFormat.shortDate(DateTime(month.year, month.month))} to ${AppFormat.shortDate(DateTime(month.year, month.month + 1, 0))}',
          ),
        ),
        _choice(
          'Currency',
          _scope.currency?.code,
          {for (final c in Currency.values) c.code: '${c.code} · ${c.title}'},
          (v) => _scope = _scope.copyWith(
            currency: CurrencyX.fromCode(v),
            clearCurrency: v == null,
          ),
        ),
        _choice('Place', _scope.place, {
          for (final id in placeIds)
            id: places?.getLocationById(id)?.name ?? 'Removed place',
        }, (v) => _scope = _scope.copyWith(place: v, clearPlace: v == null)),
        _choice(
          'Journey',
          _scope.journey,
          {
            for (final id in tripIds)
              id: trips?.getJourneyById(id)?.title ?? 'Removed trip',
          },
          (v) => _scope = _scope.copyWith(journey: v, clearJourney: v == null),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  /// What the category search field holds, lowercased.
  ///
  /// The filter sheet lists every category the user HAS — their custom ones and
  /// both halves of the ledger — which is more than fits above the fold. A search
  /// field is the least-UI way to reach the long tail: one control, no second
  /// screen, and the selection stays in place while the list is narrowed.
  String _categoryQuery = '';

  @override
  void initState() {
    super.initState();
    _minController = TextEditingController(
      text: widget.initial.minAmount?.toStringAsFixed(2) ?? '',
    );
    _maxController = TextEditingController(
      text: widget.initial.maxAmount?.toStringAsFixed(2) ?? '',
    );
    _categories = {...widget.initial.categories};
    _sort = widget.initial.sort;
  }

  @override
  void dispose() {
    _minController.dispose();
    _maxController.dispose();
    super.dispose();
  }

  /// The typed minimum, or null when the field is blank or not a number.
  ///
  /// A half-typed or unparseable bound is treated as "no bound" rather than
  /// silently becoming 0, which would otherwise exclude every row the moment
  /// the user cleared the field to retype it.
  double? get _min => double.tryParse(_minController.text.trim());
  double? get _max => double.tryParse(_maxController.text.trim());

  bool get _isInverted => _min != null && _max != null && _min! > _max!;

  /// The options to draw, narrowed by the category search.
  ///
  /// A SELECTED option always stays visible even when it does not match the
  /// typed word: hiding a ticked chip would leave a filter in force with no
  /// control on screen saying so, and applying the sheet would then narrow the
  /// results by something the user cannot see.
  List<SearchCategoryOption> _visibleOptions(
    List<SearchCategoryOption> options,
  ) {
    final needle = _categoryQuery.trim().toLowerCase();
    if (needle.isEmpty) return options;
    return [
      for (final option in options)
        if (option.label.toLowerCase().contains(needle) ||
            _categories.contains(option.id))
          option,
    ];
  }

  void _apply() {
    if (_isInverted || _datesInverted) return;
    Navigator.pop(
      context,
      _scope.copyWith(
        minAmount: _min,
        maxAmount: _max,
        clearMin: _min == null,
        clearMax: _max == null,
        categories: _categories,
        sort: _sort,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final options = searchCategoryOptions();

    return SafeArea(
      child: Padding(
        // Lifts the sheet above the keyboard, so the category chips stay
        // reachable while the amount fields are being typed into.
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Filter results',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (_scoped ||
                        _categories.isNotEmpty ||
                        _minController.text.isNotEmpty ||
                        _maxController.text.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          _minController.clear();
                          _maxController.clear();
                          setState(() {
                            _categories.clear();
                            _scope = TransactionSearchQuery(
                              text: widget.initial.text,
                            );
                          });
                        },
                        child: const Text('Reset'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Amount', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('search-min-amount'),
                        controller: _minController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d{0,2}'),
                          ),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Min',
                          hintText: '0',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('search-max-amount'),
                        controller: _maxController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d{0,2}'),
                          ),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Max',
                          hintText: 'Any',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                // A range with its ends the wrong way round matches nothing, and
                // with no explanation it reads as the search being broken. Say it
                // on the control rather than returning a silent empty result.
                if (_isInverted)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'Min is above max — that range matches nothing.',
                      key: const ValueKey('search-range-warning'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                Text('Categories', style: theme.textTheme.titleSmall),
                // A search field only when the list is long enough to need one.
                // It is the least-UI answer: the Add expense form's "More"
                // pattern is a second screen for one selection, which is more
                // UI than a field that narrows the list in place.
                if (options.length > 12) ...[
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    key: const ValueKey('search-category-filter'),
                    decoration: const InputDecoration(
                      hintText: 'Find a category',
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                    ),
                    onChanged: (value) =>
                        setState(() => _categoryQuery = value),
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final option in _visibleOptions(options))
                      FilterChip(
                        key: ValueKey('search-cat-${option.id}'),
                        label: Text(option.label),
                        selected: _categories.contains(option.id),
                        onSelected: (on) {
                          setState(() {
                            if (on) {
                              _categories.add(option.id);
                            } else {
                              _categories.remove(option.id);
                            }
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                _scopeFields(),
                const SizedBox(height: AppSpacing.md),
                Text('Sort by', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xs),
                DropdownButtonFormField<TransactionSort>(
                  key: const ValueKey('search-sort'),
                  initialValue: _sort,
                  // The longest label plus the prefix icon is 6 pixels wider
                  // than a 360dp sheet at the default sizing. Expanded lets the
                  // field take the row and the selected label ellipsize.
                  isExpanded: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.sort_rounded),
                  ),
                  items: [
                    for (final sort in TransactionSort.values)
                      DropdownMenuItem(value: sort, child: Text(sort.label)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _sort = value);
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('search-apply-filters'),
                        onPressed: _isInverted || _datesInverted
                            ? null
                            : _apply,
                        child: const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

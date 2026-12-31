import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/transaction_row.dart';
import 'package:daily_companion/widgets/edition.dart';
import 'package:daily_companion/widgets/amount_text.dart';

import 'expense_detail_screen.dart';
import '../../providers/location_provider.dart';
import 'income_detail_screen.dart';
import 'transaction_search_sheet.dart';

/// Search, as its own screen with its own field at the top.
///
/// The field used to live inline in the transaction list, which meant search
/// results appeared in the same list as the whole month: the list below the
/// field kept re-sorting and re-paginating around you, the month summary and the
/// charts stayed on screen describing figures that were not what you were
/// looking at, and there was no way to type a search without the charts
/// recalculating on every keystroke.
///
/// This screen owns the query and shows only results. The list keeps its
/// ordinary inline field OUT of the way — see [AppSearchButton] — so there is
/// one place to search, not two.
class TransactionSearchView extends StatefulWidget {
  const TransactionSearchView({super.key});

  @override
  State<TransactionSearchView> createState() => _TransactionSearchViewState();
}

class _TransactionSearchViewState extends State<TransactionSearchView> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  /// The query, held HERE and not in [TransactionProvider.search].
  ///
  /// It was in the provider, and that was the bug: the provider is shared, the
  /// transaction list switches to its search results whenever the provider says
  /// a search is active, and nothing cleared it on the way out. So "search for
  /// something that does not exist, then go back" left the list rendering zero
  /// results with no way to undo it. The field being local means leaving the
  /// screen cannot leave anything behind.
  bool _respectFilter = true;
  TransactionSearchQuery _query = TransactionSearchQuery.none;

  @override
  void initState() {
    super.initState();
    // Focused on open. A search screen whose field is not focused is a screen
    // that needs a second tap before it does anything, and on a phone the
    // keyboard covers the results anyway, so there is nothing to see first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _setQuery(TransactionSearchQuery value) {
    if (value == _query) return;
    setState(() => _query = value);
  }

  /// Clears the FILTERS and keeps the text the user typed.
  ///
  /// The bar's button sits under chips that hide rows, so "Clear all" means
  /// "drop the amount and category filters". It used to empty the field too,
  /// which threw away the query the user was refining — and the filters can be
  /// cleared here directly, without sending them back through the sheet.
  void _clearAll() {
    setState(() {
      _respectFilter = false;
      _query = TransactionSearchQuery(text: _query.text, sort: _query.sort);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _openFilters(
    TransactionProvider provider,
    String currencySymbol,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    // Dismiss the keyboard first: the filter sheet is a modal, and a keyboard
    // left open behind it squeezes the sheet into the top third of the screen.
    FocusScope.of(context).unfocus();
    final updated = await TransactionSearchSheet.show(context, _query);
    if (updated == null || !mounted) return;
    _setQuery(updated);
    if (updated.text != _controller.text) {
      _controller.value = TextEditingValue(
        text: updated.text,
        selection: TextSelection.collapsed(offset: updated.text.length),
      );
    }
    // Redundant with the rebuild, but a sheet can also change the query with no
    // visible consequence otherwise, and a search that silently changes is a
    // search the user distrusts.
    messenger.hideCurrentSnackBar();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransactionProvider>();
    final currencySymbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final query = _query;

    // ONE list of results, read once, and the SAME list the count and the empty
    // state describe. Reading `searchResults` three times would be three chances
    // for the count to disagree with the rows.
    final results = provider.historyResults(
      query,
      respectFilter: _respectFilter,
    );
    final side = _respectFilter ? provider.filter : TransactionFilter.all;
    final narrowing = query.isNotEmpty || side != TransactionFilter.all;

    final field = TextField(
      key: const ValueKey('search-view-field'),
      controller: _controller,
      focusNode: _focus,
      textInputAction: TextInputAction.search,
      style: theme.textTheme.titleMedium,
      onChanged: (value) => _setQuery(query.copyWith(text: value)),
      decoration: InputDecoration(
        hintText: MediaQuery.textScalerOf(context).scale(16) > 19 && isDaypass
            ? 'Search'
            : 'Search transactions',
        prefixIcon: const Icon(Icons.search_rounded),
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        isDense: true,
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                key: const ValueKey('search-view-clear'),
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  AppHaptics.select();
                  _controller.clear();
                  _setQuery(query.copyWith(text: ''));
                },
              ),
      ),
    );
    final sortMenu = PopupMenuButton<TransactionSort>(
      key: const ValueKey('search-sort-menu'),
      tooltip: 'Sort results',
      initialValue: query.sort,
      onSelected: (sort) => _setQuery(query.copyWith(sort: sort)),
      itemBuilder: (context) => [
        for (final sort in TransactionSort.values)
          PopupMenuItem(value: sort, child: Text(sort.label)),
      ],
      icon: const Icon(Icons.sort_rounded),
    );
    final filters = _FilterButton(
      query: query,
      onPressed: () => _openFilters(provider, currencySymbol),
    );
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(isDaypass ? 'Find a transaction' : 'Transaction index'),
        ),
        actions: [sortMenu, filters],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: field,
          ),
          // The criteria the FIELD cannot show, in words. A filter with no
          // visible state is indistinguishable from data that has gone missing.
          if (side != TransactionFilter.all ||
              query.activeCriteria > (query.text.trim().isEmpty ? 0 : 1))
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .24,
              ),
              child: SingleChildScrollView(
                child: _CriteriaBar(
                  change: _setQuery,
                  query: query,
                  side: side,
                  onClearSide: () => setState(() => _respectFilter = false),
                  onClear: _clearAll,
                  onClearAmount: () =>
                      _setQuery(query.copyWith(clearMin: true, clearMax: true)),
                  onRemoveCategory: (id) => _setQuery(
                    query.copyWith(
                      categories: {...query.categories}..remove(id),
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: results.isEmpty
                ? _NoResults(narrowing: narrowing)
                : ListView.separated(
                    padding: AppSpacing.screenPadding,
                    itemCount: results.length + 1,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: scheme.outlineVariant),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              '${results.length} result'
                              '${results.length == 1 ? '' : 's'}'
                              '${query.from == null && query.through == null ? ' · All months' : ''}',
                              key: const ValueKey('search-result-count'),
                              style: isDaypass
                                  ? theme.textTheme.titleMedium
                                  : theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                            ),
                          ),
                        );
                      }
                      return _SearchResultTile(
                        transaction: results[index - 1],
                        currencySymbol: currencySymbol,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// The tune icon, tinted while the field cannot show every active criterion.
///
/// No [Badge] and no [Tooltip] bubble, both for the same web hit-test reason,
/// reproduced over CDP before and after:
///
/// - The badge's label extended the button's semantics box below its 40dp
///   visual box, into the criteria bar.
/// - A tooltip's bubble is itself a semantics node (measured at
///   `[244,56,150,17]` — 28dp below the 40dp button), and it sat over the
///   criteria bar's top strip. With the pointer over the button, a click in
///   that strip on "Clear all" was swallowed: `document.elementFromPoint`
///   returned the filter button, and a real pointer click opened this sheet.
///   `excludeFromSemantics` does not remove the bubble's node, so the bubble is
///   gone; the accessible name survives via [Semantics], merged with the
///   button so it stays one labelled, tappable node of exactly 40dp. The
///   tinted background carries the active-filter signal.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.query, required this.onPressed});

  final TransactionSearchQuery query;
  final VoidCallback onPressed;

  static const String _label = 'Amount and category filters';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hidden = query.activeCriteria - (query.text.trim().isEmpty ? 0 : 1);
    return MergeSemantics(
      child: Semantics(
        label: _label,
        child: IconButton(
          key: const ValueKey('search-view-filters'),
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: hidden > 0
                ? scheme.primaryContainer
                : Colors.transparent,
            foregroundColor: hidden > 0
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
          icon: const Icon(Icons.tune_rounded),
        ),
      ),
    );
  }
}

/// The criteria the field cannot show, as chips that can each be removed.
///
/// A single summary line plus one "Clear" made the user drop everything to get
/// rid of one bound. The app-bar field already shows the text and the list
/// header already shows the count, so this bar carries only the hidden criteria.
class _CriteriaBar extends StatelessWidget {
  const _CriteriaBar({
    required this.query,
    required this.side,
    required this.onClearSide,
    required this.onClear,
    required this.onClearAmount,
    required this.change,
    required this.onRemoveCategory,
  });

  final TransactionSearchQuery query;
  final TransactionFilter side;
  final VoidCallback onClearSide;

  /// Drops every FILTER, leaving the text in the app-bar field alone.
  final VoidCallback onClear;

  /// Drops both amount bounds, because one chip represents the range.
  final VoidCallback onClearAmount;
  final ValueChanged<TransactionSearchQuery> change;

  /// Drops one category id, leaving the rest of the selection alone.
  final ValueChanged<String> onRemoveCategory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xxs,
        AppSpacing.xs,
        AppSpacing.xxs,
      ),
      // Everything the bar offers lives in ONE Wrap, "Clear all" included.
      //
      // It used to be the last child of a Row, pinned to the far right edge. On
      // web the app-bar filter button's semantics node reaches ~28dp below its
      // 40dp box, which put it on top of that right-aligned button: a pointer
      // click on "Clear all" opened the filter sheet. Left-aligned after the
      // chips it clears, the button is outside that node's reach and reads as
      // part of the criteria rather than as a detached page action.
      child: Wrap(
        key: const ValueKey('search-view-criteria'),
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (side != TransactionFilter.all)
            _CriterionChip(
              label: side == TransactionFilter.income
                  ? 'Income only'
                  : 'Expenses only',
              onDeleted: onClearSide,
              deleteTooltip: 'Show income and expenses',
            ),
          if (query.currency case final unit?)
            _CriterionChip(
              label: unit.code,
              onDeleted: () => change(query.copyWith(clearCurrency: true)),
              deleteTooltip: 'Clear currency',
            ),
          if (query.from case final d?)
            _CriterionChip(
              label: 'From ${AppFormat.shortDate(d)}',
              onDeleted: () => change(query.copyWith(clearFrom: true)),
              deleteTooltip: 'Clear start date',
            ),
          if (query.through case final d?)
            _CriterionChip(
              label: 'Through ${AppFormat.shortDate(d)}',
              onDeleted: () => change(query.copyWith(clearThrough: true)),
              deleteTooltip: 'Clear end date',
            ),
          if (query.place case final id?)
            _CriterionChip(
              label:
                  context
                      .watch<LocationProvider?>()
                      ?.getLocationById(id)
                      ?.name ??
                  'Removed place',
              onDeleted: () => change(query.copyWith(clearPlace: true)),
              deleteTooltip: 'Clear place',
            ),
          if (query.journey case final id?)
            _CriterionChip(
              label:
                  context
                      .watch<JourneyProvider?>()
                      ?.getJourneyById(id)
                      ?.title ??
                  'Removed trip',
              onDeleted: () => change(query.copyWith(clearJourney: true)),
              deleteTooltip: 'Clear journey',
            ),
          if (query.minAmount != null || query.maxAmount != null)
            _CriterionChip(
              label: _amountLabel,
              onDeleted: onClearAmount,
              deleteTooltip: 'Remove the amount filter',
            ),
          for (final id in query.categories)
            _CriterionChip(
              label: _categoryName(id),
              onDeleted: () => onRemoveCategory(id),
              deleteTooltip: 'Remove this category from the search',
            ),
          TextButton(
            key: const ValueKey('search-view-clear-all'),
            onPressed: onClear,
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
  }

  String get _amountLabel {
    final min = query.minAmount;
    final max = query.maxAmount;
    if (min != null && max != null) {
      return '${_money(min)} – ${_money(max)}';
    }
    if (min != null) return 'At least ${_money(min)}';
    return 'Up to ${_money(max!)}';
  }

  // Names, not ids. A chip reading "food" beside rows labelled "Food" is asking
  // the user to do the translation themselves. The option list resolves the
  // side-aware key — including the side suffix on a label used by both halves of
  // the ledger — and `metaById` is the fallback for a bare id.
  String _categoryName(String id) => searchCategoryLabel(id);

  String _money(double value) =>
      AppFormat.money(value, symbol: query.currency?.symbol ?? '').trim();
}

/// One removable search criterion.
class _CriterionChip extends StatelessWidget {
  const _CriterionChip({
    required this.label,
    required this.onDeleted,
    required this.deleteTooltip,
  });

  final String label;
  final VoidCallback onDeleted;
  final String deleteTooltip;

  @override
  Widget build(BuildContext context) {
    return InputChip(
      label: Text(label),
      onDeleted: onDeleted,
      deleteButtonTooltipMessage: deleteTooltip,
    );
  }
}

/// One result: what it was, what category, when, who paid, and how much.
///
/// Every field here is also a field the search looks at, which is the rule: a
/// user must not have to search for something the result row refuses to show.
class _SearchResultTile extends StatelessWidget {
  const _SearchResultTile({
    required this.transaction,
    required this.currencySymbol,
  });

  final Transaction transaction;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    // The payer, resolved to a NAME or to nothing. `paidByParticipantId` is an
    // id, and a row that shows a raw uuid is worse than a row that shows no
    // payer at all.
    final payerName = _payerName(context, transaction);

    final date = displayDay(transaction.date, DateFormat.yMMMd());
    final description = transaction.description.trim();
    final subtitle = [
      if (description.isNotEmpty &&
          description.toLowerCase() !=
              transaction.effectiveCategoryName.toLowerCase())
        transaction.effectiveCategoryName,
      if (payerName != null) 'paid by $payerName',
    ];

    final title = description.isEmpty
        ? transaction.effectiveCategoryName
        : description;
    final key = ValueKey('search-result-${transaction.id}');
    if (!isDaypass) {
      final scheme = Theme.of(context).colorScheme;
      return InkWell(
        key: key,
        onTap: () => _open(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 2, child: Text(date, style: AppType.meta(scheme))),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppType.rowTitle(scheme)),
                    Text(
                      [
                        ...subtitle,
                        if (transaction.paymentMethod == PaymentMethod.online)
                          'Online',
                      ].join(' · '),
                      style: AppType.meta(scheme),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: AmountText(
                    transaction.amount,
                    sign: AmountSign.signed,
                    role: AmountRole.ledger,
                    tone: transaction.isExpense
                        ? AmountTone.negative
                        : AmountTone.positive,
                    symbol: transaction.currencySymbolOr(currencySymbol),
                    isExpense: transaction.isExpense,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: TransactionRow(
        key: key,
        transaction: transaction,
        currencySymbol: currencySymbol,
        title: title,
        meta: [...subtitle, date].join(', '),
        onTap: () => _open(context),
      ),
    );
  }

  /// The participant who paid, by name.
  ///
  /// Null rather than the raw id: an expense with no trip, no payer, or a payer
  /// no longer on the roster has no name to show, and "—" would be noise on
  /// every ordinary row.
  String? _payerName(BuildContext context, Transaction transaction) {
    if (transaction is! Expense) return null;
    final id = transaction.paidByParticipantId;
    if (id == null) return null;
    final journeys = context.read<JourneyProvider>();
    for (final journey in journeys.journeys) {
      for (final participant in journey.participants) {
        if (participant.id == id) return participant.name;
      }
    }
    return null;
  }

  /// The right detail screen for this kind of transaction.
  ///
  /// Routed by [Transaction.isExpense] rather than by the static type at the
  /// call site, so an income row can never open the expense editor.
  void _open(BuildContext context) {
    if (transaction case final Expense expense) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ExpenseDetailScreen(expense: expense),
        ),
      );
      return;
    }
    if (transaction case final Income income) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => IncomeDetailScreen(income: income)),
      );
    }
  }
}

/// The empty state, which is two different things.
///
/// "No transactions" and "no results for this search" must not look the same:
/// the first means the app has nothing, the second means the app has plenty and
/// your query excluded it. They get different words.
class _NoResults extends StatelessWidget {
  const _NoResults({required this.narrowing});

  final bool narrowing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              narrowing ? Icons.search_off_rounded : Icons.receipt_long_rounded,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              narrowing ? 'Nothing matches that search' : 'No transactions yet',
              key: const ValueKey('search-view-empty-title'),
              style: theme.textTheme.titleSmall,
            ),
          ],
        ),
      ),
    );
  }
}

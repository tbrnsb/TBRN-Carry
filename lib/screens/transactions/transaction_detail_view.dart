import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/widgets/civil_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/place_launcher.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/payment_method_picker.dart';
import 'package:daily_companion/widgets/receipt_slip.dart';

import 'category_transactions_screen.dart';
import '../../models/payment_purpose.dart';
import '../budgets/money_plan_screen.dart';
import 'purchase_plan.dart';
import 'add_expense_sheet.dart';
import 'income_detail_screen.dart';
import '../../models/purchase_planning.dart';

/// The transaction detail screen, shared by expenses and income.
///
/// One view rather than two near-copies: the two screens had drifted — the
/// income one had no place/journey block at all for a while — and every layout
/// decision here (hero, row height, action pair) applies equally to money out
/// and money in. Only the editable fields differ, and the model itself decides
/// which of those exist.
///
/// Every row is a tap target that edits that one field with the same control
/// the Add sheet uses: the two-step date picker, [PaymentMethodPicker], the
/// journey/stop/place menus and a note field. Edits go through
/// [TransactionProvider.updateTransaction], so they use the same single write
/// path the edit sheet does.
class TransactionDetailView extends StatefulWidget {
  const TransactionDetailView({
    super.key,
    required this.transaction,
    required this.onEdit,
  });

  final Transaction transaction;

  /// Opens the screen's existing edit sheet. Both directions have one.
  final VoidCallback onEdit;

  @override
  State<TransactionDetailView> createState() => _TransactionDetailViewState();
}

class _TransactionDetailViewState extends State<TransactionDetailView> {
  /// Whether the empty rows are on screen.
  ///
  /// The screen opens with only the rows that have a value: six lines of
  /// "None" and "Unassigned" under a dinner receipt said nothing about the
  /// dinner. The one tertiary action reveals them for the user who came here
  /// to fill one in, and the state is per-visit only.
  bool _showDetails = false;

  Transaction get transaction => widget.transaction;
  VoidCallback get onEdit => widget.onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final meta = transaction.categoryMeta;
    final expense = transaction is Expense ? transaction as Expense : null;

    final currentSymbol = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );
    final symbol = transaction.currencySymbolOr(currentSymbol);

    final locationId = transaction.locationId;
    final place = locationId == null
        ? null
        : context.select<LocationProvider, Location?>(
            (p) => p.getLocationById(locationId),
          );

    final journeyId = expense?.journeyId;
    final journey = journeyId == null
        ? null
        : context.select<JourneyProvider, Journey?>(
            (p) => p.getJourneyById(journeyId),
          );
    final stopId = expense?.journeyStopId;

    final noteText = transaction.description.trim();

    final paymentValue = transaction.paymentMethod?.label ?? 'None';
    final journeyValue = journey == null ? 'None' : journeyRouteTitle(journey);
    final stopValue = journey == null || stopId == null
        ? 'Unassigned'
        : journeyLegLabel(journey, stopId);
    final placeValue = place?.name ?? 'Unassigned';
    // A note that only repeats the category or the place name is not a note.
    // Both are already printed on this screen — the category as the tile over
    // these rows and the place as its own row — so repeating either added a
    // line of noise pretending to be a description.
    final noteLower = noteText.toLowerCase();
    final noteRepeatsCategory = noteLower == meta.name.trim().toLowerCase();
    final placeName = place?.name.trim() ?? '';
    final noteRepeatsPlace =
        placeName.isNotEmpty && noteLower == placeName.toLowerCase();
    final noteIsDuplicate = noteRepeatsCategory || noteRepeatsPlace;

    final hasPayment = transaction.paymentMethod != null;
    final hasJourney = journey != null;
    final hasStop = journey != null && stopId != null;
    // On a one-leg trip the only stop IS the destination, so the leg label
    // reads exactly like the route title: "Home to Riverside" twice, one under
    // the other. The stop row is the same fact as the journey row there.
    final stopRepeatsJourney = hasStop && stopValue == journeyValue;
    // A captured position with no saved place is not a place name: the row
    // printed "Unassigned" with a map icon under it, which read as a fact when
    // it was an empty control. The coordinates stay on the row that Add
    // details reveals; the resting screen hides it.
    final hasPlace = place != null;
    final hasNote = noteText.isNotEmpty && !noteIsDuplicate;

    // Missing values are what Add details reveals. A duplicate is not missing:
    // hiding it must not make the screen offer to reveal a value it will keep
    // hidden anyway.
    final hasHiddenRows =
        !hasPayment ||
        (expense != null && !hasJourney) ||
        (expense != null && hasJourney && !hasStop) ||
        !hasPlace ||
        noteText.isEmpty;
    final showAll = _showDetails;

    final isExpense = transaction.isExpense;

    return ListView(
      padding: AppSpacing.screenPadding,
      children: [
        // Room under the app bar's edge: the slip used to start against it,
        // which read as part of the chrome rather than as the screen's one
        // printed object.
        const SizedBox(height: AppSpacing.lg),
        // THE SLIP: one receipt for both directions. The category, the signed
        // amount and every row are printed on the same paper, so income and
        // expense cannot drift into two layouts again.
        AppMotion.resize(
          context,
          curve: Curves.easeOutCubic,
          child: ReceiptSlip(
            padding: const EdgeInsets.all(ReceiptSlip.contentPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SlipHeader(
                  meta: meta,
                  isIncome: transaction.isIncome,
                  onCategory: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CategoryTransactionsScreen(
                        meta: meta,
                        isIncome: transaction.isIncome,
                        initialMonth: transaction.date,
                      ),
                    ),
                  ),
                ),
                Divider(
                  color: tokens.slipInk.withValues(alpha: .22),
                  height: 24,
                ),
                // The signed figure on its own paper. onSlipNegative/Positive are
                // the slip-side twins of expense/income: the page pigments do not
                // clear 4.5:1 on the slip in every palette.
                Align(
                  alignment: isExpense
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AmountText(
                      transaction.amount,
                      sign: AmountSign.signed,
                      isExpense: isExpense,
                      role: AmountRole.card,
                      tone: isExpense
                          ? AmountTone.onSlipNegative
                          : AmountTone.onSlipPositive,
                      symbol: symbol,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _DetailRow(
                  key: const ValueKey('transaction-row-date'),
                  label: 'Date and time',
                  value: AppFormat.dateTime(transaction.date),
                  onSlip: true,
                  onTap: () => _editDateTime(context),
                ),
                if (hasPayment || showAll)
                  _DetailRow(
                    key: const ValueKey('transaction-row-payment'),
                    label: 'Payment',
                    value: paymentValue,
                    onSlip: true,
                    onTap: () => _editPayment(context),
                  ),

                if (transaction
                    case Income(:final purpose, :final savingsAmount)
                    when purpose != IncomePurpose.later)
                  _DetailRow(
                    label: 'Money plan',
                    onSlip: true,
                    value: switch (purpose) {
                      IncomePurpose.investing => 'Reserved for investing',
                      IncomePurpose.savings =>
                        'Saved · ${planMoney(transaction.currency ?? context.read<TransactionProvider>().currency, savingsAmount)}',
                      _ => 'Spending',
                    },
                    onTap: () => MoneyPlanScreen.open(
                      context,
                      tab: purpose == IncomePurpose.investing
                          ? 2
                          : purpose == IncomePurpose.savings
                          ? 1
                          : 0,
                    ),
                  ),
                // A journey is a property of an EXPENSE. Income has no journey or
                // leg fields, so an always-"None" row here would be a control that
                // can never do anything; the two model-specific rows are left out
                // instead.
                if (expense != null) ...[
                  if (hasJourney || showAll)
                    _DetailRow(
                      key: const ValueKey('transaction-row-journey'),
                      label: 'Journey',
                      value: journeyValue,
                      onSlip: true,
                      onTap: () => _editJourney(context),
                    ),
                  if ((hasStop && !stopRepeatsJourney) || (showAll && !hasStop))
                    _DetailRow(
                      key: const ValueKey('transaction-row-stop'),
                      label: 'Stop',
                      value: stopValue,
                      onSlip: true,
                      // With no trip there is no leg to pick, so the tap answers
                      // the question that has to come first rather than opening
                      // an empty menu.
                      onTap: () => journey == null
                          ? _editJourney(context)
                          : _editStop(context, journey),
                    ),
                ],

                if (hasPlace || showAll)
                  _DetailRow(
                    key: const ValueKey('transaction-row-place'),
                    label: 'Place',
                    value: placeValue,
                    onSlip: true,
                    onTap: () => _editPlace(context),
                    // The Place value itself is the maps action. It still ends on
                    // the shared right edge; the small 45-degree arrow is the
                    // visual answer for a saved place OR a raw coordinate. The
                    // row edits the place when tapped anywhere else.
                    valueOnTap: transaction.hasCoordinates
                        ? () => PlaceLauncher.openOrExplain(
                            context,
                            PlaceLink(
                              latitude: transaction.latitude!,
                              longitude: transaction.longitude!,
                              name: place?.name ?? transaction.description,
                            ),
                          )
                        : null,
                    valueKey: transaction.hasCoordinates
                        ? const ValueKey('transaction-open-in-maps')
                        : null,
                  ),
                if (hasNote || (showAll && !noteIsDuplicate))
                  _DetailRow(
                    key: const ValueKey('transaction-row-note'),
                    label: 'Note',
                    value: hasNote ? noteText : 'None',
                    onSlip: true,
                    onTap: () => _editNote(context),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        if (!showAll && hasHiddenRows) ...[
          const SizedBox(height: AppSpacing.xs),
          // ONE tertiary action, not a wall of empty controls. Left-aligned so
          // it reads as an offer under the paper rather than a button competing
          // with Edit.
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('transaction-add-details'),
              style: TextButton.styleFrom(
                foregroundColor: tokens.tertiary,
                // Flush with the page's 16dp content edge: a TextButton's own
                // 8dp inset put this action at x=24 while the rows above it
                // started at 16.
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 48),
                alignment: Alignment.centerLeft,
              ),
              onPressed: () {
                AppHaptics.select();
                setState(() => _showDetails = true);
              },
              child: const Text('Add details'),
            ),
          ),
        ],

        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: AppButton.primary(
                label: 'Edit',
                icon: Icons.edit_outlined,
                onPressed: onEdit,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppButton.secondary(
                label: 'Use again',
                onPressed: () {
                  final draft = repeatDraft(
                    transaction,
                    DateTime.now(),
                    keepPlace: context.read<LocationProvider>().locations.any(
                      (place) => place.id == transaction.locationId,
                    ),
                  );
                  if (draft is Expense) {
                    AddExpenseSheet.show(context, draft: draft);
                  } else {
                    IncomeEditSheet.show(
                      context: context,
                      draft: draft as Income,
                    );
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // Destructive, quiet, and at the very bottom: away from Edit so it is
        // not the thing a thumb lands on while reaching for the primary action.
        // Left-aligned, because a centred Delete read as the screen's other
        // primary button.
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('transaction-delete'),
            style: TextButton.styleFrom(
              foregroundColor: scheme.error,
              // Same 16dp edge as Add details and the rows: the destructive
              // action starts where the content starts.
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 48),
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => _confirmDelete(context),
            child: const Text('Delete'),
          ),
        ),
      ],
    );
  }

  /// Applies one field's change through the single transaction write path.
  Future<void> _patch(
    BuildContext context, {
    DateTime? date,
    PaymentMethod? paymentMethod,
    String? description,
    String? locationId,
    bool clearLocation = false,
    String? journeyId,
    bool clearJourney = false,
    String? journeyStopId,
    bool clearJourneyStop = false,
  }) async {
    final current = transaction;
    Transaction updated = switch (current) {
      Expense expense => expense.copyWith(
        date: date,
        paymentMethod: paymentMethod,
        description: description,
        locationId: locationId,
        clearLocation: clearLocation,
        journeyId: journeyId,
        clearJourney: clearJourney,
        journeyStopId: journeyStopId,
        clearJourneyStop: clearJourneyStop,
      ),
      Income income => income.copyWith(
        date: date,
        paymentMethod: paymentMethod,
        description: description,
        locationId: locationId,
        clearLocation: clearLocation,
      ),
    };

    final provider = context.read<TransactionProvider>();
    if (current is Expense &&
        updated is Expense &&
        (date != null || journeyId != null || clearJourney)) {
      final decision = await chooseFunding(
        context,
        provider,
        updated,
        previous: current,
      );
      if (decision == null || !context.mounted) return;
      updated = updated.copyWith(
        cover: decision.cover,
        clearCover: decision.cover == null,
      );
    }
    final saved = await provider.updateTransaction(updated);
    if (!context.mounted || saved) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(provider.error ?? 'Could not save the change.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// The Add sheet's one date control, one flow: the day, then the clock.
  Future<void> _editDateTime(BuildContext context) async {
    final current = transaction.date;
    final picked = await pickCivilDate(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null || !context.mounted) return;

    // The re-picked day keeps the clock until the second step answers.
    final withDay = combineDateAndTime(picked, current.hour, current.minute);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (!context.mounted) return;

    final next = time == null
        ? withDay
        : combineDateAndTime(withDay, time.hour, time.minute);
    await _patch(context, date: next);
  }

  Future<void> _editPayment(BuildContext context) async {
    final method = await showModalBottomSheet<PaymentMethod>(
      context: context,
      builder: (_) => _PaymentSheet(
        value: transaction.paymentMethod ?? PaymentMethod.cash,
        isExpense: transaction.isExpense,
      ),
    );
    if (method == null || !context.mounted) return;
    await _patch(context, paymentMethod: method);
  }

  Future<void> _editJourney(BuildContext context) async {
    final expense = transaction is Expense ? transaction as Expense : null;
    if (expense == null) return;

    final journeys = context.read<JourneyProvider>().journeys;
    final options = <(String, String?)>[
      ('None', null),
      for (final journey in journeys) (journey.title, journey.id),
    ];
    final selected = options.indexWhere((o) => o.$2 == expense.journeyId);
    final index = await _showChoiceSheet(
      context,
      title: 'Journey',
      options: [for (final option in options) option.$1],
      selectedIndex: selected < 0 ? null : selected,
    );
    if (index == null || !context.mounted) return;

    final chosen = options[index].$2;
    // A leg is a position on ONE trip. Carrying the old stop over to another
    // trip would point at a leg that may not exist there.
    await _patch(
      context,
      journeyId: chosen,
      clearJourney: chosen == null,
      clearJourneyStop: true,
    );
  }

  Future<void> _editStop(BuildContext context, Journey journey) async {
    final expense = transaction is Expense ? transaction as Expense : null;
    if (expense == null) return;

    final options = <(String, String?)>[
      ('Unassigned', null),
      for (final stop in journey.sortedStops)
        (journeyLegLabel(journey, stop.id), stop.id),
    ];
    final selected = options.indexWhere((o) => o.$2 == expense.journeyStopId);
    final index = await _showChoiceSheet(
      context,
      title: 'Stop',
      options: [for (final option in options) option.$1],
      selectedIndex: selected < 0 ? null : selected,
    );
    if (index == null || !context.mounted) return;

    final chosen = options[index].$2;
    await _patch(
      context,
      journeyStopId: chosen,
      clearJourneyStop: chosen == null,
    );
  }

  Future<void> _editPlace(BuildContext context) async {
    final locations = context.read<LocationProvider>().locations;
    final options = <(String, String?)>[
      ('Unassigned', null),
      for (final location in locations) (location.name, location.id),
    ];
    final selected = options.indexWhere((o) => o.$2 == transaction.locationId);
    final index = await _showChoiceSheet(
      context,
      title: 'Place',
      options: [for (final option in options) option.$1],
      selectedIndex: selected < 0 ? null : selected,
    );
    if (index == null || !context.mounted) return;

    final chosen = options[index].$2;
    // Clearing the NAME leaves the captured position intact: the place was
    // simply never saved, which is different from never knowing where it was.
    await _patch(context, locationId: chosen, clearLocation: chosen == null);
  }

  Future<void> _editNote(BuildContext context) async {
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NoteSheet(initial: transaction.description),
    );
    if (note == null || !context.mounted) return;
    await _patch(context, description: note.trim());
  }

  Future<int?> _showChoiceSheet(
    BuildContext context, {
    required String title,
    required List<String> options,
    int? selectedIndex,
  }) {
    return showModalBottomSheet<int>(
      context: context,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppType.rowTitle(scheme)),
                  const SizedBox(height: AppSpacing.xs),
                  for (var i = 0; i < options.length; i++)
                    _ChoiceRow(
                      label: options[i],
                      selected: i == selectedIndex,
                      onTap: () => Navigator.pop(sheetContext, i),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final provider = context.read<TransactionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Move this transaction to the trash?',
                  style: AppType.body(scheme),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: AppButton.secondary(
                        label: 'Cancel',
                        onPressed: () => Navigator.pop(sheetContext, false),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: TextButton(
                        key: const ValueKey('transaction-delete-confirm'),
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.error,
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: () => Navigator.pop(sheetContext, true),
                        child: const Text('Delete'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed != true || !context.mounted) return;

    final label = transaction.description.isEmpty
        ? transaction.effectiveCategoryName
        : transaction.description;
    final moved = await provider.moveToTrash(transaction.id);
    if (!context.mounted || !moved) return;

    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text('"$label" moved to trash.'),
        behavior: SnackBarBehavior.floating,
        duration: AppSnackBar.duration,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => provider.restoreFromTrash(transaction.id),
        ),
      ),
    );
  }
}

/// The slip's masthead: the category tile, its name and the direction.
///
/// The tile is tinted against [AppTokens.slip], not the page, because that is
/// the surface the chip is actually painted on. The category and the
/// "Expense"/"Income" line are both slip-ink, so they read on bone paper in
/// every palette instead of inheriting the page's light text.
class _SlipHeader extends StatelessWidget {
  const _SlipHeader({
    required this.meta,
    required this.isIncome,
    required this.onCategory,
  });

  final CategoryMeta meta;
  final bool isIncome;
  final VoidCallback onCategory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final tint = AppCategorySurfaces.on(meta, scheme, page: tokens.slip);

    return Semantics(
      key: const ValueKey('transaction-category-tile'),
      container: true,
      button: true,
      label: 'Show all ${meta.name} transactions',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onCategory,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(isIncome ? 24 : 14),
                ),
                child: Icon(meta.icon, size: 23, color: tint),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      meta.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.rowTitle(scheme)
                          .copyWith(color: tokens.slipInk),
                    ),
                    Text(
                      isIncome ? 'Income' : 'Expense',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.meta(
                        scheme,
                      ).copyWith(color: tokens.slipInk.withValues(alpha: 0.62)),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: tokens.slipInk),
            ],
          ),
        ),
      ),
    );
  }
}

/// One printed label/value line on the slip: no icon column, no leader.
///
/// 56dp is the reading rhythm; the box is a MINIMUM so a two-line value at a
/// large text scale grows instead of clipping.
///
/// The value always ends on the same right edge. A row may give its value its
/// own tap (the Place row opens Maps from the value itself); on the slip that
/// tappable value carries a small 45-degree arrow, drawn BEFORE the text so
/// the text's right edge still matches every other value on the paper.
///
/// [onSlip] resolves the label, value and separating hairline from the slip's
/// ink. The slip owns its 20dp padding, so these rows add none of their own
/// horizontally.
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.valueOnTap,
    this.valueKey,
    this.onSlip = false,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final VoidCallback? valueOnTap;
  final Key? valueKey;
  final bool onSlip;

  /// The separating rule is a hairline, not a border: low-alpha slip ink.
  static const double _hairlineAlpha = 0.14;

  /// The maps arrow is a glyph, not a second control: 16dp inside the value's
  /// tap area.
  static const double _arrowSize = 16;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    final labelStyle = AppType.meta(
      scheme,
    ).copyWith(color: onSlip ? tokens.slipInk.withValues(alpha: 0.62) : null);

    final valueText = Text(
      value,
      textAlign: TextAlign.right,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppType.body(scheme)
          .copyWith(color: onSlip ? tokens.slipInk : null),
    );

    Widget valueChild = valueText;
    if (valueOnTap != null) {
      valueChild = Align(
        alignment: Alignment.centerRight,
        child: InkWell(
          key: valueKey,
          onTap: valueOnTap,
          borderRadius: AppRadii.controlRadius,
          // The arrow sits before the value so the value's right edge stays
          // flush with every other row.
          child: onSlip
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.north_east_rounded,
                      size: _arrowSize,
                      color: tokens.slipInk,
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Flexible(child: valueText),
                  ],
                )
              : valueText,
        ),
      );
    }

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The label keeps its intrinsic width until the text scale would
            // starve the value: past 60% of the row it wraps to two lines and
            // only then ellipsizes. Without the cap "Date and time" at 1.6x
            // was 1.6dp wider than the row and overflowed.
            return Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.6,
                  ),
                  child: Text(
                    label,
                    style: labelStyle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: valueChild),
              ],
            );
          },
        ),
      ),
    );

    // Every on-slip row prints the rule above itself, so the first visible row
    // supplies the hairline under the amount and each later row is separated
    // from the one before it — one line, never a doubled divider.
    final body = onSlip
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 1,
                color: tokens.slipInk.withValues(alpha: _hairlineAlpha),
              ),
              row,
            ],
          )
        : row;

    if (onTap == null) return body;
    return Semantics(
      button: true,
      label: valueOnTap == null
          ? '$label, $value'
          : '$label, $value. Open in Maps',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.controlRadius,
        child: body,
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return InkWell(
      borderRadius: AppRadii.controlRadius,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.body(scheme),
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: tokens.primary),
          ],
        ),
      ),
    );
  }
}

class _PaymentSheet extends StatelessWidget {
  const _PaymentSheet({required this.value, required this.isExpense});

  final PaymentMethod value;
  final bool isExpense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Payment', style: AppType.rowTitle(scheme)),
            const SizedBox(height: AppSpacing.md),
            PaymentMethodPicker(
              label: isExpense ? 'How did you pay?' : 'How did you receive it?',
              value: value,
              onChanged: (method) {
                AppHaptics.select();
                Navigator.pop(context, method);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteSheet extends StatefulWidget {
  const _NoteSheet({required this.initial});

  final String initial;

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Note', style: AppType.rowTitle(scheme)),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const ValueKey('transaction-note-field'),
                controller: _controller,
                autofocus: true,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'Note'),
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton.primary(
                key: const ValueKey('transaction-note-save'),
                label: 'Save',
                onPressed: () => Navigator.pop(context, _controller.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

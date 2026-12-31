import 'purchase_plan.dart';
import 'category_grid.dart';
import '../../models/money_plan.dart';

import 'package:daily_companion/widgets/civil_picker.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/receipt_scanner.dart';
import 'package:daily_companion/services/transaction_location_service.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_button.dart';

import 'package:daily_companion/widgets/context_menu_chip.dart';
import 'package:daily_companion/widgets/figure_text.dart';
import 'package:daily_companion/widgets/payment_method_picker.dart';

import 'transaction_place_follow_up.dart';
import 'category_more_sheet.dart';
import 'other_category_screen.dart';
import 'receipt_scan_sheet.dart';

import 'package:daily_companion/utils/calculator.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/calculator_sheet.dart';
import 'package:daily_companion/utils/date_window.dart';

class AddExpenseSheet extends StatefulWidget {
  const AddExpenseSheet({
    super.key,
    this.existing,
    this.draft,
    this.initialJourneyId,
    this.practicePrefill,
  });

  final Expense? existing;
  final Expense? draft;
  final String? initialJourneyId;

  /// The tour's pre-filled Money expense. Null everywhere outside the
  /// `money.save` practice step.
  final ExpensePrefill? practicePrefill;

  static Future<String?> show(
    BuildContext context, {
    Expense? existing,
    Expense? draft,
    String? initialJourneyId,
    ExpensePrefill? practicePrefill,
  }) {
    // THE SHEET MAY NOT BE TALLER THAN THE PHONE. Without an explicit cap the
    // scroll-controlled sheet is free to lay its Column out at its full content
    // height and hang the save bar below the viewport at 1.3x. The form itself
    // is already a scroll view; this cap is what makes its Flexible shrink and
    // keeps the sticky action — and its 16dp margin — on screen at any scale.
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height),
      builder: (_) => AddExpenseSheet(
        existing: existing,
        draft: draft,
        initialJourneyId: initialJourneyId,
        practicePrefill: practicePrefill,
      ),
    );
  }

  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> {
  final _formKey = GlobalKey<FormState>();
  late final FigureEditingController _amountController;

  /// Tells the amount field's focus from the rest of the form's, so a typed
  /// figure can be rounded for reading when the field is committed and left
  /// alone while it is being typed.
  final _amountFocusNode = FocusNode();
  late final TextEditingController _descriptionController;
  late ExpenseCategory _category;
  String? _customCategoryName;

  /// Defaults to cash for a new entry so the common Nepal case is one tap and
  /// a save. An existing record keeps whatever it was filed with, including
  /// nothing at all — an old record that predates this field is not retrofitted
  /// with a guess.
  late PaymentMethod _paymentMethod;
  late DateTime _date;

  /// Whether the user actually chose a day or clock, or a trip picked one.
  ///
  /// A new form opens with "now" on the chip, but "now" at OPEN time is not the
  /// instant the row is saved. If nothing was chosen, the save stamps the real
  /// save instant; an explicit choice (including a trip's start) is preserved.
  bool _dateCustomized = false;
  String? _locationId;
  String? _journeyId;

  /// The leg END stop this expense rode, or null for unassigned. Only ever
  /// meaningful together with [_journeyId]: switching trips clears it.
  String? _journeyStopId;

  /// The position already on this row, so the save can tell a fresh fix from the
  /// one it is replacing. Null on a new expense.
  double? _latitude;
  double? _longitude;

  /// "Where to?" for a travel expense. Free text, so a taxi fare can name a
  /// destination that was never saved as a place.
  final _destinationController = TextEditingController();

  /// Which participant fronted this, on a shared trip.
  ///
  /// Null on a personal trip and on an expense saved before this field existed,
  /// which are the same thing: nobody tracked a payer. Defaults to the user's
  /// own participant so the common case — "I paid" — needs no interaction at
  /// all. It is one field inside the sheet, not a new step in the flow.
  String? _paidByParticipantId;
  bool _saving = false;
  String? _saveError;
  bool _scanningReceipt = false;
  bool _receiptPickerFailed = false;

  bool get _isEditing => widget.existing != null;

  // Amount edits do not change the ledger. Reuse this month's snapshot
  // until a provider publishes a change or the user picks another date.
  MoneySnapshot? _preview;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preview = null;
  }

  MoneySnapshot _previewFor(TransactionProvider ledger) {
    final old = _preview;
    if (old != null &&
        !_date.isBefore(old.window.start) &&
        _date.isBefore(old.window.end)) {
      return old;
    }
    return _preview = ledger.money(
      at: _date,
      unit: (widget.existing ?? widget.draft)?.currency,
      exclude: widget.existing?.id,
    );
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existing ?? widget.draft;
    _amountController = FigureEditingController(
      text: existing == null || existing.amountInMinorUnits == 0
          ? ''
          : AppFormat.editableAmount(existing.amount),
    );
    // The save button follows the amount: a live-looking button that can only
    // refuse is a dead end. Validation itself stays in the form validator.
    _amountController.addListener(_onAmountChanged);
    _amountFocusNode.addListener(_onAmountFocusChanged);
    _descriptionController = TextEditingController(
      text: existing?.description ?? '',
    );
    _destinationController.text = existing?.destinationLabel ?? '';
    _category = existing?.category ?? ExpenseCategory.food;
    _customCategoryName = existing?.customCategoryName;
    if (existing == null) {
      // The same predicate the picker chips use, because the prefilled default
      // is the one place an income category gets to act before anything is
      // drawn: it named "Random" and prefiled an expense with it, so the sheet
      // opened already wrong rather than merely offering something wrong.
      final recentMeta = context
          .read<TransactionProvider>()
          .recentCategories
          .where(
            (m) => offeredOnExpenseForm(
              m,
              expenseCustomNames: context
                  .read<TransactionProvider>()
                  .recentCustomCategories,
            ),
          )
          .firstOrNull;
      if (recentMeta != null) {
        _category =
            (recentMeta.id.startsWith('custom:') ||
                recentMeta.id.startsWith('suggested:'))
            ? ExpenseCategory.other
            : ExpenseCategory.values.firstWhere(
                (c) => c.name == recentMeta.id,
                orElse: () => ExpenseCategory.food,
              );
        if ((recentMeta.id.startsWith('custom:') ||
            recentMeta.id.startsWith('suggested:'))) {
          _customCategoryName = recentMeta.name;
        }
      }
    }
    _paymentMethod = existing?.paymentMethod ?? PaymentMethod.cash;
    _date = existing?.date ?? DateTime.now();
    _locationId = existing?.locationId;
    _latitude = existing?.latitude;
    _longitude = existing?.longitude;
    _journeyId =
        existing?.journeyId ??
        widget.initialJourneyId ??
        (widget.draft == null
            ? context.read<JourneyProvider>().activeJourney?.id
            : null);
    // A draft cannot own money: an expense filed against one would belong to a
    // record the ledger refuses to count. A prefilled id pointing at a draft
    // (a stale route, a restored form) is cleared rather than shown as a
    // picker value with no matching entry.
    if (_journeyId != null) {
      final prefilled = context.read<JourneyProvider>().getJourneyById(
        _journeyId!,
      );
      if (prefilled != null && prefilled.isDraft) _journeyId = null;
    }
    // A leg only means something on the trip it belongs to. A stop that is
    // no longer on the route (deleted since the expense was filed) reads as
    // unassigned rather than as a picker value with no matching entry.
    final existingStopId = existing?.journeyStopId;
    final trip = _selectedJourney;
    if (existingStopId != null &&
        trip != null &&
        trip.sortedStops.any((stop) => stop.id == existingStopId)) {
      _journeyStopId = existingStopId;
    }
    if (existing == null) {
      final trip = _selectedJourney;
      if (trip != null) {
        // A completed trip has no "today" inside it; opening the form on the
        // trip's own start is the first honest guess, and the user can still
        // move it (the badge says when a date sits outside).
        final suggestedDate = _dateDefaultFor(trip);
        if (suggestedDate != null) {
          _date = suggestedDate;
          _dateCustomized = true;
        }
      }
    }
    _paidByParticipantId = existing?.paidByParticipantId;
    _syncPaidByWithTrip();

    final prefill = widget.practicePrefill;
    if (prefill != null) {
      _amountController.text = prefill.amount == 0
          ? ''
          : AppFormat.editableAmount(prefill.amount);
      _descriptionController.text = prefill.description;
      _category = prefill.category;
      _customCategoryName = null;
    }
  }

  /// Points the payer at the user whenever the selected trip is a shared one.
  ///
  /// Called when the trip changes and once at the start, so switching to a
  /// shared trip starts with the payer already being the user — the field is a
  /// confirmation, not an obstacle. Switching to a personal trip, or to one
  /// where this user is not on the roster, clears it, because recording a payer
  /// for a trip that is not shared would be asserting something untrue.
  void _syncPaidByWithTrip() {
    final trip = _selectedJourney;
    if (trip == null || !trip.isShared) {
      _paidByParticipantId = null;
      return;
    }
    final known = trip.participants.any((p) => p.id == _paidByParticipantId);
    if (known) return;

    _paidByParticipantId =
        trip.localParticipant?.id ?? trip.participants.first.id;
  }

  /// The journey this expense is being filed against, if it is one of the
  /// journeys this phone knows.
  Journey? get _selectedJourney {
    final id = _journeyId;
    if (id == null) return null;
    for (final journey in context.read<JourneyProvider>().journeys) {
      if (journey.id == id) return journey;
    }
    return null;
  }

  /// The date chip in the fewest words that stay unambiguous.
  ///
  /// The date a new expense should open on when today cannot sit inside the
  /// trip: a completed trip's start, or now for a trip that has not begun.
  /// Null when today is already inside the range, so an explicit choice the
  /// user has made is never overwritten.
  DateTime? _dateDefaultFor(Journey trip) {
    final now = DateTime.now();
    final end = trip.endTime ?? trip.plannedEndTime;
    if (end != null && (now.isBefore(trip.startTime) || now.isAfter(end))) {
      return trip.status == JourneyStatus.completed ? trip.startTime : now;
    }
    return null;
  }

  /// Completed trips, newest first by the trip's own start time.
  ///
  /// The menu is a reading order, not whatever order the provider happens to
  /// hold, so "the last 10" is a fact rather than an accident.
  List<Journey> _completedNewestFirst(List<Journey> journeys) {
    return journeys.where((j) => j.status == JourneyStatus.completed).toList()
      ..sort((a, b) => b.startTime.compareTo(a.startTime));
  }

  /// The trip menu, grouped by status. Headings are disabled rows, so the list
  /// says which trips are running, which are plans and which are history
  /// without asking the user to compare dates.
  ///
  /// History is capped at the 10 newest completed trips. The search field uses
  /// [_journeySearchEntries] to reach the rest, so a long list does not bury
  /// the live trips under years of records.
  List<DropdownMenuEntry<String?>> _journeyMenuEntries(List<Journey> journeys) {
    // A draft is not a trip yet. Filtering here as well as at the provider is
    // deliberate: this list is the one place money would be attached to it,
    // and the answer must not depend on which getter a future caller passes.
    journeys = journeys.where((journey) => !journey.isDraft).toList();
    final entries = <DropdownMenuEntry<String?>>[
      const DropdownMenuEntry(value: null, label: 'No journey'),
    ];
    void addGroup(String title, List<Journey> members) {
      if (members.isEmpty) return;
      entries.add(
        DropdownMenuEntry<String?>(
          value: 'heading:$title',
          label: title,
          enabled: false,
        ),
      );
      for (final journey in members) {
        entries.add(
          DropdownMenuEntry<String?>(
            value: journey.id,
            label: journeyRouteTitle(journey),
          ),
        );
      }
    }

    addGroup(
      'Active',
      journeys.where((j) => j.status == JourneyStatus.active).toList(),
    );
    addGroup(
      'Upcoming',
      journeys.where((j) => j.status == JourneyStatus.upcoming).toList(),
    );
    addGroup(
      'Recent',
      _completedNewestFirst(journeys).take(10).toList(growable: false),
    );
    return entries;
  }

  /// Every completed trip, for the search field.
  ///
  /// A separate, wider list: Recent holds 10, search must find the 11th. The
  /// `Older` heading is supplied here because the caller owns the words.
  List<DropdownMenuEntry<String?>> _journeySearchEntries(
    List<Journey> journeys,
  ) {
    journeys = journeys.where((journey) => !journey.isDraft).toList();
    final completed = _completedNewestFirst(journeys);
    return [
      if (completed.isNotEmpty)
        const DropdownMenuEntry<String?>(
          value: 'heading:Older',
          label: 'Older',
          enabled: false,
        ),
      for (final journey in completed)
        DropdownMenuEntry<String?>(
          value: journey.id,
          label: journeyRouteTitle(journey),
        ),
    ];
  }

  /// The selected trip's dates, in the same words every other screen uses.
  ///
  /// Only when the trip has an END: a running trip has no second date, and
  /// `From Nov 17, 2026 12:12 AM` is a clock nobody asked for under the
  /// picker. Null means the caption is not drawn.
  String? _journeyRangeLabel(Journey trip) {
    final end = trip.endTime ?? trip.plannedEndTime;
    if (end == null) return null;
    final start = AppFormat.dateTime(trip.startTime);
    return '$start – ${AppFormat.dateTime(end)}';
  }

  /// Whether the form holds the one fact every expense needs: a positive
  /// amount. Mirrors the amount field's validator; it does not replace it.
  bool get _canSave {
    final amount = double.tryParse(_amountController.text.trim());
    return amount != null && amount > 0;
  }

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  /// Rounds a COMMITTED amount for reading, without fighting the keyboard.
  ///
  /// While the field has focus the text is exactly what the user typed. When
  /// it loses focus, a parsed value is written with two decimals ("5" becomes
  /// "5.00"), so the resting field reads as money rather than as a fragment.
  /// Empty stays empty: "Rs. 0" is the placeholder, not a value.
  void _onAmountFocusChanged() {
    if (_amountFocusNode.hasFocus) return;
    final text = _amountController.text.trim();
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) return;
    if (value == 0) {
      _amountController.clear();
      return;
    }
    final formatted = value.toStringAsFixed(2);
    if (text == formatted) return;
    _amountController.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  @override
  void dispose() {
    _amountController.removeListener(_onAmountChanged);
    _amountController.dispose();
    _amountFocusNode
      ..removeListener(_onAmountFocusChanged)
      ..dispose();
    _descriptionController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final transactions = context.watch<TransactionProvider>();
    final previewRow = Expense(
      id: 'preview',
      amount: 0,
      category: _category,
      description: '',
      journeyId: _journeyId,
      paidByParticipantId: _paidByParticipantId,
      detachedTripOnly: widget.existing?.detachedTripOnly ?? false,
      customCategoryName: _customCategoryName,
    );
    final entered = double.tryParse(_amountController.text.trim()) ?? 0;
    final locations = context.watch<LocationProvider>().locations;
    final journeys = context.watch<JourneyProvider>().journeys;
    final defaultUnit = context.select<SettingsProvider, Currency>(
      (s) => s.currency,
    );
    final currency = (widget.existing ?? widget.draft)?.currency ?? defaultUnit;
    final currencySymbol = currency.symbol.trimRight();
    final canScanReceipt =
        !_isEditing &&
        widget.practicePrefill == null &&
        !PracticeMode.active &&
        ReceiptScanner.isSupported;
    final amountPrefixStyle = AppType.displayAmount(
      colorScheme,
      family: tokens.displayFamily,
    ).copyWith(color: tokens.textSecondary);

    // THE SAVE BAR AND THE FORM. The bar is a sibling below the scroll view,
    // so it can never cover the last control; this padding is the gap the
    // form leaves above it when scrolled to the end. 16 makes the save action
    // read as the step after the last picker, not as another row in it.
    final media = MediaQuery.of(context);
    const saveBarExtent = AppSpacing.md;

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      // STICKY SAVE. The form is taller than a phone once a trip, a payment
      // method and the date chips are on it; leaving the action at the end of
      // the scroll meant the button could sit below the sheet's visible edge.
      // The scroll view takes the space, the action stays at the bottom.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('expense-form-scroll'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                saveBarExtent,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.practicePrefill != null) ...[
                      Text(
                        'Practice. Nothing is saved.',
                        key: const ValueKey('practice-note'),
                        style: AppType.meta(colorScheme)
                            .copyWith(color: tokens.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              _isEditing ? 'Edit expense' : 'Add expense',
                              style: textTheme.headlineSmall,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    TextFormField(
                      key: const ValueKey('amount-field'),
                      controller: _amountController,
                      focusNode: _amountFocusNode,
                      autofocus: !_isEditing,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      style: AppType.displayAmount(
                        colorScheme,
                        family: tokens.displayFamily,
                      ).copyWith(color: tokens.textPrimary),
                      decoration: InputDecoration(
                        fillColor: colorScheme.surfaceContainerLow,
                        labelText: 'Amount',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        // THE CURRENCY AT REST. `prefixText` is drawn only
                        // while the field is focused or non-empty, so an empty
                        // unfocused amount read as a bare box. A prefixIcon
                        // carrying the symbol in the amount's own display
                        // style is always there, and the typed figure sits
                        // beside it exactly as before.
                        prefixIcon: Padding(
                          padding: const EdgeInsets.only(
                            left: 14,
                            right: AppSpacing.xxs,
                          ),
                          child: tokens.isDot
                              ? FigureText(
                                  currencySymbol,
                                  key: const ValueKey('amount-prefix'),
                                  style: amountPrefixStyle,
                                )
                              : Text(
                                  currencySymbol,
                                  key: const ValueKey('amount-prefix'),
                                  style: amountPrefixStyle,
                                ),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 0,
                          minHeight: 0,
                        ),
                        hintText: '0.00',
                        // The placeholder is an EXAMPLE, not the figure: it
                        // reads in the secondary tone at the same display
                        // size, so an empty field and a typed one are the
                        // same shape and the number is the only thing that
                        // changes colour.
                        hintStyle: AppType.displayAmount(
                          colorScheme,
                          family: tokens.displayFamily,
                        ).copyWith(color: tokens.textSecondary),
                        suffixIcon: IconButton(
                          key: const ValueKey('amount-calculator'),
                          icon: const Icon(Icons.calculate_outlined),
                          tooltip: 'Calculator',
                          onPressed: _openCalculator,
                        ),
                      ),
                      validator: (value) {
                        final parsed = double.tryParse(value ?? '');
                        if (parsed == null ||
                            !parsed.isFinite ||
                            parsed <= 0 ||
                            parsed * 100 > maxMoneyMinorUnits ||
                            moneyMinorUnits(parsed) < 1) {
                          return 'Enter a valid amount';
                        }
                        return null;
                      },
                    ),
                    if (_receiptPickerFailed)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            'Couldn’t open the photo picker. Try again or enter the amount manually.',
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.lg),

                    TextFormField(
                      controller: _descriptionController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Description (optional)',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CategoryPicker(
                          selected: _category,
                          customName: _customCategoryName,
                          recent: transactions.recentCategories,
                          planned: transactions.countsForPlan(previewRow)
                              ? _previewFor(transactions).categories.keys
                                    .toSet()
                              : const {},
                          customCategories: transactions.recentCustomCategories,
                          onSelected: (category, customName) {
                            AppHaptics.select();
                            setState(() {
                              _category = category;
                              _customCategoryName = customName;
                            });
                          },
                          // "Other" is a door, not a value. It opens a screen that asks
                          // what kind of other, because the answer is either a named type
                          // or a name the user invents — and neither fits in a dropdown
                          // wedged under the chips.
                          onOther: () => _pickOtherCategory(transactions),
                        ),
                        if (transactions.countsForPlan(previewRow))
                          PurchasePreview(
                            snapshot: _previewFor(transactions),
                            category: previewRow.categoryMeta.id,
                            amount:
                                entered.isFinite &&
                                    entered > 0 &&
                                    entered * 100 <= maxMoneyMinorUnits
                                ? moneyMinorUnits(entered)
                                : 0,
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    const Divider(),
                    const SizedBox(height: AppSpacing.md),
                    ReceiptDetailsHeader(
                      showScanner: canScanReceipt,
                      onScan: _saving || _scanningReceipt
                          ? null
                          : () => _scanReceipt(currency),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    PaymentMethodPicker(
                      value: _paymentMethod,
                      onChanged: (method) {
                        AppHaptics.select();
                        setState(() => _paymentMethod = method);
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),

                    Wrap(
                      key: const ValueKey('expense-meta-row'),
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        ActionChip(
                          key: const ValueKey('expense-date-chip'),
                          avatar: const Icon(Icons.today_rounded, size: 18),
                          // THE MOMENT THE ROW WILL CARRY, day AND clock, and the
                          // year on a backdated row. N2 added the clock; the J1/J5
                          // work found the year was being dropped, so chipDateTime
                          // now keeps the full date when it is not Today/Yesterday.
                          // ONE control: tapping it opens the day, then the
                          // clock — the separate time chip asked the user to
                          // read three chips for one fact.
                          label: Text(AppFormat.chipDateTime(_date)),
                          onPressed: _pickDateTime,
                        ),
                        ActionChip(
                          avatar: const Icon(
                            Icons.restart_alt_rounded,
                            size: 18,
                          ),
                          // THE RESET for both pickers: back to this instant, day
                          // and clock together.
                          label: const Text('Now'),
                          onPressed: () {
                            AppHaptics.select();
                            setState(() {
                              _date = DateTime.now();
                              _dateCustomized = true;
                            });
                          },
                        ),
                        // journey/stop moved below the chip row: they are
                        // full-width pickers now, not chips
                        if (locations.isNotEmpty)
                          ContextMenuChip<String?>(
                            // The chip's selected text lives inside the
                            // DropdownMenu's own state. Keying it by category
                            // makes a category switch rebuild that state, so a
                            // place picked under Travel cannot keep its
                            // `From:` label when the form is back on Food.
                            key: ValueKey(
                              'expense-place-chip-${_category.name}',
                            ),
                            icon: _category == ExpenseCategory.travel
                                // "From:" rather than "No place". A travel
                                // expense is very often the cost of GETTING
                                // somewhere -- the taxi, the bus, the fuel -- and
                                // naming the place you left from is what lets that
                                // money be read back as "what the trip to Riverside
                                // cost" rather than as an unattributed lump in a
                                // travel category.
                                ? Icons.flight_takeoff_rounded
                                : Icons.place_rounded,
                            label: _locationId == null
                                ? (_category == ExpenseCategory.travel
                                      ? 'From: No place'
                                      : 'No place')
                                : locations
                                          .where((l) => l.id == _locationId)
                                          .firstOrNull
                                          ?.name ??
                                      (_category == ExpenseCategory.travel
                                          ? 'From: No place'
                                          : 'No place'),
                            value: _locationId,
                            items: [
                              DropdownMenuItem(
                                value: null,
                                child: Text(
                                  _category == ExpenseCategory.travel
                                      ? 'From: No place'
                                      : 'No place',
                                ),
                              ),
                              ...locations.map(
                                (l) => DropdownMenuItem(
                                  value: l.id,
                                  // The chip shows the selected entry's label,
                                  // so Travel has to carry `From:` on the entry
                                  // itself; the other categories keep the bare
                                  // place name.
                                  child: Text(
                                    _category == ExpenseCategory.travel
                                        ? 'From: ${l.name}'
                                        : l.name,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _locationId = v),
                          ),
                      ],
                    ),
                    // JOURNEY AND STOP, full width and labelled. A trip name
                    // does not fit in a chip, and "Assign to leg" was a
                    // question the row now answers instead: "Stop:
                    // Unassigned". Both keep their old keys and menu entries.
                    if (journeys.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      ContextMenuRow<String?>(
                        key: const ValueKey('assign-journey-picker'),
                        icon: Icons.route_rounded,
                        label:
                            "Journey: ${_selectedJourney == null ? 'None' : journeyRouteTitle(_selectedJourney!)}",
                        value: _journeyId,
                        entries: _journeyMenuEntries(journeys),
                        searchHint: 'Search trips',
                        searchEntries: _journeySearchEntries(journeys),
                        onChanged: (v) => setState(() {
                          _journeyId = v;
                          // A leg is a position on ONE trip; carrying the id
                          // over to another trip would point at a stop that
                          // may not exist there.
                          _journeyStopId = null;
                          final trip = _selectedJourney;
                          if (trip != null) {
                            final suggestedDate = _dateDefaultFor(trip);
                            if (suggestedDate != null) {
                              _date = suggestedDate;
                              _dateCustomized = true;
                            }
                          }
                          _syncPaidByWithTrip();
                        }),
                      ),
                    ],
                    if (_selectedJourney != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      ContextMenuRow<String?>(
                        key: const ValueKey('assign-leg-picker'),
                        icon: Icons.alt_route_rounded,
                        label:
                            "Stop: ${_journeyStopId == null ? 'Unassigned' : journeyLegLabel(_selectedJourney!, _journeyStopId)}",
                        value: _journeyStopId,
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Unassigned'),
                          ),
                          ...journeyLegBuckets(_selectedJourney!, const [])
                              .where((bucket) => bucket.stopId != null)
                              .map(
                                (bucket) => DropdownMenuItem(
                                  value: bucket.stopId,
                                  child: Text(bucket.label),
                                ),
                              ),
                        ],
                        onChanged: (v) => setState(() => _journeyStopId = v),
                      ),
                    ],
                    // WHICH DATES the selected trip spans, then whether this expense
                    // falls outside them. The badge never blocks the save: money
                    // spent before a trip or after it is still real money, and the
                    // row itself is the record of when it happened.
                    if (_selectedJourney case final trip?) ...[
                      if (_journeyRangeLabel(trip) case final range?)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(
                            range,
                            key: const ValueKey('journey-date-range'),
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      // A practice expense is deliberately outside the seeded
                      // trip's dates; the warning would accuse the user of a
                      // mistake the tour itself created.
                      if (!trip.containsDate(_date) && !PracticeMode.active)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Container(
                            key: const ValueKey('outside-journey-dates'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.errorContainer,
                              borderRadius: AppRadii.controlRadius,
                            ),
                            child: Text(
                              'Outside journey dates',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onErrorContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                    // THE SUGGESTION, IN WORDS. The stop the expense time falls
                    // inside is offered, never applied: a forming trip must not file
                    // money against a leg the user did not confirm, and a suggestion
                    // that is simply pre-selected is indistinguishable from a choice.
                    if (_selectedJourney != null && _journeyStopId == null)
                      if (_selectedJourney!.suggestedStopFor(_date)
                          case final suggested?)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(
                            'Suggested leg: '
                            '${journeyLegLabel(_selectedJourney!, suggested.id)}',
                            key: const ValueKey('leg-suggestion'),
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    const SizedBox(height: AppSpacing.lg),

                    // ONLY FOR TRAVEL, and only when there is somewhere to be going.
                    //
                    // A travel expense is very often the cost of GETTING somewhere --
                    // the taxi, the bus, the fuel -- and naming the destination is what
                    // lets that money be read back as "what this trip cost to reach",
                    // rather than as an unattributed lump inside a category. It is
                    // free text rather than a place picker because a fare is written
                    // down at the rank, not after saving a map pin for the place it
                    // is going to.
                    if (_category == ExpenseCategory.travel) ...[
                      TextField(
                        key: const ValueKey('travel-destination-field'),
                        controller: _destinationController,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Where to?',
                          hintText: 'Riverside',
                          prefixIcon: const Icon(Icons.flag_outlined),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],

                    if (_selectedJourney?.isShared ?? false) ...[
                      _PaidByPicker(
                        journey: _selectedJourney!,
                        value: _paidByParticipantId,
                        onChanged: (id) =>
                            setState(() => _paidByParticipantId = id),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    if (_saveError != null) ...[
                      Semantics(
                        container: true,
                        liveRegion: true,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: colorScheme.errorContainer,
                            borderRadius: AppRadii.controlRadius,
                          ),
                          child: Text(
                            _saveError!,
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            key: const ValueKey('expense-save-bar'),
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: SizedBox(
                width: double.infinity,
                child: TutorialTarget(
                  name: 'expense.save',
                  child: AppButton.primary(
                    label: _isEditing ? 'Save changes' : 'Save expense',
                    height: 52,
                    // Disabled until an amount is there, and while a save is in
                    // flight. The rules did not change; only the state does.
                    onPressed: _saving || _scanningReceipt || !_canSave
                        ? null
                        : _save,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// One chip, one flow: the day, then the clock.
  ///
  /// The two-step is deliberate — the day the picker opens on constrains
  /// nothing about the clock, and a person backdating "last Tuesday at 9" is
  /// answering two questions. Cancelling the day changes nothing; a picked day
  /// keeps the clock it had until the second step answers or is cancelled.
  Future<void> _pickDateTime() async {
    final picked = await pickCivilDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;
    // THE RE-PICKED DAY KEEPS THE CLOCK: one shared combiner for both steps,
    // so a date pick and a time pick cannot disagree about which preserves
    // the other.
    final withDay = combineDateAndTime(picked, _date.hour, _date.minute);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (!mounted) return;
    setState(() {
      _date = time == null
          ? withDay
          : combineDateAndTime(withDay, time.hour, time.minute);
      // A day (or clock) picked at all is a choice the save must keep — even
      // one half of it.
      _dateCustomized = true;
    });
  }

  /// Runs the amount through the calculator and writes the result back as a
  /// plain decimal — the field's own validation parses this text, so anything
  /// the calculator wrote must be readable by it. Null back means the user
  /// closed the calculator without an answer, and the field is left as it was.
  Future<void> _openCalculator() async {
    AppHaptics.select();
    final result = await CalculatorSheet.show(
      context,
      // Continue from what the field already holds, if that parses.
      initial: _amountController.text.trim().isEmpty
          ? null
          : _amountController.text.trim(),
    );
    if (!mounted || result == null) return;
    setState(
      () => _amountController.text = result == 0 ? '' : formatResult(result),
    );
  }

  Future<void> _scanReceipt(Currency currency) async {
    if (_scanningReceipt || _saving) return;
    setState(() {
      _scanningReceipt = true;
      _receiptPickerFailed = false;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final amount = await scanTransactionReceipt(
        context,
        currency,
        amountFocus: _amountFocusNode,
      );
      if (!mounted || amount == null) return;

      final text = AppFormat.editableAmount(amount);
      _amountController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    } on Exception {
      if (mounted) setState(() => _receiptPickerFailed = true);
    } finally {
      if (mounted) setState(() => _scanningReceipt = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _scanningReceipt || !_formKey.currentState!.validate()) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final tutorial = TutorialController.maybeOf(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });

    final provider = context.read<TransactionProvider>();
    final savedDate = transactionTimestampForSave(
      shown: _date,
      customized: _dateCustomized,
      editing: _isEditing,
    );
    final description = _descriptionController.text.trim().isEmpty
        ? CategoryRegistry.metaFor(
            _category,
            customName: _customCategoryName,
          ).name
        : _descriptionController.text.trim();
    // Stored alongside the name snapshot. Null when the category has not been
    // saved, in which case the row keeps its name and a later load maps it.
    final customId = _category == ExpenseCategory.other
        ? CategoryRegistry.customByName(_customCategoryName)?.id
        : null;

    // See IncomeEditSheet._save: the write reports whether it reached storage,
    // and a failed save must keep the sheet open rather than discard what the
    // user typed.
    if (_isEditing) {
      final edited = widget.existing!.copyWith(
        amount: double.parse(_amountController.text),
        category: _category,
        description: description,
        customCategoryName: _category == ExpenseCategory.other
            ? _customCategoryName
            : null,
        customCategoryId: customId,
        clearCustomCategory:
            _category != ExpenseCategory.other || _customCategoryName == null,
        clearCustomCategoryId: true,
        locationId: _locationId,
        destinationLabel: _category == ExpenseCategory.travel
            ? (_destinationController.text.trim().isEmpty
                  ? null
                  : _destinationController.text.trim())
            : null,
        journeyId: _journeyId,
        journeyStopId: _journeyStopId,
        paymentMethod: _paymentMethod,
        date: savedDate,
        clearLocation: _locationId == null,
        clearJourney: _journeyId == null,
        clearJourneyStop: _journeyStopId == null,
        paidByParticipantId: _paidByParticipantId,
        clearPaidByParticipant: _paidByParticipantId == null,
        clearCover: true,
      );
      final decision = await chooseFunding(
        context,
        provider,
        edited,
        previous: widget.existing,
      );
      if (!mounted) return;
      if (decision == null) {
        setState(() => _saving = false);
        return;
      }
      final saved = await provider.updateTransaction(
        edited.copyWith(cover: decision.cover),
      );
      if (!mounted) return;
      if (!saved) {
        setState(() {
          _saving = false;
          _saveError = provider.error ?? 'Could not save. Please try again.';
        });
        AppHaptics.error();
        return;
      }
      Navigator.pop(context);
      AppHaptics.success();
      _announceSaved(messenger);
      return;
    }

    final practice = PracticeMode.active;
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    // Write the expense before starting any optional location work.
    final proposed = Expense(
      id: widget.draft?.id,
      currency: widget.draft?.currency,
      amount: double.parse(_amountController.text),
      category: _category,
      description: description,
      // Only what the user chose BY HAND goes on the first write. The captured
      // fix is attached below, once it exists.
      locationId: _locationId,
      // Travel only. Every other category stores null, so the field cannot be
      // quietly filled in for something it does not mean.
      destinationLabel: _category == ExpenseCategory.travel
          ? (_destinationController.text.trim().isEmpty
                ? null
                : _destinationController.text.trim())
          : null,
      customCategoryName: _category == ExpenseCategory.other
          ? _customCategoryName
          : null,
      customCategoryId: customId,
      journeyId: _journeyId,
      journeyStopId: _journeyStopId,
      paymentMethod: _paymentMethod,
      paidByParticipantId: _paidByParticipantId,
      latitude: _latitude,
      longitude: _longitude,
      // WHEN THE FIX WAS TAKEN, which is not `date`: a transaction logged today
      // for last Tuesday carries Tuesday's date and today's position, and
      // conflating them misreports how fresh the fix is.
      locationCapturedAt: widget.draft?.locationCapturedAt,
      date: savedDate,
    );
    final decision = await chooseFunding(context, provider, proposed);
    if (!mounted) return;
    if (decision == null) {
      setState(() => _saving = false);
      return;
    }
    final row = proposed.copyWith(cover: decision.cover);
    if (widget.draft?.id.startsWith('purchase-') == true) {
      final confirmed = await confirmBillUse(context, provider, row);
      if (!mounted) return;
      if (!confirmed) {
        setState(() => _saving = false);
        return;
      }
    }
    final written = await provider.addTransaction(row);
    if (!mounted) return;
    if (!written) {
      setState(() {
        _saving = false;
        _saveError = provider.error ?? 'Could not save. Please try again.';
      });
      AppHaptics.error();
      return;
    }

    // The tour advances on the real save, before the sheet pops. The controller
    // was captured above, while the sheet's own context still existed.
    tutorial?.signal('money.expenseSaved');

    Navigator.pop(context, row.id);
    AppHaptics.success();
    _announceSaved(messenger);
    if (!practice && !row.hasCoordinates) {
      unawaited(
        followUpTransactionLocation(
          navigator: rootNavigator,
          ledger: provider,
          row: row,
          fix: TransactionLocationService.capturePosition(),
        ),
      );
    }
  }

  /// The ledger replaces this with a hidden-save announcement when needed.
  void _announceSaved(ScaffoldMessengerState messenger) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Semantics(
            container: true,
            liveRegion: true,
            child: const Text('Expense saved'),
          ),
          duration: AppSnackBar.duration,
        ),
      );
  }

  /// Opens the "Other" screen and folds the answer back into the form.
  Future<void> _pickOtherCategory(TransactionProvider transactions) async {
    final choice = await OtherCategoryScreen.show(
      context,
      currentCustomName: _customCategoryName,
      savedCustomNames: transactions.recentCustomCategories,
    );
    if (choice == null || !mounted) return;

    // Persist a newly invented name so it is offered next time. The screen only
    // collects the choice; saving it belongs here, where the form that needs it
    // already lives.
    final customName = choice.customName;
    if (customName != null) {
      await transactions.addCustomCategory(customName);
      if (!mounted) return;
    }

    setState(() {
      if (choice.category == ExpenseCategory.other) {
        // Still "other", but now with a real name attached.
        _category = ExpenseCategory.other;
        _customCategoryName = customName;
      } else {
        // They picked a named type after all, so the expense is that category
        // and the custom name is no longer relevant.
        _category = choice.category;
        _customCategoryName = null;
      }
    });
  }
}

/// Cash or online, as two equal halves of one control.
/// Not a dropdown: there are only two answers, and a two-item menu costs a tap
/// to open and a tap to choose, where this is one tap. Not a switch either,
/// because "Online" is not the negation of "Cash" and a switch invites reading
/// it as on/off.
/// "Paid by" — the one extra field a shared trip asks for.
///
/// A single row of chips rather than a dropdown or a step of its own: the person
/// recording the expense usually is the person who paid, so the common case
/// needs no interaction, and the whole field disappears on a trip that is not
/// shared rather than sitting there disabled.
class _PaidByPicker extends StatelessWidget {
  const _PaidByPicker({
    required this.journey,
    required this.value,
    required this.onChanged,
  });

  final Journey journey;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _CategorySectionLabel('Paid by'),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final participant in journey.participants)
              ChoiceChip(
                key: ValueKey('paid-by-${participant.id}'),
                label: Text(
                  participant.id == journey.localParticipantId
                      ? '${participant.name} (you)'
                      : participant.name,
                ),
                selected: participant.id == value,
                onSelected: (_) => onChanged(participant.id),
              ),
          ],
        ),
      ],
    );
  }
}

class _CategorySectionLabel extends StatelessWidget {
  const _CategorySectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _CategoryPicker extends StatelessWidget {
  const _CategoryPicker({
    required this.selected,
    required this.customName,
    required this.recent,
    required this.planned,
    required this.customCategories,
    required this.onSelected,
    required this.onOther,
  });

  /// Opens the "Other" screen. "Other" is not a value you can select and move
  /// on from; it is a question about what kind.
  final VoidCallback onOther;

  final ExpenseCategory selected;
  final String? customName;
  final List<CategoryMeta> recent;
  final Set<String> planned;
  final List<String> customCategories;
  final void Function(ExpenseCategory category, String? customName) onSelected;

  String get _selectedId =>
      CategoryRegistry.metaFor(selected, customName: customName).id;
  List<CategoryMeta> _allCategories() {
    final names = <String>{};
    return [
      for (final m in [
        for (final c in ExpenseCategory.values)
          if (c != ExpenseCategory.other) CategoryRegistry.metaFor(c),
        // A plan may reference a category outside the recent shortcuts.
        // Resolve the stored ID first, even after renames or a restore.
        for (final id in planned)
          if (CategoryRegistry.customById(id) case final c?)
            if (c.kind == CategoryKind.expense)
              CategoryRegistry.metaForCustom(c),
        for (final n in customCategories)
          CategoryRegistry.metaFor(ExpenseCategory.other, customName: n),
        ...CategoryRegistry.suggestedExpenseTypes(),
        if (selected == ExpenseCategory.other)
          CategoryRegistry.metaFor(selected, customName: customName),
      ])
        if (names.add(m.name.toLowerCase())) m,
    ];
  }

  Future<void> _openMore(BuildContext context) async {
    final chosen = await showCategoryMoreSheet(
      context,
      categories: [
        ..._allCategories(),
        CategoryRegistry.metaFor(ExpenseCategory.other),
      ],
      createKind: CategoryKind.expense,
      selectedId: _selectedId,
    );
    if (chosen == null || !context.mounted) return;
    if (chosen.id == 'other') {
      // The door, not a value: the Other screen asks the next question.
      onOther();
      return;
    }
    _select(chosen);
  }

  /// Files [meta] as the value it stands for.
  ///
  /// A `custom:` or `suggested:` meta is a NAME inside Other, not one of the
  /// nine built-ins. `_categoryFor` reports Other for both, so reading only
  /// the category here dropped the name: picking "Coffee" from More filed a
  /// bare Other and the chip said "Other" instead of "Coffee". The name is
  /// what the Other bucket stores, so it has to travel with the selection.
  void _select(CategoryMeta meta) {
    if (meta.id.startsWith('custom:') || meta.id.startsWith('suggested:')) {
      onSelected(ExpenseCategory.other, meta.name);
      return;
    }
    onSelected(ExpenseCategory.values.byName(meta.id), null);
  }

  @override
  Widget build(BuildContext context) {
    final all = _allCategories();
    final available = {for (final m in all) m.id};
    return CategoryGrid(
      recent: [
        for (final m in recent)
          if (available.contains(m.id)) m,
      ],
      all: all,
      planned: planned,
      selectedId: _selectedId,
      onPick: _select,
      onMore: () => _openMore(context),
    );
  }
}

/// Whether [meta] is a category the expense form may offer.
///
/// Public and free of widget state on purpose: the picker chips, the prefilled
/// default and any test all have to agree on what "belongs on the expense form"
/// means, and a private method on the picker can only be reached by building
/// one.
///
/// Two different questions, because they fail in two different ways:
///
/// - a built-in id is offered when it names one of the nine expense
///   categories. An id the picker did not recognise used to be mapped through
///   `orElse: ExpenseCategory.other`, so tapping "Salary" silently selected
///   "Other";
/// - a `custom:` id is offered only when the name it carries is one the
///   EXPENSE side has saved. Ids are `custom:<lowercased name>` (see
///   [CustomCategory.id]), so this is a lookup against [expenseCustomNames] and
///   not a prefix test — the prefix test is what let a custom INCOME category
///   such as `custom:random` onto the expense form.
///
/// A `suggested:` id is deliberately still refused, which is what the previous
/// filter did: those resolve to a type that is not one of the nine, and the
/// main row has no dedicated tile for them. They are still searchable.
bool offeredOnExpenseForm(
  CategoryMeta meta, {
  required List<String> expenseCustomNames,
}) {
  if (meta.id.startsWith('suggested:')) {
    return false;
  }
  if (meta.id.startsWith('custom:')) {
    return expenseCustomNames.any(
      (n) =>
          CategoryRegistry.metaFor(ExpenseCategory.other, customName: n).id ==
          meta.id,
    );
  }
  return ExpenseCategory.values.any((c) => c.name == meta.id);
}

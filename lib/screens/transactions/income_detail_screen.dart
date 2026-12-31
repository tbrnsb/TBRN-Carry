import 'dart:async';

import 'receipt_scan_sheet.dart';

import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/services/receipt_scanner.dart';

import 'category_grid.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/widgets/civil_picker.dart';

import '../../models/payment_purpose.dart';
import '../budgets/money_plan_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/transaction_location_service.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/calculator.dart';
import 'package:daily_companion/utils/date_window.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/utils/iterable_ext.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/calculator_sheet.dart';
import 'package:daily_companion/widgets/context_menu_chip.dart';
import 'package:daily_companion/widgets/payment_method_picker.dart';

import 'transaction_place_follow_up.dart';
import 'category_more_sheet.dart';
import 'transaction_detail_view.dart';

class IncomeDetailScreen extends StatelessWidget {
  const IncomeDetailScreen({super.key, required this.income});

  final Income income;

  @override
  Widget build(BuildContext context) {
    // Selected rather than watched: this screen draws ONE income, so watching
    // the provider rebuilt it whenever any other transaction in the app moved.
    final current =
        context.select<TransactionProvider, Income?>(
          (p) => p
              .allLiveTransactions()
              .where((t) => t.id == income.id)
              .whereType<Income>()
              .firstOrNull,
        ) ??
        income;

    return Scaffold(
      appBar: AppBar(title: const Text('Transaction')),
      body: TransactionDetailView(
        transaction: current,
        onEdit: () => IncomeEditSheet.show(context: context, existing: current),
      ),
    );
  }
}

class IncomeEditSheet extends StatefulWidget {
  const IncomeEditSheet({super.key, this.existing, this.draft});
  final Income? draft;

  final Income? existing;

  static Future<void> show({
    required BuildContext context,
    Income? existing,
    Income? draft,
    ValueChanged<IncomePurpose>? onPlanned,
  }) async {
    final purpose = await showModalBottomSheet<IncomePurpose>(
      context: context,
      isScrollControlled: true,
      builder: (_) => IncomeEditSheet(existing: existing, draft: draft),
    );
    if (purpose == null || !context.mounted || purpose == IncomePurpose.later) {
      return;
    }
    if (onPlanned != null) {
      onPlanned(purpose);
      return;
    }
    await MoneyPlanScreen.open(
      context,
      payday: purpose == IncomePurpose.plan,
      tab: switch (purpose) {
        IncomePurpose.savings => 1,
        IncomePurpose.investing => 2,
        _ => 0,
      },
    );
  }

  @override
  State<IncomeEditSheet> createState() => _IncomeEditSheetState();
}

class _IncomeEditSheetState extends State<IncomeEditSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountFocus = FocusNode();
  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;
  late String _category;
  late DateTime _date;

  /// Whether the user chose a day or clock. A new form opens on "now", but the
  /// row should carry the instant it is SAVED unless they picked something.
  bool _dateCustomized = false;

  /// How the money arrived. Defaults to CASH for a new income — the common
  /// arrival — and to whatever an existing record carries.
  ///
  /// The default is for DISPLAY and for NEW rows only. An existing record's
  /// stored method is what the picker shows, and until the user touches the
  /// picker a save reproduces it unchanged, so editing any row — including a
  /// legacy one with nothing stored — never writes a method the user did not
  /// choose.
  PaymentMethod _paymentMethod = PaymentMethod.cash;

  /// Whether the user touched the picker, distinguishing "chose cash" from
  /// "cash is where the widget happens to start".
  bool _paymentMethodTouched = false;

  /// Which saved place this income belongs to, if the user named one.
  ///
  /// Null is the normal state and means "no place chosen", NOT "no place" — the
  /// raw coordinates are captured regardless, and stay null here until either
  /// the user picks from the chip or agrees to a proximity prompt.
  String? _locationId;

  /// The position already on this row, so the save can tell a fresh fix from the
  /// one it is replacing. Null on a new income row.
  double? _latitude;
  double? _longitude;
  IncomePurpose _purpose = IncomePurpose.later;
  final _savings = TextEditingController();

  int? get _savedMinor {
    if (_purpose != IncomePurpose.savings) return null;
    final raw = _savings.text.trim();
    if (!RegExp(r'^\d{1,14}(\.\d{1,2})?$').hasMatch(raw)) return null;
    final n = double.tryParse(raw);
    return n == null || n * 100 > maxMoneyMinorUnits
        ? null
        : moneyMinorUnits(n);
  }

  bool _saving = false;
  bool _scanningReceipt = false;
  bool _receiptPickerFailed = false;
  String? _saveError;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing ?? widget.draft;
    _amountController = TextEditingController(
      text: existing == null || existing.amountInMinorUnits == 0
          ? ''
          : AppFormat.editableAmount(existing.amount),
    );
    _descriptionController = TextEditingController(
      text: existing?.description ?? '',
    );
    _purpose = existing?.purpose ?? IncomePurpose.later;
    if (existing != null && _purpose == IncomePurpose.savings) {
      _savings.text = AppFormat.editableAmount(existing.savingsAmount / 100);
    }
    _category = existing?.category ?? 'salary';
    _date = existing?.date ?? DateTime.now();
    // What the picker STARTS on. For a legacy record this displays cash while
    // the stored value stays null — the same "show the default, never write
    // it" stance the expense sheet takes.
    _paymentMethod = existing?.paymentMethod ?? PaymentMethod.cash;
    _locationId = existing?.locationId;
    _latitude = existing?.latitude;
    _longitude = existing?.longitude;
  }

  @override
  void dispose() {
    _savings.dispose();
    _amountFocus.dispose();
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // Watched, so a place saved elsewhere while this sheet is open appears in
    // the menu without the sheet having to be reopened.
    final locations = context.watch<LocationProvider>().locations;

    final fields = SingleChildScrollView(
      key: const ValueKey('income-form-scroll'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _isEditing ? 'Edit income' : 'Add income',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            TextFormField(
              controller: _amountController,
              focusNode: _amountFocus,
              autofocus: !_isEditing,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                prefixText: context.select<SettingsProvider, String>(
                  (s) =>
                      ((widget.existing ?? widget.draft)?.currency ??
                              s.currency)
                          .symbol,
                ),
                prefixStyle: textTheme.headlineSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                hintText: '0.00',
                hintStyle: textTheme.headlineMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                // The same one entry point the expense field has: the
                // calculator fills; the form still decides when to file.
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
            const SizedBox(height: AppSpacing.lg),

            TextFormField(
              controller: _descriptionController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Description (optional)',
              ),
            ),

            const SizedBox(height: AppSpacing.xs),

            _IncomeCategoryPicker(
              selected: _category,
              onSelected: (category) {
                AppHaptics.select();
                setState(() {
                  _category = category;
                });
              },
            ),

            const SizedBox(height: AppSpacing.md),

            ReceiptDetailsHeader(
              showScanner:
                  !_isEditing &&
                  !PracticeMode.active &&
                  ReceiptScanner.isSupported,
              onScan: _saving || _scanningReceipt ? null : _scanReceipt,
            ),
            if (_receiptPickerFailed)
              Text(
                'Couldn’t open the photo picker. Try again or enter the amount manually.',
                style: TextStyle(color: colorScheme.error),
              ),
            const SizedBox(height: 8),
            // HOW THE MONEY ARRIVED — the one word that changes between the
            // two forms; the control, the two options and the cash default
            // are all the SAME widget the expense sheet uses, so the two
            // forms cannot drift apart again.
            PaymentMethodPicker(
              label: 'How did you receive it?',
              value: _paymentMethod,
              onChanged: (method) {
                AppHaptics.select();
                setState(() {
                  _paymentMethod = method;
                  _paymentMethodTouched = true;
                });
              },
            ),

            const SizedBox(height: AppSpacing.md),

            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.today_rounded, size: 18),
                  label: Text(AppFormat.chipDate(_date)),
                  onPressed: _pickDate,
                ),
                ActionChip(
                  avatar: const Icon(Icons.schedule_rounded, size: 18),
                  label: Text(AppFormat.timeOfChip(_date)),
                  onPressed: _pickTime,
                ),
                ActionChip(
                  avatar: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Now'),
                  onPressed: () {
                    AppHaptics.select();
                    setState(() {
                      _date = DateTime.now();
                      _dateCustomized = true;
                    });
                  },
                ),
                // The place chip, the SAME control the expense form uses.
                //
                // Income had no way to say where money arrived, so a place the
                // user was paid at — an office, a client, a home — was
                // invisible to everything that reads a location. Sharing the
                // control rather than writing a second one is what stops the
                // two forms drifting apart again.
                if (locations.isNotEmpty)
                  ContextMenuChip<String?>(
                    icon: Icons.place_rounded,
                    label: _locationId == null
                        ? 'No place'
                        : locations
                                  .where((l) => l.id == _locationId)
                                  .firstOrNull
                                  ?.name ??
                              'No place',
                    value: _locationId,
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('No place'),
                      ),
                      ...locations.map(
                        (l) =>
                            DropdownMenuItem(value: l.id, child: Text(l.name)),
                      ),
                    ],
                    onChanged: (v) => setState(() => _locationId = v),
                  ),
              ],
            ),

            if ((widget.existing ?? widget.draft)?.purpose ==
                    IncomePurpose.savings ||
                (widget.existing ?? widget.draft)?.currency == null ||
                (widget.existing ?? widget.draft)?.currency ==
                    context.read<TransactionProvider>().currency) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<IncomePurpose>(
                initialValue: _purpose,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Use this income'),
                items: [
                  for (final e in {
                    IncomePurpose.plan: 'Plan this money',
                    IncomePurpose.savings: 'Put into savings',
                    if ((widget.existing ?? widget.draft)?.purpose ==
                        IncomePurpose.investing)
                      IncomePurpose.investing: 'Existing investment reserve',
                    IncomePurpose.later: 'Decide later',
                  }.entries)
                    DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(
                        () => _purpose = value ?? IncomePurpose.later,
                      ),
              ),
              if (_purpose == IncomePurpose.savings) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('income-to-savings'),
                  controller: _savings,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount to save',
                    hintText: '0.00',
                    suffixIcon: TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(
                              () => _savings.text = _amountController.text,
                            ),
                      child: const Text('All'),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (_) {
                    final saved = _savedMinor;
                    final income = double.tryParse(_amountController.text) ?? 0;
                    if (saved == null || saved < 1) {
                      return 'Enter how much to save';
                    }
                    if (income.isFinite &&
                        income > 0 &&
                        income * 100 <= maxMoneyMinorUnits &&
                        saved > moneyMinorUnits(income)) {
                      return 'You can’t save more than this income';
                    }
                    return null;
                  },
                ),
                ValueListenableBuilder(
                  valueListenable: _amountController,
                  builder: (context, value, _) {
                    final income = double.tryParse(value.text) ?? 0;
                    final saved = _savedMinor ?? 0;
                    if (saved == 0 ||
                        !income.isFinite ||
                        income <= 0 ||
                        income * 100 > maxMoneyMinorUnits ||
                        moneyMinorUnits(income) < saved) {
                      return const Text('Save part of this income or tap All.');
                    }
                    final unit =
                        (widget.existing ?? widget.draft)?.currency ??
                        context.read<TransactionProvider>().currency;
                    return Text(
                      '${planMoney(unit, moneyMinorUnits(income) - saved)} left for everyday spending.',
                      style: textTheme.bodySmall,
                    );
                  },
                ),
              ] else if (_purpose != IncomePurpose.later)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(switch (_purpose) {
                    IncomePurpose.investing => 'This entry is still reserved. Choose Decide later to release it.',
                    _ => 'Choose how much to assign to each category. You can edit it later in Money plan.',
                  }, style: textTheme.bodySmall),
                ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (_saveError != null) ...[
              Container(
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
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ),
      ),
    );

    // Keep Save reachable even with the keyboard open. Only the fields
    // scroll, just as they do in the expense editor.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: fields),
          SafeArea(
            key: const ValueKey('income-save-bar'),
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
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _amountController,
                  builder: (context, value, _) {
                    final amount = double.tryParse(value.text.trim());
                    return AppButton.primary(
                      label: _isEditing ? 'Save changes' : 'Save income',
                      height: 52,
                      onPressed:
                          _saving ||
                              _scanningReceipt ||
                              amount == null ||
                              !amount.isFinite ||
                              amount <= 0
                          ? null
                          : _save,
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await pickCivilDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      if (!mounted) return;
      setState(
        // THE RE-PICKED DAY KEEPS THE CLOCK: the same combiner the expense
        // sheet uses, so the two forms cannot disagree about a re-pick.
        () {
          _date = combineDateAndTime(picked, _date.hour, _date.minute);
          _dateCustomized = true;
        },
      );
    }
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (time != null) {
      if (!mounted) return;
      setState(() {
        _date = combineDateAndTime(_date, time.hour, time.minute);
        _dateCustomized = true;
      });
    }
  }

  /// The calculator, one entry point on the amount field, exactly as the
  /// expense form offers it: it fills the field, it never files the income.
  Future<void> _openCalculator() async {
    AppHaptics.select();
    final result = await CalculatorSheet.show(
      context,
      initial: _amountController.text.trim().isEmpty
          ? null
          : _amountController.text.trim(),
    );
    if (!mounted || result == null) return;
    setState(
      () => _amountController.text = result == 0 ? '' : formatResult(result),
    );
  }

  Future<void> _scanReceipt() async {
    if (_scanningReceipt || _saving) return;
    setState(() {
      _scanningReceipt = true;
      _receiptPickerFailed = false;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final amount = await scanTransactionReceipt(
        context,
        widget.draft?.currency ?? context.read<TransactionProvider>().currency,
        amountFocus: _amountFocus,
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
    setState(() {
      _saving = true;
      _saveError = null;
    });

    // Captured before any await (and before the pop): the sheet's own context
    // is gone once the route closes, but the messenger it inherited is not.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final provider = context.read<TransactionProvider>();
    final savedDate = transactionTimestampForSave(
      shown: _date,
      customized: _dateCustomized,
      editing: _isEditing,
    );
    final description = _descriptionController.text.trim().isEmpty
        ? CategoryRegistry.metaForIncome(_category).name
        : _descriptionController.text.trim();

    // addTransaction/updateTransaction report whether the write reached
    // storage. Ignoring that and popping regardless is what used to lose a
    // failed save: the sheet closed, the typed amount was gone, and the only
    // trace was an error on the screen underneath the sheet.
    final bool saved;
    Income? locate;
    if (_isEditing) {
      saved = await provider.updateTransaction(
        widget.existing!.copyWith(
          purpose: _purpose,
          savedMinor: _savedMinor,
          amount: double.parse(_amountController.text),
          category: _category,
          description: description,
          locationId: _locationId,
          clearLocation: _locationId == null,
          // Only when the user touched the picker. On an untouched save the
          // stored method is left exactly as it was — [Income.copyWith]
          // receives null, meaning "keep" — so a legacy row is not quietly
          // reborn as cash just because it was opened for an edit.
          paymentMethod: _paymentMethodTouched ? _paymentMethod : null,
          date: savedDate,
        ),
      );
    } else {
      // THE SAME RULES AS AN EXPENSE, in the same order, for the same reason:
      // the write goes first and the position is backfilled. Money arriving
      // somewhere is recorded in the same place, by the same phone, at the same
      // moment as money leaving it -- but neither form should make the user wait
      // on a satellite to record that it happened.
      final row = Income(
        currency: widget.draft?.currency,
        customCategoryId: _category == widget.draft?.category
            ? widget.draft?.customCategoryId
            : null,
        customCategoryName: _category == widget.draft?.category
            ? widget.draft?.customCategoryName
            : null,
        purpose: _purpose,
        savedMinor: _savedMinor,
        amount: double.parse(_amountController.text),
        category: _category,
        description: description,
        // Defaults to cash, the common arrival — a deliberate default the
        // user can change with one tap, not a guess about existing data.
        paymentMethod: _paymentMethod,
        // Only a hand-chosen place goes on the first write.
        locationId: _locationId,
        latitude: _latitude,
        longitude: _longitude,
        locationCapturedAt: widget.draft?.locationCapturedAt,
        date: savedDate,
      );
      saved = await provider.addTransaction(row);
      if (saved && !PracticeMode.active && !row.hasCoordinates) locate = row;
    }

    if (!mounted) return;

    if (!saved) {
      AppHaptics.error();
      // Keep the sheet open with the entered values intact so the user can
      // retry, instead of leaving a spinner that never stops.
      setState(() {
        _saving = false;
        _saveError = provider.error ?? 'Could not save. Please try again.';
      });
      return;
    }

    AppHaptics.success();
    Navigator.pop(
      context,
      widget.existing?.purpose == _purpose ? null : _purpose,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Income saved'),
          duration: AppSnackBar.duration,
        ),
      );
    if (locate != null) {
      unawaited(
        followUpTransactionLocation(
          navigator: navigator,
          ledger: provider,
          row: locate,
          fix: TransactionLocationService.capturePosition(),
        ),
      );
    }
  }
}

class _IncomeCategoryPicker extends StatelessWidget {
  const _IncomeCategoryPicker({
    required this.selected,
    required this.onSelected,
  });

  final String selected;
  final ValueChanged<String> onSelected;

  List<CategoryMeta> get _allCategories => [
    for (final category in IncomeCategory.values) category.meta,
    ...CategoryRegistry.customCategories
        .where((c) => c.kind == CategoryKind.income)
        .map(CategoryRegistry.metaForCustom),
  ];

  Future<void> _openMore(BuildContext context) async {
    final chosen = await showCategoryMoreSheet(
      context,
      categories: _allCategories,
      createKind: CategoryKind.income,
      selectedId: selected,
    );
    if (chosen == null) return;
    // Stateless widget, so there is no State.mounted; `context.mounted` is the
    // equivalent guard. onSelected reaches the parent's setState, and the
    // sheet can outlive this page (e.g. the user pops it from a system back).
    if (!context.mounted) return;
    onSelected(chosen.id);
  }

  @override
  Widget build(BuildContext context) {
    final list = _allCategories;
    final ids = list.map((m) => m.id).toSet();
    final seen = <String>{};
    final recent =
        context
            .watch<TransactionProvider>()
            .myLedger
            .where((t) => t.isIncome)
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return CategoryGrid(
      income: true,
      all: list,
      selectedId: selected,
      recent: [
        for (final t in recent)
          if (ids.contains(t.categoryMeta.id) && seen.add(t.categoryMeta.id))
            t.categoryMeta,
      ],
      onPick: (m) => onSelected(m.id),
      onMore: () => _openMore(context),
    );
  }
}

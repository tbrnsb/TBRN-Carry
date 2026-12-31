import '../../services/commute_provider.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/content/trip_shared_notes.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/trip_snapshot.dart';
import 'package:daily_companion/screens/journeys/trip_import_sheet.dart';
import 'package:daily_companion/services/trip_snapshot_export.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// Trip costs, balances, suggested payments, and recorded repayments.
class TripSummaryScreen extends StatelessWidget {
  const TripSummaryScreen({super.key, required this.journeyId});

  final String journeyId;

  @override
  Widget build(BuildContext context) {
    // Selected rather than watched: this screen renders ONE trip, and watching
    // the provider rebuilt it whenever any other trip in the app changed.
    final journey = context.select<JourneyProvider, Journey?>(
      (p) => p.getJourneyById(journeyId),
    );

    if (journey == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Trip summary')),
        body: const Center(child: Text('That trip is no longer here.')),
      );
    }

    final currency = context.select<SettingsProvider, Currency>(
      (s) => s.currency,
    );
    context.watch<TransactionProvider?>();
    return FutureBuilder<Map<Currency, TripCurrencySettlement>>(
      future: context.read<JourneyProvider>().tripSettlements(
        journeyId,
        fallback: currency,
      ),
      builder: (context, snapshot) {
        final groups = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Trip summary'),
            actions: const [_SharedNotesButton()],
          ),
          body: snapshot.hasError
              ? const Center(child: Text('Could not load the trip summary.'))
              : groups == null
              ? const Center(child: CircularProgressIndicator())
              : _SummaryBody(journey: journey, groups: groups),
          bottomNavigationBar: groups == null
              ? null
              : _SummaryActions(journey: journey, groups: groups),
        );
      },
    );
  }
}

class _SummaryBody extends StatelessWidget {
  const _SummaryBody({required this.journey, required this.groups});

  final Journey journey;
  final Map<Currency, TripCurrencySettlement> groups;

  @override
  Widget build(BuildContext context) {
    if (!journey.isShared) return const _NotSharedNotice();

    final settled = journey.settledTransfers.toSet();
    final everyoneEven = groups.values.every(
      (group) =>
          group.missingPayers.isEmpty && group.settlement.allPaid(settled),
    );
    return ListView(
      padding: AppSpacing.screenPadding,
      children: [
        for (final entry in groups.entries)
          _CurrencySummary(
            journey: journey,
            currency: entry.key,
            group: entry.value,
            showCurrency: groups.length > 1,
            settled: settled,
          ),
        if (everyoneEven)
          Text(
            'Everyone is even.',
            style: AppType.meta(Theme.of(context).colorScheme),
          ),
        const SizedBox(height: AppSpacing.xxs),
        Align(
          alignment: Alignment.centerLeft,
          child: IntrinsicWidth(
            child: AppButton.tertiary(
              key: const ValueKey('import-trip-file'),
              label: "Import someone else's file",
              icon: Icons.file_download_rounded,
              onPressed: () => TripImportSheet.show(context),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}

class _CurrencySummary extends StatelessWidget {
  const _CurrencySummary({
    required this.journey,
    required this.currency,
    required this.group,
    required this.showCurrency,
    required this.settled,
  });

  final Journey journey;
  final Currency currency;
  final TripCurrencySettlement group;
  final bool showCurrency;
  final Set<String> settled;

  @override
  Widget build(BuildContext context) {
    final settlement = group.settlement;
    final paid = settlement.transfers
        .where((transfer) => settled.contains(transfer.key))
        .toList();
    final outstanding = settlement.transfers
        .where((transfer) => !settled.contains(transfer.key))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showCurrency) SectionHeader(currency.code),
        _Headline(settlement: settlement, currencySymbol: currency.symbol),
        if (group.missingPayers.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          _MissingPayers(
            expenses: group.missingPayers,
            journey: journey,
            currency: currency,
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        SectionHeader('People'),
        const SizedBox(height: AppSpacing.xs),
        _Balances(
          balances: settlement.balancesAfterPaid(settled),
          journey: journey,
          currencySymbol: currency.symbol,
        ),
        if (outstanding.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          SectionHeader('Suggested payments'),
          const SizedBox(height: AppSpacing.xs),
          _TransferList(
            transfers: outstanding,
            journey: journey,
            settled: settled,
            currencySymbol: currency.symbol,
          ),
        ],
        if (paid.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          _SettledList(
            transfers: paid,
            journey: journey,
            settled: settled,
            currencySymbol: currency.symbol,
            currencyCode: showCurrency ? currency.code : null,
          ),
        ],
      ],
    );
  }
}

class _MissingPayers extends StatelessWidget {
  const _MissingPayers({
    required this.expenses,
    required this.journey,
    required this.currency,
  });

  final List<Expense> expenses;
  final Journey journey;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppSurface(
      tier: AppSurfaceTier.raised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Payer needed', style: AppType.rowTitle(scheme)),
          const Text('Assign a payer to include these expenses in the split.'),
          for (final expense in expenses)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                expense.description.trim().isEmpty
                    ? expense.effectiveCategoryName
                    : expense.description,
              ),
              subtitle: Text(
                AppFormat.money(expense.amount, symbol: currency.symbol),
              ),
              trailing: TextButton(
                key: ValueKey('assign-payer-${expense.id}'),
                onPressed: () => _assign(context, expense),
                child: const Text('Assign payer'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _assign(BuildContext context, Expense expense) async {
    final transactions = context.read<TransactionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Who paid?'),
        children: [
          for (final person in journey.participants)
            SimpleDialogOption(
              onPressed: () async {
                final saved = await transactions.updateTransaction(
                  expense.copyWith(
                    paidByParticipantId: person.id,
                    currency: currency,
                  ),
                );
                if (!dialogContext.mounted) return;
                if (saved) {
                  Navigator.pop(dialogContext);
                } else {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Could not assign the payer.'),
                    ),
                  );
                }
              },
              child: Text(person.name),
            ),
        ],
      ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline({required this.settlement, required this.currencySymbol});

  final TripSettlement settlement;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AmountText(
          // The TRIP's cost, not the attributed part of it. The journey page
          // shows this same figure, and two screens about one trip quoting two
          // totals would be a bug, not a rounding curiosity.
          settlement.tripTotal,
          role: AmountRole.display,
          symbol: currencySymbol,
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          'across ${settlement.participantCount} people',
          style: AppType.meta(scheme),
        ),
        if (settlement.hasUnattributed) ...[
          const SizedBox(height: AppSpacing.xxs),
          // A fact, not a paragraph. The money exists and is in the total; it
          // simply has no payer to split it against.
          Text(
            'No payer recorded for '
            '${AppFormat.money(settlement.unattributed, symbol: currencySymbol)}',
            style: AppType.meta(scheme),
          ),
        ],
      ],
    );
  }
}

class _Balances extends StatelessWidget {
  const _Balances({
    required this.balances,
    required this.journey,
    required this.currencySymbol,
  });

  final List<ParticipantBalance> balances;
  final Journey journey;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        for (final balance in balances)
          LeaderRow(
            label: balance.id == journey.localParticipantId
                ? '${balance.name} (you)'
                : balance.name,
            // The ListView already owns the 16dp page edge; a second inset
            // would indent the names against the header above them.
            horizontalPadding: 0,
            valueWidget: balance.netInPaise == 0
                ? Text('even', style: AppType.meta(scheme))
                : AmountText(
                    balance.net.abs(),
                    sign: AmountSign.signed,
                    isExpense: balance.netInPaise < 0,
                    role: AmountRole.row,
                    tone: balance.netInPaise > 0
                        ? AmountTone.positive
                        : AmountTone.negative,
                    symbol: currencySymbol,
                  ),
          ),
      ],
    );
  }
}

/// The transfers that are already paid, collapsed.
///
/// They are not deleted: the record of a payment is what makes "Reopen"
/// meaningful, and the reader can still open the list to confirm what moved.
/// Collapsed because the question this page answers is what is STILL owed.
class _SettledList extends StatelessWidget {
  const _SettledList({
    required this.transfers,
    required this.journey,
    required this.settled,
    required this.currencySymbol,
    this.currencyCode,
  });

  final List<Transfer> transfers;
  final Journey journey;
  final Set<String> settled;
  final String currencySymbol;
  final String? currencyCode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ExpansionTile(
      key: ValueKey(
        currencyCode == null
            ? 'settled-transfers'
            : 'settled-transfers-$currencyCode',
      ),
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: Text('Settled (${transfers.length})', style: AppType.meta(scheme)),
      children: [
        for (final transfer in transfers)
          _TransferRow(
            journeyId: journey.id,
            transfer: transfer,
            settled: settled.contains(transfer.key),
            currencySymbol: currencySymbol,
          ),
      ],
    );
  }
}

/// The transfers, each tickable.
///
/// A tick records a KEY. It does not create a transaction, and it must not: a
/// reimbursement is money coming back for money already spent, and recording one
/// as income would inflate income, the balance, the charts and every budget. The
/// expense still counts fully against the user's own spending; the split tracks
/// a receivable, nothing more.
class _TransferList extends StatelessWidget {
  const _TransferList({
    required this.transfers,
    required this.journey,
    required this.settled,
    required this.currencySymbol,
  });

  final List<Transfer> transfers;
  final Journey journey;
  final Set<String> settled;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final transfer in transfers)
          _TransferRow(
            journeyId: journey.id,
            transfer: transfer,
            settled: settled.contains(transfer.key),
            currencySymbol: currencySymbol,
          ),
      ],
    );
  }
}

class _TransferRow extends StatelessWidget {
  const _TransferRow({
    required this.journeyId,
    required this.transfer,
    required this.settled,
    required this.currencySymbol,
  });

  final String journeyId;
  final Transfer transfer;
  final bool settled;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: AppSurface(
        tier: AppSurfaceTier.raised,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: InkWell(
          key: ValueKey('transfer-${transfer.key}'),
          onTap: () => _toggle(context),
          borderRadius: AppRadii.controlRadius,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            child: Row(
              children: [
                Checkbox(
                  key: ValueKey('transfer-tick-${transfer.key}'),
                  value: settled,
                  onChanged: (_) => _toggle(context),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    '${transfer.fromName} pays ${transfer.toName}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      decoration: settled ? TextDecoration.lineThrough : null,
                      color: settled
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  AppFormat.money(transfer.amount, symbol: currencySymbol),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: settled ? scheme.onSurfaceVariant : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggle(BuildContext context) async {
    AppHaptics.select();
    await context.read<JourneyProvider>().toggleTransferSettled(
      journeyId,
      transfer.key,
    );
  }
}

/// Export, "we're even", and the outstanding state, pinned so the buttons a
/// group reaches for are reachable without scrolling to the bottom.
class _SummaryActions extends StatelessWidget {
  const _SummaryActions({required this.journey, required this.groups});

  final Journey journey;
  final Map<Currency, TripCurrencySettlement> groups;

  @override
  Widget build(BuildContext context) {
    final hasMissingPayers = groups.values.any(
      (group) => group.missingPayers.isNotEmpty,
    );
    final hasOutstanding = groups.values.any(
      (group) => group.settlement.transfers.any(
        (transfer) => !journey.settledTransfers.contains(transfer.key),
      ),
    );
    final canSettle = hasOutstanding && !hasMissingPayers;
    final canReopen = !hasOutstanding && journey.settledTransfers.isNotEmpty;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Row(
          children: [
            // BOTH actions are secondary: sharing and settling are two ways to
            // close the same trip, neither is the screen's one primary. Equal
            // flex, equal height, same radius, so the pair reads as a choice.
            Expanded(
              child: AppButton.secondary(
                key: const ValueKey('share-trip-file'),
                label: 'Share',
                icon: Icons.ios_share_rounded,
                height: 52,
                onPressed: () => _share(context),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: AppButton.secondary(
                key: const ValueKey('mark-trip-settled'),
                label: canSettle ? "We're even" : 'Reopen',
                icon: Icons.done_all_rounded,
                height: 52,
                onPressed: canSettle
                    ? () => _markSettled(context)
                    : canReopen
                    ? () => _reopen(context)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final journeys = context.read<JourneyProvider>();
    final fallback = context.read<SettingsProvider>().currency;

    try {
      final snapshot = await journeys.buildSnapshot(journey.id);
      if (!context.mounted) return;
      final preview = await showModalBottomSheet<TripSnapshot>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _SharePreview(snapshot: snapshot, fallback: fallback),
      );
      if (preview == null) return;
      await TripSnapshotExport.shareSnapshot(preview);
    } catch (_) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not share the trip file.')),
      );
    }
  }

  /// "We're even" — the whole trip settled in one action.
  ///
  /// People say this over a table and move on. Without it the app nags about an
  /// outstanding balance after the group has already settled, which is worse
  /// than saying nothing.
  Future<void> _markSettled(BuildContext context) async {
    await context.read<JourneyProvider>().markWholeTripSettled(
      journey.id,
      fallback: context.read<SettingsProvider>().currency,
    );
  }

  Future<void> _reopen(BuildContext context) async {
    final journeys = context.read<JourneyProvider>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reopen the trip?'),
        content: const Text(
          'Every ticked payment goes back to outstanding. The trip itself is '
          'not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep as is'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reopen'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await journeys.clearSettledTransfers(journey.id);
    }
  }
}

class _SharePreview extends StatefulWidget {
  const _SharePreview({required this.snapshot, required this.fallback});

  final TripSnapshot snapshot;
  final Currency fallback;

  @override
  State<_SharePreview> createState() => _SharePreviewState();
}

class _SharePreviewState extends State<_SharePreview> {
  bool _includeRoute = false;
  bool _includeDetails = false;

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final privateRoute =
        snapshot.journey.commute != null &&
        (context.watch<CommuteProvider?>()?.hideSharedEndpoints ?? true);
    final names = snapshot.journey.participants
        .map((person) => person.name)
        .join(', ');
    final currencies = snapshot.expenses
        .map((expense) => expense.currencyOr(widget.fallback).code)
        .toSet()
        .join(', ');
    return SafeArea(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Preview trip file',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (names.isNotEmpty) Text('People · $names'),
            Text(
              '${snapshot.expenses.length} expense records with amounts, payers and dates${currencies.isEmpty ? '' : ' ($currencies)'}',
            ),
            const Text(
              'Includes trip dates and recorded payments. GPS data, photos and payment methods stay on this phone.',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include route and stop names'),
              subtitle: Text(
                privateRoute
                    ? 'Route names are hidden in Commute privacy.'
                    : 'Shares place names and stop arrival times.',
              ),
              value: !privateRoute && _includeRoute,
              onChanged: privateRoute
                  ? null
                  : (value) => setState(() => _includeRoute = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include notes and expense descriptions'),
              subtitle: const Text(
                'Shares trip notes and expense labels and categories.',
              ),
              value: _includeDetails,
              onChanged: (value) => setState(() => _includeDetails = value),
            ),
            AppButton.primary(
              label: 'Share trip file',
              onPressed: () => Navigator.pop(
                context,
                TripSnapshotExport.forSharing(
                  snapshot,
                  fallback: widget.fallback,
                  includeRoute: !privateRoute && _includeRoute,
                  includeDetails: _includeDetails,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The (i) in the app bar: the shared-trip limitations, on their own sheet.
///
/// Off the screen but reachable. The copy is [tripSharedNotes], the same three
/// paragraphs the manual prints, so there is one statement of what this feature
/// does not do.
class _SharedNotesButton extends StatelessWidget {
  const _SharedNotesButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey('trip-shared-notes'),
      tooltip: 'Shared trips',
      icon: const Icon(Icons.info_outline_rounded),
      onPressed: () => _SharedNotesSheet.show(context),
    );
  }
}

class _SharedNotesSheet extends StatelessWidget {
  const _SharedNotesSheet();

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SharedNotesSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Shared trips', style: AppType.screenTitleOf(context)),
            const SizedBox(height: AppSpacing.sm),
            for (final note in tripSharedNotes) ...[
              Text(note, style: AppType.body(scheme)),
              const SizedBox(height: AppSpacing.sm),
            ],
            const SizedBox(height: AppSpacing.xxs),
            SizedBox(
              width: double.infinity,
              child: AppButton.secondary(
                key: const ValueKey('close-shared-notes'),
                label: 'Done',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotSharedNotice extends StatelessWidget {
  const _NotSharedNotice();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // ONE muted state line, on the content edge. A non-shared trip is a fact
    // about the trip, not a problem to explain, and the journey page is where
    // people are added — this screen does not need to say so twice.
    return Padding(
      padding: AppSpacing.screenPadding,
      child: Text('No one else on this trip.', style: AppType.meta(scheme)),
    );
  }
}

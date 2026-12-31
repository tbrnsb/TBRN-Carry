import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/journeys/trip_summary_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

/// The "Shared" block on journey detail — a FLAT section.
///
/// This is where a trip becomes shared: who is on it, which of them is you, what
/// each person fronted, and the way into the summary that turns all of it into
/// "who pays whom".
///
/// It renders on EVERY trip, as one section on the page's own ground: no card,
/// no filled slab and no add button wearing a black circle. A control here is a
/// line of text or an outlined action, the same vocabulary as the rest of the
/// screen. Two shapes:
///
///  - a trip that is going to be shared, solo roster or not, gets the whole
///    thing;
///  - a trip the user DECLARED solo gets one control, which turns sharing back
///    on. It used to render nothing at all, which looked like a decision and was
///    a trap: `isSolo` could be set from the start-trip form and then never
///    unset from anywhere.
class TripSharedSection extends StatelessWidget {
  const TripSharedSection({
    super.key,
    required this.journeyId,
    this.showHeader = true,
  });

  final String journeyId;

  /// Whether the section prints its own `Shared` header.
  ///
  /// False when it is expanded under the Details row: that row already says
  /// "Shared", and a second heading would state the same word twice on one
  /// page. Everything else about the section is unchanged.
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    // Selected rather than watched: this section draws one trip, so a change to
    // any other trip used to rebuild it for nothing.
    final journey = context.select<JourneyProvider, Journey?>(
      (p) => p.getJourneyById(journeyId),
    );
    // A vanished journey is the only reason to render nothing at all. An EMPTY
    // roster used to hide this section too, which made the feature unreachable:
    // adding a person is the only way in, so a trip with nobody on it could
    // never get anybody on it.
    if (journey == null) return const SizedBox.shrink();

    final hasPeople = journey.participants.isNotEmpty;

    // A trip the user DECLARED solo takes its own branch rather than the whole
    // section disappearing. Declaring it solo is a statement about how the trip
    // is going, not a locked door — and hiding the section hid the only control
    // that could take it back.
    //
    // What it does NOT get is the machinery: no roster, no "which one are you",
    // no add control. Those belong to a trip that is going to be shared, and
    // offering them first would make "solo" mean "shared with nobody yet" — the
    // very thing the flag exists to distinguish. One control, which is the one
    // that turns sharing back on.
    if (journey.isSolo) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeader) ...[
            const SizedBox(height: AppSpacing.lg),
            _SectionTitle(value: 'Solo'),
            const SizedBox(height: AppSpacing.xs),
          ],
          // One flat control, on the section's own edge. Declaring a trip solo
          // is not a card of explanation; the header above already says what
          // the trip is, and this is the one thing that changes it.
          AppButton.tertiary(
            key: const ValueKey('make-trip-shared'),
            icon: Icons.group_add_outlined,
            label: 'This trip is shared after all',
            onPressed: () =>
                context.read<JourneyProvider>().setSolo(journeyId, solo: false),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          const SizedBox(height: AppSpacing.lg),
          _SectionTitle(
            value: journey.isShared
                ? '${journey.participants.length} people'
                : 'Solo so far',
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        // With nobody on the trip yet there is nobody to be, so the who-am-I
        // question is not asked and the roster is not drawn — there is nothing
        // in either. The add control still is, because it is the way in.
        if (hasPeople) ...[
          _WhoAmI(journey: journey),
          const SizedBox(height: AppSpacing.md),
          _ParticipantList(journey: journey),
          const SizedBox(height: AppSpacing.sm),
        ],
        // ONE FLAT WAY IN. The inline field and its filled icon button made the
        // section look like a form that was always open; adding a person is an
        // occasional act and gets one quiet line.
        AppButton.tertiary(
          key: const ValueKey('add-person'),
          icon: Icons.person_add_alt_rounded,
          label: 'Add person',
          onPressed: () => _promptAddPerson(context, journey),
        ),
        if (journey.isShared) ...[
          const SizedBox(height: AppSpacing.xs),
          // Outlined, not a filled slab: the summary is a destination, not the
          // screen's one primary action.
          AppButton.secondary(
            key: const ValueKey('open-trip-summary'),
            icon: Icons.balance_rounded,
            label: 'Open trip summary',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TripSummaryScreen(journeyId: journeyId),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Asks for a name, then writes it. Cancelling writes nothing.
  ///
  /// The write happens INSIDE the dialog's Add tap and the dialog closes only
  /// once it has landed. Closing first and writing after would start the save
  /// from a route-pop continuation, which is a frame (or an animation) later
  /// than the tap the user made — and, in a widget test, outside the zone that
  /// can drive the store.
  Future<void> _promptAddPerson(BuildContext context, Journey journey) async {
    final provider = context.read<JourneyProvider>();
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _AddPersonDialog(
        onAdd: (name) async =>
            await provider.addParticipant(journey.id, name) != null,
      ),
    );
    if (!context.mounted) return;

    if (added == true) {
      // Two people on a trip can share a name, so this only confirms the tap
      // landed; the roster row itself is what disambiguates them.
      AppHaptics.tap();
    } else if (added == false) {
      AppHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Semantics(
            container: true,
            liveRegion: true,
            child: const Text('Could not add that name.'),
          ),
        ),
      );
    }
  }
}

/// The section header: `Shared` on the left, the trip's shape on the right.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.value});

  final String value;

  @override
  Widget build(BuildContext context) => SectionHeader(
    'Shared',
    trailing: Text(
      value,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// "Which one are you?"
///
/// Required, not optional, and deliberately the first thing in the section:
/// without it the app can compute the whole settlement but cannot say what *you*
/// owe, which is the only number anyone opening this screen wants.
///
/// The question is the whole instruction. The paragraph that used to sit under
/// it re-explained the arithmetic to someone about to tap their own name.
class _WhoAmI extends StatelessWidget {
  const _WhoAmI({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localId = journey.localParticipantId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Which one are you?', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final participant in journey.participants)
              ChoiceChip(
                key: ValueKey('who-am-i-${participant.id}'),
                label: Text(participant.name),
                selected: participant.id == localId,
                onSelected: (_) async {
                  AppHaptics.select();
                  await context.read<JourneyProvider>().setLocalParticipant(
                    journey.id,
                    participant.id,
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Each person: paid, fair share, net.
class _ParticipantList extends StatelessWidget {
  const _ParticipantList({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ParticipantTotal>>(
      future: context.read<JourneyProvider>().participantTotalsFor(journey.id),
      builder: (context, snapshot) {
        final totals = snapshot.data ?? const <ParticipantTotal>[];
        if (totals.isEmpty) return const SizedBox.shrink();

        final shares = equalShares(
          totalInPaise: totals.fold<int>(
            0,
            (sum, t) => sum + t.amountPaidInPaise,
          ),
          totals: totals,
        );
        final currencySymbol = context.select<SettingsProvider, String>(
          (s) => s.currency.symbol,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < totals.length; i++)
              _ParticipantRow(
                total: totals[i],
                shareInPaise: shares[i],
                isMe: totals[i].id == journey.localParticipantId,
                currencySymbol: currencySymbol,
                onRemove: () => _confirmRemove(context, totals[i]),
              ),
          ],
        );
      },
    );
  }

  Future<void> _confirmRemove(
    BuildContext context,
    ParticipantTotal person,
  ) async {
    final journeys = context.read<JourneyProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${person.name}?'),
        content: const Text(
          'Their expenses stay on the trip — the money was really spent — but '
          'they stop counting in the settlement, and a file they share later '
          'will not add them back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await journeys.removeParticipant(journey.id, person.id);
  }
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({
    required this.total,
    required this.shareInPaise,
    required this.isMe,
    required this.currencySymbol,
    required this.onRemove,
  });

  final ParticipantTotal total;
  final int shareInPaise;
  final bool isMe;
  final String currencySymbol;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = AppTokens.of(context);
    final netInPaise = total.amountPaidInPaise - shareInPaise;
    final isOwed = netInPaise > 0;
    final owes = netInPaise < 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        total.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: AppSpacing.xs),
                      _Badge(
                        text: 'You',
                        color: scheme.primaryContainer,
                        onColor: scheme.onPrimaryContainer,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'paid ${AppFormat.money(total.amountPaidInPaise / 100, symbol: currencySymbol)}, '
                  'share ${AppFormat.money(shareInPaise / 100, symbol: currencySymbol)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                isOwed
                    ? '+${AppFormat.money(netInPaise / 100, symbol: currencySymbol)}'
                    : owes
                    ? AppFormat.money(
                        netInPaise.abs() / 100,
                        symbol: currencySymbol,
                      )
                    : AppFormat.money(0, symbol: currencySymbol),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isOwed
                      ? tokens.income
                      : owes
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
              ),
              Text(
                isOwed
                    ? 'is owed'
                    : owes
                    ? 'owes'
                    : 'even',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          IconButton(
            key: ValueKey('remove-${total.id}'),
            tooltip: 'Remove ${total.name}',
            // No `visualDensity: compact` here: compact sizes this to 40x40,
            // and the remove control is the one that costs somebody their
            // share of a settlement — it should not be the smallest thing on
            // the row.
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

/// "Add person" by name, asked in a small dialog.
///
/// A dialog rather than a field parked in the section: the inline text field
/// plus its filled icon button read as a form that was always open, and the
/// section is a roster, not a form. Cancel writes nothing; Add is dead until
/// the field has a name in it.
class _AddPersonDialog extends StatefulWidget {
  const _AddPersonDialog({required this.onAdd});

  /// Writes the name. True when it landed, which is what closes the dialog;
  /// false leaves it open so the reader can try another name.
  final Future<bool> Function(String name) onAdd;

  @override
  State<_AddPersonDialog> createState() => _AddPersonDialogState();
}

class _AddPersonDialogState extends State<_AddPersonDialog> {
  final _controller = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _name => _controller.text.trim();

  Future<void> _submit() async {
    if (_name.isEmpty || _busy) return;
    setState(() => _busy = true);
    final added = await widget.onAdd(_name);
    if (!mounted) return;
    if (added) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add person'),
      content: TextField(
        key: const ValueKey('add-person-name'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'Name'),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('add-person-submit'),
          onPressed: _name.isEmpty || _busy ? null : _submit,
          child: const Text('Add'),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.color,
    required this.onColor,
  });

  final String text;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: AppRadii.pillRadius,
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: onColor, fontWeight: FontWeight.w700),
      ),
    );
  }
}

import 'package:daily_companion/widgets/edition.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/place_launcher.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/utils/location_settings.dart';
import 'package:daily_companion/widgets/section_header.dart';
import 'package:daily_companion/widgets/settings_controls.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import '../transactions/expense_detail_screen.dart';
import '../transactions/income_detail_screen.dart';
import 'add_location_screen.dart';
import 'place_card_editor.dart';
import 'place_card_surface.dart';
import '../../models/place_card.dart';

/// Everything recorded at one saved place.
///
/// WHY THIS EXISTS. A saved place was a row in a list with three menu items:
/// open in maps, edit, delete. There was nowhere to see what had actually
/// happened there — not how many transactions, not the total, not the history —
/// even though the data was all there and `getTransactionsByLocation` existed to
/// read it with nothing calling it. A place you have saved fifteen transactions
/// against was a place the app could not tell you anything about.
///
/// The link from a transaction to here is the other half: tapping the place name
/// on a transaction opens this, so the app has a path in both directions instead
/// of the place knowing about transactions but never being reachable from one.
class LocationDetailScreen extends StatelessWidget {
  const LocationDetailScreen({super.key, required this.location});

  /// The place as it was when this screen was pushed.
  ///
  /// A navigation argument, not the source of truth. Anything this screen READS
  /// comes from the provider instead — see [place] — because the screen is a
  /// long-lived route and the place is editable from here.
  final Location location;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final currency = context.select<SettingsProvider, String>(
      (s) => s.currency.symbol,
    );

    // Re-resolved rather than taken from the argument. [location] is a snapshot
    // of the moment the route was pushed, so the arrival switch read its value
    // from a field that could never change: the provider recorded the tap and
    // the switch stayed where it was, leaving the user to conclude the control
    // had done nothing. The subtitle is the same value read a second time, so
    // the switch and the sentence under it could disagree with each other.
    //
    // Null only when the place has since been deleted, and then the snapshot is
    // the least-worst thing to keep drawing rather than throwing on a route
    // that is already on screen.
    //
    // Selected rather than watched: this screen draws one place, so watching
    // the provider rebuilt it whenever any other place in the app changed.
    final place =
        context.select<LocationProvider, Location?>(
          (p) => p.getLocationById(location.id),
        ) ??
        location;

    // How far the user is from this place right now. Null when there is no
    // fix — the line then stays off the screen rather than claiming a distance
    // the app does not have.
    final distance = context.select<LocationProvider, double?>((p) {
      if (p.currentPosition == null) return null;
      return p.getDistanceToLocation(place.id);
    });

    // How trustworthy that distance is. Selected rather than watched for the
    // same reason as [distance]: this screen draws one place, and rebuilding
    // it every time any other fix changed would be work the reader can see.
    final accuracy = context.select<LocationProvider, double?>(
      (p) => p.currentPosition?.accuracy,
    );
    final approximate =
        accuracy != null && accuracy > LocationProvider.poorAccuracyMeters;

    // Whether the fix behind it has aged past the staleness window. Passed
    // through, so this screen's distance line says what the Places list
    // says one screen away instead of printing a number as if current.
    final fixStale = context.select<LocationProvider, bool>(
      (p) => p.isFixStale,
    );

    // Every transaction ever filed against this place, across all months and
    // both directions.
    final transactions =
        context
            .watch<TransactionProvider>()
            .transactionsAtLocation(place.id)
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));

    final expenses = transactions.where((t) => t.isExpense).toList();
    final income = transactions.where((t) => t.isIncome).toList();
    final spent = expenses.fold<double>(0, (sum, t) => sum + t.amount);
    final earned = income.fold<double>(0, (sum, t) => sum + t.amount);

    final colors = Theme.of(context).colorScheme;
    void openMaps() => PlaceLauncher.openOrExplain(
      context,
      PlaceLink(
        latitude: place.latitude,
        longitude: place.longitude,
        name: place.name,
      ),
    );
    final arrival = SettingsQuietScope(
      quiet: true,
      child: SettingsSwitchRow(
        key: const ValueKey('place-notifications-toggle'),
        label: 'Notify when I arrive',
        value: place.notificationsEnabled,
        onChanged: (value) => _setNotifications(context, place, value),
      ),
    );
    final arrivalNote = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Only when this place is the destination of an active journey.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.4),
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved place'),
        actions: [
          if (!isDaypass)
            IconButton(
              key: const ValueKey('location-detail-maps'),
              tooltip: 'Open in maps',
              icon: const Icon(Icons.open_in_new_rounded),
              onPressed: openMaps,
            ),
          IconButton(
            tooltip: place.pinned ? 'Unpin place' : 'Pin place',
            icon: Icon(place.pinned ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => context.read<LocationProvider>().updateLocation(
              place.copyWith(pinned: !place.pinned),
            ),
          ),
          IconButton(
            key: const ValueKey('location-detail-edit'),
            tooltip: 'Edit place',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () => AddLocationScreen.show(context, location: place),
          ),
        ],
      ),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          _Header(
            location: place,
            icon: PlaceIcons.resolve(place.icon),
            distance: distance,
            approximate: approximate,
            fixStale: fixStale,
          ),
          if (isDaypass) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('location-detail-maps'),
              onPressed: openMaps,
              icon: const Icon(Icons.near_me_outlined),
              label: const Text('Open in maps'),
            ),
            const SizedBox(height: 12),
            arrival,
            arrivalNote,
          ],
          const SizedBox(height: AppSpacing.lg),

          if (isDaypass) const SectionHeader('Spending at this place'),
          Container(
            key: const ValueKey('place-stats'),
            decoration: BoxDecoration(
              color: isDaypass ? colors.tertiaryContainer : null,
              borderRadius: isDaypass ? BorderRadius.circular(16) : null,
              border: isDaypass
                  ? null
                  : Border(
                      top: BorderSide(color: roles.line),
                      bottom: BorderSide(color: roles.line),
                    ),
            ),
            padding: EdgeInsets.symmetric(
              vertical: 12,
              horizontal: isDaypass ? 12 : 0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _StatValue(
                    key: const ValueKey('place-stat-transactions'),
                    label: 'Transactions',
                    value: '${transactions.length}',
                    color: isDaypass ? colors.onTertiaryContainer : roles.text,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _StatValue(
                    key: const ValueKey('place-stat-spent'),
                    label: 'Spent here',
                    value: AppFormat.money(spent, symbol: currency),
                    color: isDaypass
                        ? colors.onTertiaryContainer
                        : roles.accent,
                    valueKey: const ValueKey('place-stat-spent-value'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _StatValue(
                    key: const ValueKey('place-stat-received'),
                    label: 'Received',
                    value: AppFormat.money(earned, symbol: currency),
                    color: isDaypass ? colors.onTertiaryContainer : roles.green,
                    valueKey: const ValueKey('place-stat-received-value'),
                  ),
                ),
              ],
            ),
          ),

          if (!isDaypass) ...[
            const SizedBox(height: AppSpacing.lg),
            arrival,
            arrivalNote,
          ],
          if (transactions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader('Breakdown'),
            const SizedBox(height: AppSpacing.xs),
            _Breakdown(transactions: transactions, currency: currency),
          ],

          const SizedBox(height: AppSpacing.lg),
          SectionHeader(
            transactions.isEmpty ? 'Nothing recorded yet' : 'History',
          ),
          const SizedBox(height: AppSpacing.xs),

          // An empty history needs no prose: the header already says there is
          // nothing recorded, and the place detail is a page of facts.
          if (transactions.isNotEmpty)
            for (var i = 0; i < transactions.length; i++) ...[
              if (i > 0) Divider(height: 1, color: roles.line),
              // The shared row, with its own 16dp horizontal inset removed:
              // the list is already padded 16, and the row must start on the
              // page's content edge, not 16dp inside it.
              TransactionRow(
                transaction: transactions[i],
                currencySymbol: currency,
                title: transactions[i].description.isEmpty
                    ? transactions[i].categoryMeta.name
                    : transactions[i].description,
                meta:
                    '${transactions[i].categoryMeta.name}, '
                    '${AppFormat.shortDate(transactions[i].date)}',
                horizontalPadding: 0,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => transactions[i].isExpense
                        ? ExpenseDetailScreen(
                            expense: transactions[i] as Expense,
                          )
                        : IncomeDetailScreen(income: transactions[i] as Income),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }
}

/// Turns one place's arrival alerts on or off — and, when they go ON, makes
/// sure the phone will actually show them.
///
/// WHY THIS EXISTS. This switch is the moment a person actually WANTS an
/// alert, and on Android 13+ `POST_NOTIFICATIONS` starts denied on a fresh
/// install: flipping it ON while the permission is unasked left the toggle
/// reading ON and the system quietly dropping every arrival alert, with no
/// screen saying why. The Settings "Alerts" row could ask, but only for a user
/// who went looking for it.
///
/// The permission is asked for AT MOST ONCE per install — see
/// [NotificationService.hasAskedPermission]. A second request after a refusal
/// is a silent no-op Android never shows anyone, so from then on this path
/// skips the prompt and goes straight to the explanation plus a way into
/// system Settings, which is the only route left.
///
/// Deliberately here rather than inside
/// `LocationProvider.setNotificationsEnabled`: recording the switch is a data
/// change and needs no cooperation from the user, while asking and explaining
/// both need a screen. The provider is untouched.
Future<void> _setNotifications(
  BuildContext context,
  Location place,
  bool enabled,
) async {
  // Read BEFORE the first await: a BuildContext must not be read across an
  // async gap, so the two things needed afterwards are captured up front.
  final messenger = ScaffoldMessenger.of(context);
  final locations = context.read<LocationProvider>();

  await locations.setNotificationsEnabled(place.id, enabled: enabled);

  // Turning alerts OFF needs no permission — a switch that stops saying yes is
  // not blocked by anything, and prompting here would ask the user to decide
  // about notifications while they are in the middle of declining them.
  if (!enabled) return;

  final allowed = await NotificationService.ensurePermission();
  if (!context.mounted || allowed) return;

  // The system said no, or has already been asked and said no — the same
  // answer either way for this user. Neither can be fixed from here, so the
  // message says what the phone is doing and the action goes to the one place
  // that can change it.
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        'Your phone is blocking alerts from this app, so arrival alerts at '
        '${place.name} will not appear. Allow notifications for this app in '
        'your phone settings.',
      ),
      duration: const Duration(seconds: 8),
      action: SnackBarAction(
        label: 'Settings',
        onPressed: () {
          // Checked HERE, immediately before the context is used, and not with
          // the `mounted` check above: this callback runs whenever the user
          // gets round to tapping it — up to eight seconds later, and the
          // prompt that put this SnackBar up could have taken the screen off
          // the tree in the meantime. A stale context that opens a settings
          // intent is a crash on a tap that was meant to fix the problem.
          if (!context.mounted) return;
          openAppSettingsForLocation(context);
        },
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.location,
    required this.icon,
    required this.distance,
    required this.approximate,
    required this.fixStale,
  });

  final Location location;
  final IconData icon;

  /// How far the user is from this place right now, or null without a fix.
  final double? distance;

  /// Whether the fix behind [distance] is too coarse to write as an exact
  /// number, so the line says so instead of letting its decimals lie.
  final bool approximate;

  /// Whether the fix behind [distance] has aged past [LocationProvider.
  /// staleFixAge]. The distance still prints — it is the best number there
  /// is — but it no longer claims to be current, matching the words the
  /// Places list says one screen away.
  final bool fixStale;

  @override
  Widget build(BuildContext context) {
    final design = context.select<SettingsProvider, PlaceCardDesign?>(
      (settings) => settings.placeCard(location.artwork),
    );
    if (design == null && location.artwork.startsWith('card:')) {
      return FutureBuilder<List<PlaceCardDesign>>(
        future: PlaceCardDesign.bundled,
        builder: (_, snapshot) => _content(
          context,
          snapshot.data?.where((d) => d.id == location.artwork).firstOrNull,
        ),
      );
    }
    return _content(context, design);
  }

  Widget _content(BuildContext context, PlaceCardDesign? design) {
    final roles = DesignRoles.of(context);
    final journey = location.journeyId == null
        ? null
        : context.read<JourneyProvider>().getJourneyById(location.journeyId!);
    // Local, so null-check promotion applies (public fields do not promote).
    final distanceFromUser = distance;

    final coordinateStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 15,
      fontWeight: FontWeight.w400,
      fontVariations: const [FontVariation('wght', 400)],
      fontFeatures: AppType.tabularFigures,
      color: roles.text,
    );
    final metaStyle = TextStyle(
      fontFamily: 'Bricolage',
      fontSize: 13,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
      color: roles.sub,
    );

    final colors = Theme.of(context).colorScheme;
    final (paper, foreground) = placeCardColors(colors, location.color, design);
    final ink = isDaypass ? foreground : roles.text;
    final subInk = isDaypass ? foreground : roles.sub;
    final title = Semantics(
      header: true,
      child: Text(
        location.name,
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: ink),
      ),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Coordinates and radius are SEPARATE lines: the PDF's overlap
        // is an export glitch, and a 1.6x text scale must not merge
        // them.
        Text(
          '${location.latitude.toStringAsFixed(4)}, '
          '${location.longitude.toStringAsFixed(4)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: coordinateStyle.copyWith(color: ink),
        ),
        const SizedBox(height: 2),
        Text(
          '${location.radiusMeters.toStringAsFixed(0)} m radius',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: metaStyle.copyWith(color: subInk),
        ),
        if (distanceFromUser != null) ...[
          const SizedBox(height: 2),
          // Same distance the list shows, formatted for humans
          // (`49.3 km`, not `49314 m`), with the unit spelled out for
          // a screen reader. No fix means no line: an absent fact is
          // quieter than a dash plus a paragraph explaining the dash.
          Semantics(
            container: true,
            excludeSemantics: true,
            label:
                '${AppFormat.distance(distanceFromUser, spoken: true)}'
                '${approximate ? ', approximate' : ''}'
                '${fixStale ? ', stale fix' : ''}',
            child: Text(
              '${AppFormat.distance(distanceFromUser)} away'
              '${approximate ? ', approximate' : ''}'
              '${fixStale ? ', stale fix' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: metaStyle.copyWith(color: subInk),
            ),
          ),
        ],
        if (location.description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            location.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Bricolage',
              fontSize: 15,
              fontWeight: FontWeight.w500,
              fontVariations: const [FontVariation('wght', 500)],
              color: ink,
            ),
          ),
        ],
        if (journey != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'On ${journey.title}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: metaStyle.copyWith(color: subInk),
          ),
        ],
      ],
    );
    if (isDaypass) {
      return PlaceCardSurface(
        key: const ValueKey('place-header-card'),
        paper: paper,
        ink: ink,
        artwork: location.artwork,
        custom: design,
        mirror: location.mirrorArtwork,
        strength: location.artStrength,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: 'Customise place card',
                    onPressed: () => editPlaceCard(context, location),
                    icon: Container(
                      alignment: Alignment.center,
                      height: 58,
                      width: 58,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: ink.withValues(alpha: .55)),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        fit: StackFit.expand,
                        children: [
                          Icon(icon, size: 25, color: ink),
                          Align(
                            alignment: Alignment.bottomRight,
                            child: CircleAvatar(
                              radius: 10,
                              backgroundColor: ink,
                              child: Icon(
                                Icons.brush_rounded,
                                color: paper,
                                size: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: ink.withValues(alpha: .4)),
              const SizedBox(height: 12),
              facts,
            ],
          ),
        ),
      );
    }

    return Column(
      key: const ValueKey('place-header-card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: colors.primary),
            const SizedBox(width: 12),
            Expanded(child: title),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: colors.primary, width: 3)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: facts,
        ),
      ],
    );
  }
}

class _StatValue extends StatelessWidget {
  const _StatValue({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    this.valueKey,
  });

  final String label;
  final String value;
  final Color color;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'Bricolage',
              fontSize: 12,
              fontWeight: FontWeight.w500,
              fontVariations: const [FontVariation('wght', 500)],
              color: roles.sub,
            ),
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            key: valueKey,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: 'Bricolage',
              fontSize: 17,
              fontWeight: FontWeight.w600,
              fontVariations: const [FontVariation('wght', 600)],
              fontFeatures: AppType.tabularFigures,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

String _breakdownKey(String id, bool isIncome) =>
    '$id-${isIncome ? 'income' : 'expense'}';

/// Spending and income at this place, split by category + direction.
class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.transactions, required this.currency});

  final List<Transaction> transactions;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);

    // Grouped by category AND direction. Expense `Other` and income
    // `Other Income` both report id `other`, so the id alone merged Rs. 500 of
    // spending with Rs. 700 of earnings into one Rs. 1,200 row. The direction
    // is part of the fact: a donut of both at once would put spending and
    // earnings on the same scale.
    final byCategory =
        <({String id, bool isIncome}), ({CategoryMeta meta, double amount})>{};
    for (final t in transactions) {
      final meta = t.categoryMeta;
      final key = (id: meta.id, isIncome: t.isIncome);
      final current = byCategory[key];
      byCategory[key] = (meta: meta, amount: (current?.amount ?? 0) + t.amount);
    }
    final rows = [
      for (final entry in byCategory.entries)
        (
          key: _breakdownKey(entry.key.id, entry.key.isIncome),
          meta: entry.value.meta,
          amount: entry.value.amount,
        ),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    final total = rows.fold<double>(0, (sum, row) => sum + row.amount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              key: ValueKey<String>('place-breakdown-${row.key}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      key: ValueKey<String>('place-breakdown-dot-${row.key}'),
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppCategorySurfaces.on(
                          row.meta,
                          scheme,
                          page: roles.bg,
                        ),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        row.meta.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Bricolage',
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          fontVariations: const [FontVariation('wght', 500)],
                          color: roles.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          AppFormat.money(row.amount, symbol: currency),
                          key: ValueKey<String>(
                            'place-breakdown-amount-${row.key}',
                          ),
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontFamily: 'Bricolage',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            fontVariations: const [FontVariation('wght', 600)],
                            fontFeatures: AppType.tabularFigures,
                            color: roles.text,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: roles.surface2),
                        FractionallySizedBox(
                          key: ValueKey<String>(
                            'place-breakdown-bar-${row.key}',
                          ),
                          alignment: Alignment.centerLeft,
                          widthFactor: total == 0
                              ? 0
                              : (row.amount / total).clamp(0.0, 1.0),
                          child: ColoredBox(
                            color: AppCategorySurfaces.on(
                              row.meta,
                              scheme,
                              page: roles.bg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

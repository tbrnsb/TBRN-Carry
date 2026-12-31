/// Deterministic suggestions for settling a shared trip in whole minor units.
///
/// Matching creditors and debtors in descending balance order clears all
/// balances in at most one fewer payment than the number of participants.
/// Participant IDs break ties so the same inputs always give the same result.
library;

/// One person's contribution to a shared trip.
///
/// [amountPaidInPaise] is an integer count of paise (1 rupee = 100 paise), not a
/// double. 13900 split three ways is 4633.33…, and accumulating that in binary
/// floating point is how a settlement screen ends up disagreeing with the amount
/// printed at the top of it by a paisa. All arithmetic below is integer.
class ParticipantTotal {
  const ParticipantTotal({
    required this.id,
    required this.name,
    required this.amountPaidInPaise,
  });

  /// The participant's id. Stable across phones, because it comes from the
  /// trip's own record.
  final String id;

  /// The display name. Denormalised into an exported snapshot on purpose: an
  /// imported file has to be readable without resolving ids against anything.
  final String name;

  /// What this person paid, in paise.
  final int amountPaidInPaise;

  /// Convenience for callers holding a rupee `double`, such as the sum of a
  /// person's expenses. Rounded once, here at the edge, rather than smeared
  /// through the arithmetic as a double.
  factory ParticipantTotal.fromRupees({
    required String id,
    required String name,
    required double amountPaid,
  }) {
    return ParticipantTotal(
      id: id,
      name: name,
      amountPaidInPaise: paise(amountPaid),
    );
  }

  @override
  String toString() => 'ParticipantTotal($id, $name, $amountPaidInPaise paise)';
}

/// A single payment that clears part of the balance.
class Transfer {
  const Transfer({
    required this.fromId,
    required this.fromName,
    required this.toId,
    required this.toName,
    required this.amountInPaise,
    this.recordedKey,
  });

  /// Who pays.
  final String fromId;
  final String fromName;

  /// Who receives.
  final String toId;
  final String toName;

  /// How much, in paise. Always a whole number: the result of [settle] has no
  /// fractional paise in it.
  final int amountInPaise;

  /// The stable key a settled transfer is recorded under.
  ///
  /// A key and not a row: the settlement is recomputed from the expenses every
  /// time it is shown, so a tick has to be recognisable in the *next* run of the
  /// same computation. `fromId>toId:amountInPaise` survives that, and two
  /// devices that both imported the same snapshot compute the same key for the
  /// same transfer — which is what stops a re-import duplicating ticks.
  final String? recordedKey;
  String get key => recordedKey ?? '$fromId>$toId:$amountInPaise';

  /// The amount in rupees, for display. Exact: [amountInPaise] is a whole
  /// number of paise, so this never shows a spurious decimal.
  double get amount => amountInPaise / 100;

  /// Value equality, so two runs of [settle] over the same input compare equal.
  ///
  /// Not cosmetic: [settle] builds a fresh list every time it is called, so
  /// without this the determinism guarantee could only be tested by comparing
  /// [key]s, and nothing could ever put a [Transfer] in a `Set` or compare it
  /// against a stored one.
  @override
  bool operator ==(Object other) {
    return other is Transfer &&
        other.fromId == fromId &&
        other.toId == toId &&
        other.amountInPaise == amountInPaise;
  }

  @override
  int get hashCode => Object.hash(fromId, toId, amountInPaise);

  @override
  String toString() => 'Transfer($fromName → $toName, $amountInPaise paise)';
}

/// A person's position on a shared trip, in whole paise.
class ParticipantBalance {
  const ParticipantBalance({
    required this.id,
    required this.name,
    required this.amountPaidInPaise,
    required this.shareInPaise,
    required this.netInPaise,
  });

  final String id;
  final String name;
  final int amountPaidInPaise;

  /// Their equal share of the trip, in paise.
  final int shareInPaise;

  /// What they paid minus their share. Positive means they are owed it;
  /// negative means they owe it.
  final int netInPaise;

  bool get isCreditor => netInPaise > 0;
  bool get isDebtor => netInPaise < 0;
  bool get isSquare => netInPaise == 0;

  double get paid => amountPaidInPaise / 100;
  double get share => shareInPaise / 100;
  double get net => netInPaise / 100;
}

/// What a trip looks like before anyone asks who owes whom.
class TripSettlement {
  const TripSettlement({
    required this.balances,
    required this.transfers,
    required this.totalInPaise,
    required this.isShared,
    this.unattributedInPaise = 0,
  });

  /// One entry per participant, in the input order.
  final List<ParticipantBalance> balances;

  /// The payments that settle the trip. Empty when nobody owes anything.
  final List<Transfer> transfers;

  /// Money on the trip that is attributed to a named person, in paise.
  ///
  /// NOT the whole cost of the trip. An expense with no payer — saved before
  /// "Paid by" existed, or whose payer is not on the roster — is real money the
  /// group spent and belongs in [tripTotalInPaise], but it belongs to nobody, so
  /// splitting it between people who never paid it would be a lie. It is
  /// reported separately as [unattributedInPaise] and shown on screen.
  final int totalInPaise;

  /// The trip's real cost for SETTLEMENT: [totalInPaise] plus
  /// [unattributedInPaise]. Trashed trip expenses stay in this read, because
  /// the money was really spent on the trip.
  ///
  /// NOT the display total. The card, the row, the hero and the widget read
  /// `TransactionProvider.tripSpendForJourney`, which keeps only live rows so
  /// the headline agrees with the expense list beside it.
  int get tripTotalInPaise => totalInPaise + unattributedInPaise;

  /// Trip money no participant is recorded as having paid, in paise.
  final int unattributedInPaise;

  /// False when there is nobody to settle between.
  ///
  /// A trip needs at least two participants before "who owes whom" is a
  /// question; with one participant the answer is trivially zero, and dividing by
  /// the headcount would be a division by one dressed up as a calculation.
  final bool isShared;

  /// Money attributed to people, in rupees.
  double get total => totalInPaise / 100;

  /// The whole trip, in rupees.
  double get tripTotal => tripTotalInPaise / 100;

  double get unattributed => unattributedInPaise / 100;

  bool get hasUnattributed => unattributedInPaise != 0;

  int get participantCount => balances.length;

  /// True when no money needs to move at all — either nobody owes anything, or
  /// there is nobody to owe between.
  bool get isSettled => !isShared || (!hasUnattributed && transfers.isEmpty);

  /// What still needs to move, in paise. Zero once [isSettled].
  int get outstandingInPaise =>
      transfers.fold<int>(0, (sum, t) => sum + t.amountInPaise);

  /// Whether every transfer has been marked paid.
  ///
  /// True when there is nothing to pay at all: every transfer in an empty list
  /// is settled, and a trip with no transfers is already even. This is the
  /// question the summary asks before it prints "Everyone is even." or offers
  /// the settle action.
  bool allPaid(Set<String> settledKeys) {
    return !hasUnattributed &&
        transfers.every((transfer) => settledKeys.contains(transfer.key));
  }

  /// The balances as they stand once [settledKeys] have been paid.
  ///
  /// A settled transfer moves its amount from the payer's net toward zero and
  /// the payee's net toward zero: the payer owed it, so paying adds it back;
  /// the payee was owed it, so receiving subtracts it. Every other balance is
  /// untouched.
  ///
  /// Keys, not rows: the settlement is recomputed from the expenses, so a
  /// stored tick can outlive the transfer it named. A key that matches nothing
  /// is IGNORED — it must not crash, and it must not zero somebody who never
  /// paid anything. Iterating the transfers rather than the keys makes that
  /// automatic, and makes a duplicated key harmless: each transfer is applied
  /// at most once per call.
  ///
  /// The original [balances] are not mutated; a fresh list is returned, so
  /// clearing the ticks (Reopen) restores the original figures by definition.
  List<ParticipantBalance> balancesAfterPaid(Set<String> settledKeys) {
    if (settledKeys.isEmpty || transfers.isEmpty) return balances;

    final deltas = <String, int>{};
    for (final transfer in transfers) {
      if (!settledKeys.contains(transfer.key)) continue;
      deltas[transfer.fromId] =
          (deltas[transfer.fromId] ?? 0) + transfer.amountInPaise;
      deltas[transfer.toId] =
          (deltas[transfer.toId] ?? 0) - transfer.amountInPaise;
    }
    if (deltas.isEmpty) return balances;

    return [
      for (final balance in balances)
        ParticipantBalance(
          id: balance.id,
          name: balance.name,
          amountPaidInPaise: balance.amountPaidInPaise,
          shareInPaise: balance.shareInPaise,
          netInPaise: balance.netInPaise + (deltas[balance.id] ?? 0),
        ),
    ];
  }

  /// [id]'s balance, or null when they are not on this trip.
  ///
  /// Null rather than a zero balance: a participant id from a file that has not
  /// been applied yet must not read as "you owe nothing", which is the one
  /// answer that would be confidently wrong.
  ParticipantBalance? balanceFor(String? id) {
    if (id == null) return null;
    for (final balance in balances) {
      if (balance.id == id) return balance;
    }
    return null;
  }
}

/// [amount] rupees as whole paise, rounded half away from zero.
int paise(double amount) => (amount * 100).round();

/// [value] in whole paise as rupees. Exact both ways for any whole paise.
double rupees(int value) => value / 100;

/// The whole picture: every balance plus the transfers that clear them.
///
/// Separate from [settle] because the summary screen shows both — "Sita owes
/// Rs 1,633" and "2 payments settle everything" — and computing them in two
/// places is how they come to disagree.
TripSettlement settlementFor(
  List<ParticipantTotal> totals, {
  int unattributedInPaise = 0,
  Set<String> paidKeys = const {},
  String keyPrefix = '',
}) {
  final balances = balancesFor(totals);
  final names = {for (final total in totals) total.id: total.name};
  final paid = [for (final key in paidKeys) ?_readPaidTransfer(key, names)];
  final recorded = TripSettlement(
    balances: balances,
    transfers: paid,
    totalInPaise: 0,
    isShared: isShared(totals),
  );
  final deltas = recorded.balancesAfterPaid(paidKeys);
  final outstanding = _suggestTransfers(deltas);
  return TripSettlement(
    balances: balances,
    transfers: [
      ...paid,
      for (final payment in outstanding)
        _assignPaymentKey(payment, keyPrefix, paidKeys),
    ],
    totalInPaise: totals.fold<int>(0, (sum, t) => sum + t.amountPaidInPaise),
    isShared: isShared(totals),
    unattributedInPaise: unattributedInPaise,
  );
}

/// Whether [totals] describes something worth settling between people.
///
/// Exposed because a screen has to ask this before it offers a summary at all,
/// and the answer must not be "totals.length > 0" in three places.
bool isShared(List<ParticipantTotal> totals) => totals.length >= 2;

/// Each participant's paid amount, share and net.
///
/// Shares come from the same allocation [settle] uses, so the numbers a
/// participant sees beside their name cannot drift from the transfers below.
List<ParticipantBalance> balancesFor(List<ParticipantTotal> totals) {
  if (totals.isEmpty) return const [];
  final shares = equalShares(totalInPaise: _totalOf(totals), totals: totals);
  return [
    for (var i = 0; i < totals.length; i++)
      ParticipantBalance(
        id: totals[i].id,
        name: totals[i].name,
        amountPaidInPaise: totals[i].amountPaidInPaise,
        shareInPaise: shares[i],
        netInPaise: totals[i].amountPaidInPaise - shares[i],
      ),
  ];
}

/// Suggested transfers that leave every participant square.
List<Transfer> settle(List<ParticipantTotal> totals) =>
    _suggestTransfers(balancesFor(totals));

Transfer? _readPaidTransfer(String key, Map<String, String> names) {
  final match = RegExp(r'^(?:[A-Z]{3}\|)?([^>]+)>([^:]+):(\d+)(?:#\d+)?$')
      .firstMatch(key);
  if (match == null) return null;
  final from = match[1]!;
  final to = match[2]!;
  final amount = int.tryParse(match[3]!);
  if (from == to || amount == null || amount <= 0) return null;
  final fromName = names[from];
  final toName = names[to];
  if (fromName == null || toName == null) return null;
  return Transfer(
    fromId: from,
    fromName: fromName,
    toId: to,
    toName: toName,
    amountInPaise: amount,
    recordedKey: key,
  );
}

Transfer _assignPaymentKey(Transfer transfer, String prefix, Set<String> paid) {
  final base = '$prefix${transfer.key}';
  var key = base;
  for (var occurrence = 2; paid.contains(key); occurrence++) {
    key = '$base#$occurrence';
  }
  return Transfer(
    fromId: transfer.fromId,
    fromName: transfer.fromName,
    toId: transfer.toId,
    toName: transfer.toName,
    amountInPaise: transfer.amountInPaise,
    recordedKey: key,
  );
}

List<Transfer> _suggestTransfers(List<ParticipantBalance> balances) {
  if (balances.length < 2) return const [];
  final nets = [
    for (final balance in balances)
      _Balance(
        id: balance.id,
        name: balance.name,
        netInPaise: balance.netInPaise,
      ),
  ];
  final creditors = nets.where((e) => e.netInPaise > 0).toList()
    ..sort(_byCredit);
  // Debtiest first, which is the *most negative* net. Sorting debtors by net
  // descending — the same direction as the creditors — would pair the smallest
  // debt against the largest credit and can emit an extra transfer, so the two
  // sides are sorted by magnitude in opposite directions.
  final debtors = nets.where((e) => e.netInPaise < 0).toList()..sort(_byDebt);

  final transfers = <Transfer>[];
  var creditor = 0;
  var debtor = 0;

  while (creditor < creditors.length && debtor < debtors.length) {
    final to = creditors[creditor];
    final from = debtors[debtor];

    // Both sides are whole paise, so min() is exact and never leaves a
    // fractional remainder behind for the next pair.
    final amount = to.remaining < -from.remaining
        ? to.remaining
        : -from.remaining;

    transfers.add(
      Transfer(
        fromId: from.id,
        fromName: from.name,
        toId: to.id,
        toName: to.name,
        amountInPaise: amount,
      ),
    );

    to.remaining -= amount;
    from.remaining += amount;

    // Advance a side only once it is square, so a creditor smaller than the
    // current debtor is fully paid off before the next debtor is considered.
    if (to.remaining == 0) creditor++;
    if (from.remaining == 0) debtor++;
  }

  // Every net summed to zero and each step moved the same amount from a debtor
  // to a creditor, so nothing can be left over. Asserted rather than patched:
  // a residual here would mean the arithmetic above is wrong, and quietly
  // pushing it onto somebody would hide that.
  assert(
    transfers.fold<int>(0, (sum, t) => sum + t.amountInPaise) ==
        creditors.fold<int>(0, (sum, c) => sum + c.netInPaise),
    'transfers must total exactly what is owed',
  );

  return transfers;
}

/// Splits [totalInPaise] into `totals.length` integer shares summing to it.
///
/// When it does not divide — 13900 across three people does not, and a trip of
/// friends rarely does — the leftover paise has to land somewhere, and where it
/// lands is a visible number on a screen people are about to argue about. So the
/// shares are made to sum to the total *exactly*, and the residual goes to the
/// **largest creditor**.
///
/// That is the same rule [settle] ends on: if a paiso has to be pushed
/// somewhere, it goes onto the person the group is already paying. It keeps
/// every debtor's share at the floor, so no one is shortchanged by the rounding,
/// and it costs one paisa of rounding on the creditor rather than on someone who
/// has to find the cash.
///
/// Ties break by largest paid, then by id, so the result is deterministic
/// whatever the input order. A trip where nobody is a creditor at all — everyone
/// owes nothing because they paid the same — falls back to the largest payer,
/// which is also safe: the nets stay balanced and no transfer appears.
List<int> equalShares({
  required int totalInPaise,
  required List<ParticipantTotal> totals,
}) {
  final count = totals.length;
  if (count == 0) return const [];

  // Dart's `~/` truncates towards zero, so a NEGATIVE total would leave a
  // negative leftover and the shares would not add up. A negative total is
  // reachable: a hand-edited or malformed import file can carry a negative
  // amount, and this function's job is to survive that rather than to trust the
  // input. Borrowing one from the base turns the leftover back into a
  // non-negative remainder.
  var base = totalInPaise ~/ count;
  var leftover = totalInPaise - base * count;
  if (leftover < 0) {
    base -= 1;
    leftover += count;
  }

  final shares = List<int>.filled(count, base);

  if (leftover == 0) return shares;

  // Which participant absorbs the residual. A creditor by net, falling back to
  // the largest payer when the trip nets out square.
  var target = _largestCreditorIndex(totals, base);
  target ??= _largestPayerIndex(totals);

  for (var i = 0; i < leftover; i++) {
    shares[target]++;
  }

  assert(
    shares.fold<int>(0, (sum, v) => sum + v) == totalInPaise,
    'shares must sum to $totalInPaise exactly',
  );

  return shares;
}

/// Index of whoever is owed the most once everyone has been given [share].
int? _largestCreditorIndex(List<ParticipantTotal> totals, int share) {
  int? best;
  var bestNet = 0;
  for (var i = 0; i < totals.length; i++) {
    final net = totals[i].amountPaidInPaise - share;
    if (net <= 0) continue;
    if (best == null ||
        net > bestNet ||
        (net == bestNet && _prefer(i, best, totals))) {
      best = i;
      bestNet = net;
    }
  }
  return best;
}

int _largestPayerIndex(List<ParticipantTotal> totals) {
  var best = 0;
  for (var i = 1; i < totals.length; i++) {
    if (_prefer(i, best, totals)) best = i;
  }
  return best;
}

/// Largest paid first, then id, so the choice never depends on input order.
bool _prefer(int a, int b, List<ParticipantTotal> totals) {
  final byPaid = totals[b].amountPaidInPaise.compareTo(
    totals[a].amountPaidInPaise,
  );
  if (byPaid != 0) return byPaid < 0;
  return totals[a].id.compareTo(totals[b].id) < 0;
}

int _totalOf(List<ParticipantTotal> totals) {
  return totals.fold<int>(0, (sum, t) => sum + t.amountPaidInPaise);
}

/// Largest creditor first: net descending, id as the tie-break.
int _byCredit(_Balance a, _Balance b) {
  final byNet = b.netInPaise.compareTo(a.netInPaise);
  if (byNet != 0) return byNet;
  return a.id.compareTo(b.id);
}

/// Largest debtor first: net ascending, since a debt is stored as a negative
/// net. Ids break ties.
int _byDebt(_Balance a, _Balance b) {
  final byNet = a.netInPaise.compareTo(b.netInPaise);
  if (byNet != 0) return byNet;
  return a.id.compareTo(b.id);
}

/// A mutable running balance, used only inside [settle]'s matching loop.
class _Balance {
  _Balance({required this.id, required this.name, required this.netInPaise});

  final String id;
  final String name;
  final int netInPaise;

  /// What is still owed to this creditor, or still owed by this debtor.
  late int remaining = netInPaise;
}

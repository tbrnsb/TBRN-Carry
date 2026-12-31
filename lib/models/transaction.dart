import 'package:uuid/uuid.dart';

import 'currency.dart';
import 'payment_purpose.dart';
import 'expense_category_meta.dart';

enum TransactionType { expense, income }

/// How the money actually moved.
///
/// Deliberately not a set of accounts. Several wallets was considered and
/// rejected: it turns a two-tap field into a ledger, and every balance in the
/// app would then have to say which wallet it is talking about. This answers
/// the question people actually ask of a single expense — did I hand over
/// cash or tap my phone.
enum PaymentMethod { cash, online }

extension PaymentMethodX on PaymentMethod {
  String get label => this == PaymentMethod.cash ? 'Cash' : 'Online';

  /// Reads a persisted value, or null when there is nothing usable.
  ///
  /// Null is a real state, not a failure: every record written before this
  /// field existed has no payment method, and guessing "cash" would put a fact
  /// in the user's data that they never entered.
  static PaymentMethod? fromName(String? name) {
    if (name == null) return null;
    for (final method in PaymentMethod.values) {
      if (method.name == name) return method;
    }
    return null;
  }
}

extension TransactionTypeX on TransactionType {
  String get label {
    final name = toString().split('.').last;
    return name[0].toUpperCase() + name.substring(1);
  }
}

/// Base class for money moving in or out.
///
/// Sealed on purpose: only [Expense] and [Income] are valid. A bare
/// `Transaction` carries no category, so it would persist and then silently
/// deserialise back as an "Other" expense. Making it sealed removes the
/// possibility of creating one by accident.
sealed class Transaction {
  final String id;
  final int amountInMinorUnits;

  double get amount => amountInMinorUnits / 100;

  final Currency? _currency;

  /// Stored currency, or a recognised mark carried by a legacy row.
  Currency? get currency => _currency ?? CurrencyX.fromSymbol(displaySymbol);

  Currency currencyOr(Currency fallback) => currency ?? fallback;

  String currencySymbolOr(String fallback) =>
      currency?.symbol ?? displaySymbol ?? fallback;

  final TransactionType type;
  final String description;
  final String? customCategoryName;

  /// The STABLE id of the custom category this row belongs to, when it has one.
  ///
  /// Added after the name snapshot, so every record written before it existed
  /// has no id and must keep loading. [customCategoryName] remains the snapshot
  /// shown when the category has since been deleted; the id is what lets a
  /// rename follow history without rewriting every row.
  ///
  /// Null for a built-in category and for every legacy record until the
  /// one-time migration maps its name to a category.
  final String? customCategoryId;

  /// Null when it was never recorded, which is the case for every record
  /// written before this field existed.
  final PaymentMethod? paymentMethod;

  /// The original mark on a legacy row. New rows store the currency code.
  final String? displaySymbol;

  final DateTime date;
  final DateTime createdAt;

  /// When this record was moved to the trash, or null when it is live.
  ///
  /// SOFT DELETE. Lives on this base class rather than on [Expense] and [Income]
  /// separately, and that is what keeps `Transaction` sealed to those two: a
  /// third "deleted" subclass would have to be persisted and deserialised, and a
  /// record that was an expense before it was deleted would come back as
  /// something else. A flag on the base changes nothing about what the record
  /// *is*, only whether the app is showing it.
  ///
  /// Null is the normal state, and it is null on every record written before
  /// this field existed — so existing data loads unchanged with no migration.
  final DateTime? deletedAt;

  /// When this record was archived, or null when it is in the live ledger.
  ///
  /// ARCHIVE, NOT DELETE. An archived row is still on disk and still in the
  /// trash-inclusive trip settlement; it is simply hidden from every live list,
  /// total, chart, search and widget. Null is the normal state, and it is null on
  /// every record written before this field existed — so existing data loads
  /// unchanged with no migration.
  ///
  /// A separate flag from [deletedAt] rather than a third "archived" subclass,
  /// for the same reason the trash flag lives on the base class: the record is
  /// still an expense or an income, and only the app's decision to show it
  /// changed.
  final DateTime? archivedAt;

  /// Where this happened, and which saved place it belongs to.
  ///
  /// ON THE BASE CLASS, and that is the whole point. These four lived on [Expense]
  /// alone, so income — which is money arriving at a place just as much as money
  /// leaving one — had no way to record where it happened. That made "log where
  /// you spent" true only for spending, and every place the money went was a
  /// place the app could not describe.
  ///
  /// MIGRATION SAFETY: unchanged on the wire. [Expense] already wrote these keys
  /// at the top level of the same map, so moving the declaration up a class
  /// hierarchy does not move a single byte of what is persisted. A record
  /// written by an older build reads back identically.
  ///
  /// `locationId` and the raw coordinates are SEPARATE on purpose. The
  /// coordinates are the fact — where the phone was — and they are captured
  /// every single time. The `locationId` is a name the user gave to a spot, and
  /// it stays null until they choose one. Collapsing the two would mean either
  /// losing every unsaved location or inventing a place the user never named.
  final String? locationId;

  /// Free text naming where this money was going, for a TRAVEL expense.
  ///
  /// SEPARATE FROM [locationId] ON PURPOSE. The location id points at a place
  /// the user saved and can be drawn on a map; this is just the words on the
  /// receipt. Conflating them would force a destination to become a saved place
  /// before a taxi fare could be recorded, and the taxi fare is exactly the
  /// thing someone wants to write down while standing at the rank.
  ///
  /// It is what makes "what did getting to Riverside cost" answerable: the travel
  /// expenses carrying this label add up to a trip's total, which a category
  /// total alone cannot tell you.
  ///
  /// Null for everything that is not travel, and on every row written before
  /// this field existed.
  final String? destinationLabel;

  final double? latitude;
  final double? longitude;

  /// When the fix behind [latitude]/[longitude] was taken.
  ///
  /// Distinct from [date], which is when the transaction happened and which the
  /// user may well have backdated. A transaction logged today for last Tuesday
  /// carries Tuesday's date and today's capture time, and conflating them would
  /// quietly misreport how fresh the position is.
  final DateTime? locationCapturedAt;

  /// Whether this record carries a usable position.
  bool get hasCoordinates => latitude != null && longitude != null;

  /// Whether this record has ever been placed on the map at all.
  ///
  /// Weaker than [hasCoordinates] on purpose: a record can carry a capture time
  /// with no coordinates if a fix was attempted and timed out, and "we tried" is
  /// not the same as "we know where this was".
  bool get hasLocation => hasCoordinates || locationCapturedAt != null;

  /// Whether this record is in the trash.
  bool get isDeleted => deletedAt != null;

  /// Whether this record is archived: still on disk, hidden from the ledger.
  bool get isArchived => archivedAt != null;

  Transaction({
    String? id,
    required double amount,
    int? amountInMinorUnits,
    Currency? currency,
    required this.type,
    required this.description,
    this.customCategoryName,
    this.customCategoryId,
    this.paymentMethod,
    this.displaySymbol,
    this.locationId,
    this.destinationLabel,
    this.latitude,
    this.longitude,
    this.locationCapturedAt,
    DateTime? date,
    DateTime? createdAt,
    this.deletedAt,
    this.archivedAt,
  }) : amountInMinorUnits = amountInMinorUnits ?? moneyMinorUnits(amount),
       // ignore: prefer_initializing_formals
       _currency = currency,
       id = id ?? const Uuid().v4(),
       date = date ?? DateTime.now(),
       createdAt = createdAt ?? DateTime.now();

  bool get isExpense => type == TransactionType.expense;
  bool get isIncome => type == TransactionType.income;

  /// This record, live or trashed at [when].
  ///
  /// One implementation for both directions, because the trash screen and the
  /// restore button are two calls to the same thing and two hand-written
  /// versions of it are how a restore ends up setting the flag instead of
  /// clearing it.
  Transaction withDeletedAt(DateTime? when) => switch (this) {
    Expense e => e.copyWith(deletedAt: when, clearDeletedAt: when == null),
    Income i => i.copyWith(deletedAt: when, clearDeletedAt: when == null),
  };

  /// This record, archived or live at [when].
  Transaction withArchivedAt(DateTime? when) => switch (this) {
    Expense e => e.copyWith(archivedAt: when, clearArchivedAt: when == null),
    Income i => i.copyWith(archivedAt: when, clearArchivedAt: when == null),
  };

  Transaction inCurrency(Currency currency) => switch (this) {
    Expense expense => expense.copyWith(currency: currency),
    Income income => income.copyWith(currency: currency),
  };

  /// The human-readable category this transaction is filed under.
  ///
  /// Delegates to [getCategoryName] so [Expense] and [Income] report their real
  /// category instead of the bare type name. For an expense, the custom name
  /// takes over when the category is [ExpenseCategory.other], which is the only
  /// pairing the picker ever produces.
  String get effectiveCategoryName => getCategoryName();

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'amount': amount,
      'amountMinor': amountInMinorUnits,
      if (currency != null) 'currencyCode': currency!.code,
      'type': type.toString().split('.').last,
      'description': description,
      'customCategoryName': customCategoryName,
      'customCategoryId': customCategoryId,
      'paymentMethod': paymentMethod?.name,
      'displaySymbol': displaySymbol,
      'date': date.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      // Optional keys, absent on every record written before they existed, which
      // reads back as null. Same keys [Expense] used to write itself, so a record
      // on disk is unaffected by these moving up to the base class.
      'locationId': locationId,
      'destinationLabel': destinationLabel,
      'latitude': latitude,
      'longitude': longitude,
      'locationCapturedAt': locationCapturedAt?.toIso8601String(),
      // Optional key. Absent on every record written before the field existed,
      // which reads back as null — i.e. live — so no migration is needed.
      'deletedAt': deletedAt?.toIso8601String(),
      'archivedAt': archivedAt?.toIso8601String(),
    };
  }

  /// Reads a persisted transaction back.
  ///
  /// MIGRATION SAFETY: records written before the `type` key existed have no
  /// `type` at all, and records written by any future/older writer may carry an
  /// unrecognised value. Both fall back to [TransactionType.expense], because
  /// every pre-existing record on disk is an expense. This default is the
  /// entire migration story for existing user data — do not change it.
  factory Transaction.fromJson(Map<String, dynamic> json) {
    final type = json['type'] == null
        ? TransactionType.expense
        : TransactionType.values.firstWhere(
            (t) => t.toString().split('.').last == json['type'],
            orElse: () => TransactionType.expense,
          );

    if (type == TransactionType.income) {
      return Income.fromJson(json);
    }
    return Expense.fromJson(json);
  }
}

class Expense extends Transaction {
  final ExpenseCategory category;
  final ExpenseCover? cover;
  final String? journeyId;

  /// Which trip leg this expense belongs to: the stop the leg ENDS at.
  ///
  /// Null means unassigned — a real state, not an error: an expense can be
  /// told that it was trip money without anyone pinning which stretch of the
  /// route it happened on. The expense form's leg picker lists an
  /// "Unassigned" option for exactly these.
  ///
  /// Null on every expense written before this field existed.
  final String? journeyStopId;

  /// Which participant fronted this expense, on a shared trip.
  ///
  /// It lives ON THE EXPENSE and not in a box of its own, deliberately. A
  /// separate `payments` box would outlive the expenses it points at: delete an
  /// expense and its payer record would sit there forever pointing at nothing,
  /// needing its own cleanup and its own migration story. Here the payment dies
  /// with its expense, and there is nothing to reconcile.
  ///
  /// Null on every expense written before this field existed, and null on an
  /// expense on a trip that is not shared — those are ordinary expenses and the
  /// app must not imply a payment was tracked for them.
  final String? paidByParticipantId;

  /// A detached payment made by another participant must never become
  /// personal spending simply because the trip link was removed.
  final bool detachedTripOnly;

  Expense({
    super.id,
    required super.amount,
    super.amountInMinorUnits,
    super.currency,
    required this.category,
    required super.description,
    super.locationId,
    super.destinationLabel,
    super.customCategoryName,
    super.customCategoryId,
    super.paymentMethod,
    super.displaySymbol,
    super.latitude,
    super.longitude,
    super.locationCapturedAt,
    this.journeyId,
    this.journeyStopId,
    this.paidByParticipantId,
    this.detachedTripOnly = false,
    this.cover,
    super.date,
    super.createdAt,
    super.deletedAt,
    super.archivedAt,
  }) : super(type: TransactionType.expense);

  String getCategoryName() {
    if (category != ExpenseCategory.other) {
      return CategoryRegistry.metaFor(category).name;
    }
    // THE ID FIRST, then the name/alias path, then the snapshot.
    //
    // The id is stable across a rename, so a row written before the rename and a
    // row written after it both read the same category. The name path also
    // follows aliases and covers every row that has not been through the
    // one-time id migration yet. The snapshot is the only honest answer for a
    // category that has since been DELETED.
    final byId = customCategoryId == null
        ? null
        : CategoryRegistry.customById(customCategoryId!);
    if (byId != null) return byId.name;

    return CategoryRegistry.customByName(customCategoryName)?.name ??
        customCategoryName ??
        'Other';
  }

  CategoryMeta get categoryMeta => CategoryRegistry.metaFor(
    category,
    customName: customCategoryName,
    customId: customCategoryId,
  );

  @override
  Map<String, dynamic> toJson() {
    final json = super.toJson();
    json['category'] = category.toString().split('.').last;
    json['journeyId'] = journeyId;
    // Optional: absent on every expense written before the field existed.
    json['journeyStopId'] = journeyStopId;
    json['paidByParticipantId'] = paidByParticipantId;
    if (cover != null) json['planCover'] = cover!.toJson();
    if (detachedTripOnly) json['detachedTripOnly'] = true;
    return json;
  }

  factory Expense.fromJson(Map<String, dynamic> json) {
    return Expense(
      id: json['id'],
      amount: 0,
      amountInMinorUnits: readTransactionMinorUnits(json),
      currency: CurrencyX.fromCode(json['currencyCode'] as String?),
      category: ExpenseCategory.values.firstWhere(
        (e) => e.toString().split('.').last == json['category'],
        orElse: () => ExpenseCategory.other,
      ),
      description: json['description'],
      locationId: json['locationId'],
      destinationLabel: json['destinationLabel'],
      customCategoryName: json['customCategoryName'],
      customCategoryId: json['customCategoryId']?.toString(),
      paymentMethod: PaymentMethodX.fromName(json['paymentMethod'] as String?),
      displaySymbol: json['displaySymbol'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      locationCapturedAt: json['locationCapturedAt'] == null
          ? null
          : DateTime.tryParse(json['locationCapturedAt']),
      journeyId: json['journeyId'],
      journeyStopId: json['journeyStopId']?.toString(),
      // Not validated against the journey's participant list here, and that is
      // the point: an expense whose payer id resolves to nobody — imported
      // before the participants merged, or a participant since deleted — has to
      // load and display. Validating would turn a recoverable display name into
      // a thrown error on the way past real user data.
      paidByParticipantId: json['paidByParticipantId']?.toString(),
      cover: json['planCover'] == null
          ? null
          : ExpenseCover.fromJson(
              json['planCover'],
              readTransactionMinorUnits(json),
            ),
      detachedTripOnly: json['detachedTripOnly'] == true,
      date: DateTime.parse(json['date']),
      createdAt: _parseCreatedAt(json['createdAt']),
      deletedAt: _parseDeletedAt(json['deletedAt']),
      archivedAt: _parseArchivedAt(json['archivedAt']),
    );
  }

  Expense copyWith({
    double? amount,
    Currency? currency,
    ExpenseCategory? category,
    String? description,
    String? locationId,
    String? destinationLabel,
    String? customCategoryName,
    String? customCategoryId,
    PaymentMethod? paymentMethod,
    String? displaySymbol,
    double? latitude,
    double? longitude,
    DateTime? locationCapturedAt,
    String? journeyId,
    String? journeyStopId,
    String? paidByParticipantId,
    DateTime? date,
    DateTime? createdAt,
    DateTime? deletedAt,
    DateTime? archivedAt,
    bool clearLocation = false,
    bool clearCoordinates = false,
    bool clearJourney = false,
    bool clearJourneyStop = false,
    bool clearPaidByParticipant = false,
    bool? detachedTripOnly,
    ExpenseCover? cover,
    bool clearCover = false,
    bool clearCustomCategory = false,
    bool clearCustomCategoryId = false,
    bool clearDisplaySymbol = false,
    bool clearDeletedAt = false,
    bool clearArchivedAt = false,
  }) {
    return Expense(
      id: id,
      amount: amount ?? this.amount,
      amountInMinorUnits: amount == null ? amountInMinorUnits : null,
      currency: currency ?? _currency,
      category: category ?? this.category,
      description: description ?? this.description,
      locationId: clearLocation ? null : (locationId ?? this.locationId),
      destinationLabel: destinationLabel ?? this.destinationLabel,
      customCategoryName: clearCustomCategory
          ? null
          : (customCategoryName ?? this.customCategoryName),
      customCategoryId: (clearCustomCategory || clearCustomCategoryId)
          ? customCategoryId
          : (customCategoryId ?? this.customCategoryId),
      paymentMethod: paymentMethod ?? this.paymentMethod,
      displaySymbol: clearDisplaySymbol
          ? null
          : (displaySymbol ?? this.displaySymbol),
      latitude: clearCoordinates ? null : (latitude ?? this.latitude),
      longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      locationCapturedAt: clearCoordinates
          ? null
          : (locationCapturedAt ?? this.locationCapturedAt),
      journeyId: clearJourney ? null : (journeyId ?? this.journeyId),
      journeyStopId: clearJourneyStop
          ? null
          : (journeyStopId ?? this.journeyStopId),
      cover: clearCover
          ? null
          : cover ??
                (amount != null && amount != this.amount ? null : this.cover),
      detachedTripOnly: detachedTripOnly ?? this.detachedTripOnly,
      paidByParticipantId: clearPaidByParticipant
          ? null
          : (paidByParticipantId ?? this.paidByParticipantId),
      date: date ?? this.date,
      createdAt: createdAt ?? this.createdAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      archivedAt: clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
    );
  }
}

class Income extends Transaction {
  final String category;
  final IncomePurpose purpose;

  // Older savings receipts reserved the entire income. A partial allocation
  // lives on its receipt so edits, archive and restore are a single write.
  final int? savedMinor;
  int get savingsAmount =>
      purpose == IncomePurpose.savings ? savedMinor ?? amountInMinorUnits : 0;

  Income({
    super.id,
    required super.amount,
    super.amountInMinorUnits,
    super.currency,
    required this.category,
    this.purpose = IncomePurpose.later,
    this.savedMinor,
    required super.description,
    super.customCategoryName,
    super.customCategoryId,
    super.paymentMethod,
    super.displaySymbol,
    super.locationId,
    super.destinationLabel,
    super.latitude,
    super.longitude,
    super.locationCapturedAt,
    super.date,
    super.createdAt,
    super.deletedAt,
    super.archivedAt,
  }) : super(type: TransactionType.income) {
    if (savedMinor case final n?) {
      if (purpose != IncomePurpose.savings ||
          n <= 0 ||
          n > amountInMinorUnits) {
        throw const FormatException('Savings must fit within the income.');
      }
    }
  }

  CategoryMeta get categoryMeta {
    final byId = customCategoryId == null
        ? null
        : CategoryRegistry.customById(customCategoryId!);
    if (byId != null) return CategoryRegistry.metaForCustom(byId);
    return CategoryRegistry.metaForIncome(category);
  }

  @override
  Map<String, dynamic> toJson() {
    final json = super.toJson();
    json['category'] = category;
    if (purpose != IncomePurpose.later) json['purpose'] = purpose.name;
    if (savedMinor != null) json['savedMinor'] = savedMinor;
    return json;
  }

  factory Income.fromJson(Map<String, dynamic> json) {
    return Income(
      id: json['id'],
      amount: 0,
      amountInMinorUnits: readTransactionMinorUnits(json),
      currency: CurrencyX.fromCode(json['currencyCode'] as String?),
      category: json['category'],
      savedMinor: json['savedMinor'] as int?,
      purpose: json['purpose'] == null
          ? IncomePurpose.later
          : IncomePurpose.values.byName(json['purpose']),
      description: json['description'],
      customCategoryName: json['customCategoryName'],
      customCategoryId: json['customCategoryId']?.toString(),
      paymentMethod: PaymentMethodX.fromName(json['paymentMethod'] as String?),
      displaySymbol: json['displaySymbol'] as String?,
      locationId: json['locationId'],
      destinationLabel: json['destinationLabel'],
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      locationCapturedAt: json['locationCapturedAt'] == null
          ? null
          : DateTime.tryParse(json['locationCapturedAt']),
      date: DateTime.parse(json['date']),
      createdAt: _parseCreatedAt(json['createdAt']),
      deletedAt: _parseDeletedAt(json['deletedAt']),
      archivedAt: _parseArchivedAt(json['archivedAt']),
    );
  }

  Income copyWith({
    double? amount,
    Currency? currency,
    String? category,
    IncomePurpose? purpose,
    int? savedMinor,
    String? description,
    String? customCategoryName,
    String? customCategoryId,
    PaymentMethod? paymentMethod,
    String? displaySymbol,
    String? locationId,
    double? latitude,
    double? longitude,
    DateTime? locationCapturedAt,
    DateTime? date,
    DateTime? createdAt,
    DateTime? deletedAt,
    DateTime? archivedAt,
    bool clearLocation = false,
    bool clearCoordinates = false,
    bool clearCustomCategory = false,
    bool clearDisplaySymbol = false,
    bool clearDeletedAt = false,
    bool clearArchivedAt = false,
  }) {
    return Income(
      id: id,
      amount: amount ?? this.amount,
      amountInMinorUnits: amount == null ? amountInMinorUnits : null,
      currency: currency ?? _currency,
      category: category ?? this.category,
      purpose: purpose ?? this.purpose,
      savedMinor: (purpose ?? this.purpose) == IncomePurpose.savings
          ? savedMinor ?? this.savedMinor
          : null,
      description: description ?? this.description,
      customCategoryName: clearCustomCategory
          ? null
          : (customCategoryName ?? this.customCategoryName),
      customCategoryId: clearCustomCategory
          ? null
          : (customCategoryId ?? this.customCategoryId),
      paymentMethod: paymentMethod ?? this.paymentMethod,
      displaySymbol: clearDisplaySymbol
          ? null
          : (displaySymbol ?? this.displaySymbol),
      locationId: clearLocation ? null : (locationId ?? this.locationId),
      latitude: clearCoordinates ? null : (latitude ?? this.latitude),
      longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      locationCapturedAt: clearCoordinates
          ? null
          : (locationCapturedAt ?? this.locationCapturedAt),
      date: date ?? this.date,
      createdAt: createdAt ?? this.createdAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      archivedAt: clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
    );
  }
}

int readTransactionMinorUnits(Map<dynamic, dynamic> json) {
  final minor = json['amountMinor'];
  if (minor == null) return moneyMinorUnits(json['amount'] as num);
  if (minor is! int || minor.abs() > maxMoneyMinorUnits) {
    throw const FormatException('Invalid transaction amountMinor');
  }
  return minor;
}

Iterable<Transaction> transactionsInCurrency(
  Iterable<Transaction> rows,
  Currency currency,
) => rows.where((row) => row.currencyOr(currency) == currency);

double sumTransactionAmounts(
  Iterable<Transaction> rows,
  Currency currency, {
  bool signed = false,
}) {
  var units = 0;
  for (final row in transactionsInCurrency(rows, currency)) {
    units += signed && row.isExpense
        ? -row.amountInMinorUnits
        : row.amountInMinorUnits;
  }
  return currency.fromMinorUnits(units);
}

Map<Currency, double> transactionAmountsByCurrency(
  Iterable<Transaction> rows,
  Currency fallback, {
  bool signed = false,
}) {
  final amounts = <Currency, int>{};
  for (final row in rows) {
    final currency = row.currencyOr(fallback);
    final units = signed && row.isExpense
        ? -row.amountInMinorUnits
        : row.amountInMinorUnits;
    amounts[currency] = (amounts[currency] ?? 0) + units;
  }
  return amounts.map(
    (currency, units) => MapEntry(currency, currency.fromMinorUnits(units)),
  );
}

/// `deletedAt` was absent from every record written before the trash existed.
///
/// Returns null in that case, which is exactly right: null means live, so those
/// records load as ordinary transactions with no migration. An unparseable value
/// also resolves to null rather than throwing — a corrupt date on a flag must
/// never make a real user's spending fail to load.
DateTime? _parseDeletedAt(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

/// `archivedAt` was absent from every record written before archiving existed.
///
/// Null in that case means live, so those records load unchanged. An
/// unparseable value also resolves to null rather than throwing: a corrupt flag
/// must never make a real user's spending fail to load.
DateTime? _parseArchivedAt(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

/// `createdAt` was absent from records written before the field existed.
/// Returns null in that case so the constructor stamps a fresh value.
DateTime? _parseCreatedAt(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

extension TransactionExtensions on Transaction {
  CategoryMeta get categoryMeta {
    if (this is Expense) {
      return (this as Expense).categoryMeta;
    }
    return CategoryRegistry.metaForIncome((this as Income).category);
  }

  String? get journeyId {
    if (this is Expense) {
      return (this as Expense).journeyId;
    }
    return null;
  }

  /// Which trip leg this belongs to (the stop the leg ends at) — expenses
  /// only; income has no journey.
  String? get journeyStopId {
    if (this is Expense) {
      return (this as Expense).journeyStopId;
    }
    return null;
  }

  /// Which participant paid, for a shared trip. Null for income and for any
  /// expense saved before the field existed.
  String? get paidByParticipantId {
    if (this is Expense) {
      return (this as Expense).paidByParticipantId;
    }
    return null;
  }

  // `locationId`, `latitude`, `longitude`, `locationCapturedAt` and
  // `hasCoordinates` are NOT here any more: they moved onto [Transaction] itself
  // so income carries them too, which means these accessors used to exist only to
  // return null for half the records in the app. Anything reading a position off a
  // `Transaction` now gets the real value for both directions.

  /// The display label for this transaction's category.
  ///
  /// Resolves from the concrete subtype. [Expense] has an instance method of
  /// this name, which wins over this extension; [Income] is handled here.
  /// Deliberately does not read [effectiveCategoryName] — that delegates here,
  /// and going back the other way would recurse.
  String getCategoryName() {
    if (this is Expense) {
      return (this as Expense).getCategoryName();
    }
    final income = this as Income;
    // The id first, then the id-shaped `category` field (a custom income
    // category is stored AS its id), then a name/alias lookup, then the
    // snapshot. Same order and the same reason as [Expense.getCategoryName].
    final byCustomId = income.customCategoryId == null
        ? null
        : CategoryRegistry.customById(income.customCategoryId!);
    if (byCustomId != null) return byCustomId.name;
    final byCategoryId = CategoryRegistry.customById(income.category);
    if (byCategoryId != null) return byCategoryId.name;
    if (income.customCategoryName != null) {
      return CategoryRegistry.customByName(income.customCategoryName)?.name ??
          income.customCategoryName!;
    }
    return CategoryRegistry.metaForIncome(income.category).name;
  }

  ExpenseCategory? get expenseCategory {
    if (this is Expense) {
      return (this as Expense).category;
    }
    return null;
  }
}

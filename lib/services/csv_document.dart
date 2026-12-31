import 'dart:convert';

import 'package:intl/intl.dart';

import 'package:daily_companion/models/index.dart';

/// THE CSV format, defined once, in one place.
///
/// Export writes it and import reads it, both through this class. That is the
/// only way a round trip can hold: two hand-written versions of a CSV format
/// drift the first time somebody adds a column, and the drift is invisible until
/// someone exports on one phone and imports on another.
///
/// **The documented format, and the only one.**
/// `date,description,amount,category,type,time,payment,place,latitude,longitude,journey_id,journey_stop_id,currency`
/// — fixed column order, `yyyy-MM-dd` dates, amounts as plain decimals, the
/// category as the human name the UI shows, `type` as `Expense` or `Income`,
/// `time` as local `HH:mm:ss`, `payment` as `cash`/`online`/empty, `place` as
/// the saved place's name, and coordinates as signed decimals.
///
/// THE FIRST FIVE COLUMNS NEVER MOVE. Files written before the extended columns
/// existed are exactly those five, and they stay importable with defaults: no
/// time (midnight), no payment, no place, no journey.
///
/// A header row is mapped by NAME so the optional columns can be absent or in a
/// different order, but the names themselves are this list's (plus the obvious
/// synonyms `note`, `lat`/`lng`). Deliberately NOT supported: bank-statement
/// layouts, arbitrary column names, and PDF. A row
/// whose shape is not this one is reported as unrecognised and skipped — never
/// guessed at.
class CsvDocument {
  CsvDocument._();

  static const String header =
      'date,description,amount,category,type,time,payment,place,'
      'latitude,longitude,journey_id,journey_stop_id,currency';

  /// The columns every row must carry, in their historical order.
  static const int columnCount = 5;

  /// The columns the current exporter writes, required five included.
  static const int fullColumnCount = 13;

  /// Names used to map a header row onto the data columns.
  static const List<String> requiredColumns = [
    'date',
    'description',
    'amount',
    'category',
    'type',
  ];

  static const List<String> optionalColumns = [
    'time',
    'payment',
    'place',
    'latitude',
    'longitude',
    'journey_id',
    'journey_stop_id',
    'currency',
  ];

  /// Encodes one transaction as a CSV row.
  ///
  /// Every field is quoted, including the numeric ones. A quoted number is valid
  /// CSV and every spreadsheet reads it, and it removes the whole class of bug
  /// where a description containing a comma silently shifts every later column.
  ///
  /// [placeName] is the saved place's name for [Transaction.locationId], passed
  /// by the caller because the exporter does not own saved places. The
  /// coordinates are written whenever they exist, saved place or not, so a
  /// transaction that was never attached to a named place keeps its position.
  static String encodeRow(
    Transaction t, {
    Currency? fallbackCurrency,
    String? placeName,
  }) {
    final units = t.amountInMinorUnits.abs();
    final sign = t.amountInMinorUnits < 0 ? '-' : '';
    final fraction = (units % 100).toString().padLeft(2, '0');
    final amount = '$sign${units ~/ 100}.$fraction';
    return [
      _quote(DateFormat('yyyy-MM-dd').format(t.date)),
      _quote(t.description),
      _quote(amount),
      _quote(t.effectiveCategoryName),
      _quote(t.type.toString().split('.').last),
      _quote(DateFormat('HH:mm:ss').format(t.date)),
      _quote(t.paymentMethod?.name ?? ''),
      _quote(placeName ?? ''),
      _quote(t.latitude?.toString() ?? ''),
      _quote(t.longitude?.toString() ?? ''),
      _quote(t.journeyId ?? ''),
      _quote(t.journeyStopId ?? ''),
      _quote((t.currency ?? fallbackCurrency)?.code ?? ''),
    ].join(',');
  }

  static String transactionKey({
    required DateTime date,
    required int amountMinor,
    required String category,
    required String description,
    required PaymentMethod? paymentMethod,
    required TransactionType type,
    required Currency currency,
  }) {
    final minute = DateFormat('yyyy-MM-ddTHH:mm').format(date);
    final note = description.trim().toLowerCase();
    return jsonEncode([
      minute,
      amountMinor,
      category.trim().toLowerCase(),
      note.isEmpty ? 'imported' : note,
      paymentMethod?.name,
      type.name,
      currency.code,
    ]);
  }

  static String _quote(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// Splits CSV text into rows, honouring quotes.
  ///
  /// A hand-rolled split on `,` is the classic wrong answer: `"Lunch, with
  /// Raj"` becomes two columns and every field after it shifts, which the parser
  /// then reports as a corrupt amount rather than as the quoting mistake it is.
  static List<List<String>> parse(String text) {
    final rows = <List<String>>[];
    var field = StringBuffer();
    var row = <String>[];
    var inQuotes = false;

    for (var i = 0; i < text.length; i++) {
      final char = text[i];

      if (inQuotes) {
        if (char == '"') {
          // A doubled quote inside a quoted field is a literal quote.
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(char);
        }
        continue;
      }

      switch (char) {
        case '"':
          inQuotes = true;
        case ',':
          row.add(field.toString());
          field = StringBuffer();
        case '\n':
          row.add(field.toString());
          field = StringBuffer();
          rows.add(row);
          row = <String>[];
        case '\r':
          // Swallowed. A CRLF file would otherwise leave a stray \r on the last
          // field of every row, and "food\r" is not a category the registry has.
          break;
        default:
          field.write(char);
      }
    }

    // Whatever is left is the last row. A file with no trailing newline is
    // normal, and dropping its final row would silently lose a record.
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }

    return rows.where((r) => r.any((cell) => cell.trim().isNotEmpty)).toList();
  }
}

/// A parsed row, or the reason it could not be.
class ParsedCsvRow {
  const ParsedCsvRow._({
    required this.lineNumber,
    required this.date,
    required this.description,
    required this.amount,
    required this.categoryName,
    required this.isExpense,
    this.paymentMethod,
    this.currency,
    this.placeName,
    this.latitude,
    this.longitude,
    this.journeyId,
    this.journeyStopId,
    this.failure,
    this.raw,
  });

  /// A row that parsed cleanly.
  ///
  /// The extended fields default to the old five-column file's meaning: no
  /// payment method, no saved place, no coordinates, no journey. A row missing
  /// them is not a damaged row, it is the file this app exported before the
  /// columns existed.
  factory ParsedCsvRow.valid({
    required int lineNumber,
    required DateTime date,
    required String description,
    required double amount,
    required String categoryName,
    required bool isExpense,
    PaymentMethod? paymentMethod,
    Currency? currency,
    String? placeName,
    double? latitude,
    double? longitude,
    String? journeyId,
    String? journeyStopId,
  }) {
    return ParsedCsvRow._(
      lineNumber: lineNumber,
      date: date,
      description: description,
      amount: amount,
      categoryName: categoryName,
      isExpense: isExpense,
      paymentMethod: paymentMethod,
      currency: currency,
      placeName: placeName,
      latitude: latitude,
      longitude: longitude,
      journeyId: journeyId,
      journeyStopId: journeyStopId,
    );
  }

  /// A row that could not be read, with the reason. Shown in the preview, never
  /// swallowed: a file that silently loses four of its twenty rows is worse than
  /// one that refuses and says why.
  factory ParsedCsvRow.rejected({
    required int lineNumber,
    required String reason,
    required String raw,
  }) {
    return ParsedCsvRow._(
      lineNumber: lineNumber,
      date: null,
      description: null,
      amount: null,
      categoryName: null,
      isExpense: null,
      failure: reason,
      raw: raw,
    );
  }

  final int lineNumber;
  final DateTime? date;
  final String? description;
  final double? amount;
  final String? categoryName;
  final bool? isExpense;

  /// `cash`/`online`, or null when the file has no payment column (or the cell
  /// is empty). Null is a real state — every old row and every row whose method
  /// was never recorded — and must not be guessed into `cash`.
  final PaymentMethod? paymentMethod;
  final Currency? currency;

  /// The saved place's NAME, exported for a human to read. Import resolves it
  /// case-insensitively; an unmatched name still shows via coordinates.
  final String? placeName;
  final double? latitude;
  final double? longitude;

  /// Trip membership, when the export carried it. Both stay null for ordinary
  /// rows and for old five-column files.
  final String? journeyId;
  final String? journeyStopId;

  /// Null when the row parsed.
  final String? failure;

  /// The original line, so the preview can show what was actually rejected.
  final String? raw;

  bool get isValid => failure == null;

  /// This row as a transaction, or null when it was rejected.
  ///
  /// The category goes through [CategoryRegistry.metaFor], so a custom or
  /// suggested name keeps its own metadata and an unknown one falls back to
  /// `other` — the same path the add sheet takes. Never a new enum value: a
  /// transaction stores its category by name, so importing one would not
  /// invalidate a single stored record.
  Transaction? toTransaction({
    Map<String, Location>? placeLookup,
    Currency? fallbackCurrency,
  }) {
    if (!isValid) return null;

    // A saved place is resolved by NAME, case-insensitively, against the lookup
    // the planner was handed. No match is not an error: the coordinates below
    // still put the row on the map, and no saved place is invented.
    final trimmedPlace = placeName?.trim();
    final matchedPlace = trimmedPlace == null || trimmedPlace.isEmpty
        ? null
        : placeLookup?[trimmedPlace.toLowerCase()];

    if (isExpense!) {
      final meta = _resolveCategory(categoryName!);
      final customId = meta.isCustomName
          ? CategoryRegistry.customByName(meta.displayName)?.id
          : null;
      return Expense(
        amount: amount!,
        category: meta.isCustomName ? ExpenseCategory.other : meta.enumValue,
        customCategoryName: meta.isCustomName ? meta.displayName : null,
        customCategoryId: customId,
        description: description!.trim().isEmpty ? 'Imported' : description!,
        paymentMethod: paymentMethod,
        currency: currency ?? fallbackCurrency,
        locationId: matchedPlace?.id,
        latitude: latitude,
        longitude: longitude,
        journeyId: journeyId,
        journeyStopId: journeyStopId,
        date: date,
      );
    }
    final income = _resolveIncomeCategory(categoryName!);
    return Income(
      amount: amount!,
      category: income.id,
      customCategoryName: income.customName,
      customCategoryId: income.customId,
      description: description!.trim().isEmpty ? 'Imported' : description!,
      paymentMethod: paymentMethod,
      currency: currency ?? fallbackCurrency,
      locationId: matchedPlace?.id,
      latitude: latitude,
      longitude: longitude,
      date: date,
    );
  }

  String get dedupeKey => dedupeKeyFor(Currency.rs);

  /// The identity of a row used by both CSV preview and import.
  String dedupeKeyFor(Currency fallback) {
    if (!isValid) return '';
    final name = categoryName ?? '';
    final category = isExpense!
        ? _resolveCategory(name).displayName
        : _incomeCategoryName(name);
    return CsvDocument.transactionKey(
      date: date!,
      amountMinor: moneyMinorUnits(amount!),
      category: category,
      description: description!,
      paymentMethod: paymentMethod,
      type: isExpense! ? TransactionType.expense : TransactionType.income,
      currency: currency ?? fallback,
    );
  }

  static String _incomeCategoryName(String name) {
    final resolved = _resolveIncomeCategory(name);
    final custom = resolved.customId == null
        ? null
        : CategoryRegistry.customById(resolved.customId!);
    return custom?.name ??
        resolved.customName ??
        CategoryRegistry.metaForIncome(resolved.id).name;
  }

  /// Maps a human income category label back to the id an [Income] stores.
  ///
  /// The export writes the NAME the UI shows, while an income row stores the
  /// meta id (`salary`) or a custom id (`custom:...`). Importing the name
  /// verbatim made "Salary" resolve to Other on the very next read, so the
  /// lookup is the reverse of `getCategoryName`. An unrecognised name keeps
  /// itself as a custom snapshot, which is the only honest answer.
  static _ResolvedIncome _resolveIncomeCategory(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return const _ResolvedIncome('other');

    final lower = trimmed.toLowerCase();
    for (final meta in CategoryRegistry.incomeCategories()) {
      if (meta.id.toLowerCase() == lower || meta.name.toLowerCase() == lower) {
        return _ResolvedIncome(meta.id);
      }
    }

    final custom = CategoryRegistry.customByName(trimmed);
    if (custom != null) {
      return _ResolvedIncome(custom.id, customId: custom.id);
    }
    // Known to a previous export by its display name but not (yet) registered as
    // a custom category: keep the label so it is not silently relabelled Other.
    // No id to attach — the lookup above already returned if one existed.
    return _ResolvedIncome('other', customName: trimmed);
  }

  static _ResolvedCategory _resolveCategory(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return const _ResolvedCategory(
        ExpenseCategory.other,
        'Other',
        isCustomName: false,
      );
    }
    for (final category in ExpenseCategory.values) {
      if (CategoryRegistry.metaFor(category).name.toLowerCase() ==
          trimmed.toLowerCase()) {
        return _ResolvedCategory(category, trimmed, isCustomName: false);
      }
    }
    return _ResolvedCategory(
      ExpenseCategory.other,
      trimmed,
      isCustomName: true,
    );
  }
}

class _ResolvedCategory {
  const _ResolvedCategory(
    this.enumValue,
    this.displayName, {
    required this.isCustomName,
  });

  final ExpenseCategory enumValue;
  final String displayName;
  final bool isCustomName;
}

class _ResolvedIncome {
  const _ResolvedIncome(this.id, {this.customName, this.customId});

  final String id;
  final String? customName;
  final String? customId;
}

/// Parses whole CSV text into rows.
///
/// Separate from [CsvDocument] because parsing needs a line number and a reason,
/// and those are per-file concerns rather than per-format ones.
class CsvParser {
  const CsvParser._();

  /// Column positions used when the file has no header: the historical order.
  ///
  /// The first five are the only ones an old file has; the rest are simply
  /// absent from the row and read as empty.
  static const Map<String, int> _positionalColumns = {
    'date': 0,
    'description': 1,
    'amount': 2,
    'category': 3,
    'type': 4,
    'time': 5,
    'payment': 6,
    'place': 7,
    'latitude': 8,
    'longitude': 9,
    'journey_id': 10,
    'journey_stop_id': 11,
    'currency': 12,
  };

  static List<ParsedCsvRow> parse(String text) {
    final rows = CsvDocument.parse(text);
    if (rows.isEmpty) return const [];

    // The first row is the header when it looks like one. Not assumed: a file
    // with no header is a plausible thing to be handed, and dropping its first
    // transaction because it happened to start with the word "date" would be a
    // silent data loss.
    //
    // WITH a header the columns are mapped BY NAME, which is what lets an old
    // five-column file and a current twelve-column file share one parser. With
    // no header the columns are read positionally in the historical order.
    final header = _headerIndex(rows.first);
    final hasHeader = header != null;
    final columns = header ?? _positionalColumns;

    final result = <ParsedCsvRow>[];
    for (var i = 0; i < rows.length; i++) {
      if (i == 0 && hasHeader) continue;
      final lineNumber = i + 1;
      final cells = rows[i];

      // Every row must carry the five required columns, header or not. Under a
      // header the columns are mapped by name, so a 4-cell row left `type` (and
      // anything else positioned past the end) reading as empty and imported as
      // an Expense by default — a silent mislabel. A 5-cell row under a
      // 12-column header is still fine: the optional columns simply default.
      if (cells.length < CsvDocument.columnCount) {
        result.add(
          ParsedCsvRow.rejected(
            lineNumber: lineNumber,
            reason:
                'expected ${CsvDocument.columnCount} columns, found ${cells.length}',
            raw: cells.join(','),
          ),
        );
        continue;
      }

      String cell(String name) {
        final index = columns[name];
        if (index == null || index < 0 || index >= cells.length) return '';
        return cells[index];
      }

      final dateOnly = _parseDate(cell('date').trim());
      if (dateOnly == null) {
        result.add(
          ParsedCsvRow.rejected(
            lineNumber: lineNumber,
            reason: 'unreadable date',
            raw: cells.join(','),
          ),
        );
        continue;
      }

      // An absent time column (every old file) means midnight, which is exactly
      // when the old importer put the row and keeps its duplicate key stable.
      final time = _parseTime(cell('time'));
      if (time == null) {
        result.add(
          ParsedCsvRow.rejected(
            lineNumber: lineNumber,
            reason: 'unreadable time',
            raw: cells.join(','),
          ),
        );
        continue;
      }
      final date = DateTime(
        dateOnly.year,
        dateOnly.month,
        dateOnly.day,
        time.hour,
        time.minute,
        time.second,
      );

      // Type tolerance on the amount, deliberately matching what
      // `Transaction.fromJson` already does. A hand-edited or machine-written
      // file very often carries an integer, and `(json['amount'] as num)` proves
      // the app already accepts one. A strict `double.parse` would reject a
      // perfectly good `250` that this app's own storage reads without complaint.
      final amount = _parseAmount(cell('amount').trim());
      if (amount == null) {
        result.add(
          ParsedCsvRow.rejected(
            lineNumber: lineNumber,
            reason: 'unreadable amount',
            raw: cells.join(','),
          ),
        );
        continue;
      }

      // The raw value is kept for the error message and the lowercased one is
      // matched. Reporting the lowercased form would print "unknown type
      // \"transfer\"" when the file said "Transfer", which sends the user looking
      // for a spelling mistake that is not there.
      final typeRaw = cell('type').trim();
      final isExpense = switch (typeRaw.toLowerCase()) {
        'expense' || 'expenses' || '' => true,
        'income' => false,
        _ => null,
      };
      if (isExpense == null) {
        result.add(
          ParsedCsvRow.rejected(
            lineNumber: lineNumber,
            reason: 'unknown type "$typeRaw"',
            raw: cells.join(','),
          ),
        );
        continue;
      }

      // An unknown payment value reads as "not recorded" rather than rejecting
      // the row: the method is one field, and losing the whole transaction over
      // it would be a worse trade than leaving it unspecified.
      final payment = switch (cell('payment').trim().toLowerCase()) {
        'cash' => PaymentMethod.cash,
        'online' => PaymentMethod.online,
        _ => null,
      };

      final rawCurrency = cell('currency').trim();
      final currency = CurrencyX.fromCode(rawCurrency);
      if (rawCurrency.isNotEmpty && currency == null) {
        result.add(
          ParsedCsvRow.rejected(
            lineNumber: lineNumber,
            reason: 'unsupported currency "$rawCurrency"',
            raw: cells.join(','),
          ),
        );
        continue;
      }

      final place = cell('place').trim();
      final journeyId = cell('journey_id').trim();
      final journeyStopId = cell('journey_stop_id').trim();

      result.add(
        ParsedCsvRow.valid(
          lineNumber: lineNumber,
          date: date,
          description: cell('description'),
          amount: amount,
          categoryName: cell('category'),
          isExpense: isExpense,
          paymentMethod: payment,
          currency: currency,
          placeName: place.isEmpty ? null : place,
          latitude: _parseCoordinate(cell('latitude')),
          longitude: _parseCoordinate(cell('longitude')),
          journeyId: journeyId.isEmpty ? null : journeyId,
          journeyStopId: journeyStopId.isEmpty ? null : journeyStopId,
        ),
      );
    }
    return result;
  }

  /// Maps a header row onto column names, or null when the row is not a header.
  ///
  /// Only the first cell decides "is this a header", because the exporter writes
  /// `"date","description",...` and a strict twelve-way comparison would stop
  /// matching the moment quoting, a BOM or an extra spreadsheet column changed.
  /// Once it is a header, the KNOWN names are mapped by position and anything
  /// unrecognised is ignored rather than shifting a column.
  static Map<String, int>? _headerIndex(List<String> first) {
    if (first.isEmpty) return null;
    final normalized = [
      for (final cell in first)
        cell.replaceAll('\uFEFF', '').trim().toLowerCase(),
    ];
    if (normalized.first != 'date' && normalized.first != 'transaction date') {
      return null;
    }

    final map = <String, int>{};
    for (var i = 0; i < normalized.length; i++) {
      final name = _canonicalColumn(normalized[i]);
      if (name != null) map.putIfAbsent(name, () => i);
    }
    return map;
  }

  static String? _canonicalColumn(String header) => switch (header) {
    'date' || 'transaction date' => 'date',
    'description' || 'note' => 'description',
    'amount' => 'amount',
    'category' => 'category',
    'type' => 'type',
    'time' => 'time',
    'payment' || 'payment_method' || 'payment method' => 'payment',
    'place' => 'place',
    'latitude' || 'lat' => 'latitude',
    'longitude' || 'lng' || 'lon' => 'longitude',
    'journey_id' || 'journey id' => 'journey_id',
    'journey_stop_id' ||
    'journey stop id' ||
    'journey_stop' => 'journey_stop_id',
    'currency' || 'currency_code' || 'currency code' => 'currency',
    _ => null,
  };

  /// Reads a date written as `yyyy-MM-dd`.
  ///
  /// Returns midnight local; the clock time comes from the separate `time`
  /// column. An unparseable date is null rather than a throw: a bad date is a
  /// bad ROW, and one bad row must not abandon the file.
  static DateTime? _parseDate(String raw) {
    if (raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Reads a local clock time as `HH:mm[:ss]` or a 12-hour `h:mm[:ss] AM/PM`.
  ///
  /// An empty cell is midnight, which is the old five-column file's default. A
  /// non-empty unreadable value is null and rejects the row, the same rule the
  /// date and amount follow. The 12-hour form exists because a spreadsheet
  /// formats a time that way by default: "6:45 PM" is the same instant as
  /// "18:45", and export still writes 24-hour `HH:mm:ss`, so a round trip holds.
  static ({int hour, int minute, int second})? _parseTime(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (hour: 0, minute: 0, second: 0);
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([ap]m)?$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;
    var hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    final second = int.parse(match.group(3) ?? '0');
    final meridiem = match.group(4)?.toLowerCase();
    if (meridiem != null) {
      // A 12-hour clock only has 1..12; `18:00 PM` is not a time, it is a
      // mislabelled 24-hour value and guessing would move it six hours.
      if (hour < 1 || hour > 12) return null;
      hour %= 12;
      if (meridiem == 'pm') hour += 12;
    }
    if (hour > 23 || minute > 59 || second > 59) return null;
    return (hour: hour, minute: minute, second: second);
  }

  /// Reads a signed decimal coordinate, or null when the cell is empty or bad.
  ///
  /// A bad coordinate does not reject the row: a transaction with a broken
  /// position is still a transaction, and the preview should let the user import
  /// the money even if the pin cannot be restored. `hasCoordinates` already
  /// requires BOTH values, so half a pair simply reads as unplaced.
  static double? _parseCoordinate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  /// Reads an amount.
  ///
  /// Tolerates an integer, which is what a spreadsheet produces for a whole
  /// number and what `Transaction.fromJson` already tolerates in JSON. Rejects a
  /// currency symbol, which no exporter here ever writes and which would be
  /// ambiguous about the decimal separator anyway.
  static double? _parseAmount(String raw) {
    if (raw.isEmpty) return null;
    final cleaned = raw.replaceAll(',', '').trim();
    final parsed = double.tryParse(cleaned);
    if (parsed == null || !parsed.isFinite) return null;
    if (parsed < 0) return null;
    try {
      return moneyMinorUnits(parsed) / 100;
    } on FormatException {
      return null;
    }
  }
}

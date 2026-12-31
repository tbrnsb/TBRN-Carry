import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/index.dart';
import '../models/review.dart';
import '../utils/format.dart';
import '../utils/number_style.dart';

enum ReviewPdfSection {
  summary('Financial summary'),
  diagram('Money diagram'),
  comparison('Category comparison'),
  allocations('Money plan'),
  savings('Savings'),
  travel('Journeys'),
  ledger('Transaction ledger');

  const ReviewPdfSection(this.label);
  final String label;
}

class ReviewPdfOptions {
  const ReviewPdfOptions({
    this.sections = const {
      ReviewPdfSection.summary,
      ReviewPdfSection.diagram,
      ReviewPdfSection.comparison,
      ReviewPdfSection.allocations,
      ReviewPdfSection.savings,
      ReviewPdfSection.travel,
    },
    this.includeLocations = false,
    this.includeNotes = false,
    this.receipt = true,
  });

  final Set<ReviewPdfSection> sections;
  final bool includeLocations, includeNotes, receipt;
}

class ReviewPdf {
  ReviewPdf._();

  static String filename(MoneyReview review) {
    final day = review.period.window.start.toIso8601String().split('T').first;
    return 'tbrn-${review.period.span.name}-$day-${review.currency.code}.pdf';
  }

  static Future<Uint8List> build(
    MoneyReview review, {
    ReviewPdfOptions options = const ReviewPdfOptions(),
    String note = '',
    Map<String, String> locationNames = const {},
  }) async {
    final report = _ReportDocument(review, options);
    final widgets = await report.compose(note, locationNames);
    final document = pw.Document(
      title: review.period.title,
      author: 'TBRN Carry',
    );
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(42, 40, 42, 36),
        maxPages: math.max(40, review.ledger.length + review.categories.length),
        build: (_) => widgets,
        footer: (context) => pw.Container(
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(width: 0.6)),
          ),
          padding: const pw.EdgeInsets.only(top: 7),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              report.text('TBRN Carry', size: 8),
              report.text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                size: 8,
              ),
            ],
          ),
        ),
      ),
    );
    return document.save();
  }
}

class _ReportDocument {
  _ReportDocument(this.review, this.options);

  final MoneyReview review;
  final ReviewPdfOptions options;

  // A shared summary must respect the savings visibility choice too.
  bool get showSavings =>
      options.sections.contains(ReviewPdfSection.savings) &&
      (review.savingsChange.minor != 0 ||
          review.previousSavedMinor != 0 ||
          review.hasMonthlySavings);
  int get previousNet =>
      review.previousIncome.minor - review.previousSpending.minor;

  static const _light = PdfColors.grey200;
  static const _rule = PdfColors.grey600;
  static final _width = PdfPageFormat.a4.width - 84;
  final _ordinary = pw.Font.helvetica();
  final _strong = pw.Font.helveticaBold();

  pw.Text text(String value, {double size = 10, bool bold = false}) => pw.Text(
    value,
    style: pw.TextStyle(
      color: PdfColors.black,
      font: bold ? _strong : _ordinary,
      fontSize: size,
      lineSpacing: 2,
    ),
  );

  String money(int amount) {
    final converted = review.currency.fromMinorUnits(amount);
    return formatWith(
      // A statement must reconcile down to the smallest unit even when the
      // home screen is configured to round its at-a-glance figures.
      AppFormat.numberStyle == NumberStyle.commaDotNoDecimals
          ? NumberStyle.commaDot
          : AppFormat.numberStyle,
      converted,
      currencyCode: review.currency.code,
    );
  }

  pw.Widget receipt() {
    final mono = pw.Font.courier(), heavy = pw.Font.courierBold();
    pw.Widget line(String label, int minor, {bool strong = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 5),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                label,
                style: pw.TextStyle(
                  font: strong ? heavy : mono,
                  fontSize: strong ? 14 : 11,
                ),
              ),
              pw.Flexible(
                child: pw.Text(
                  money(minor),
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                    font: strong ? heavy : mono,
                    fontSize: strong ? 14 : 11,
                  ),
                ),
              ),
            ],
          ),
        );
    pw.Widget perforation() => pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        for (int i = 0; i < 48; i++)
          pw.Container(height: 1, width: 4, color: PdfColors.grey600),
      ],
    );
    return pw.Center(
      child: pw.Container(
        width: 396,
        padding: const pw.EdgeInsets.all(18),
        decoration: pw.BoxDecoration(
          color: const PdfColor.fromInt(0xfffffaf0),
          border: pw.Border.all(color: PdfColors.grey400, width: .6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
              'TBRN CARRY   /   MONTHLY RECEIPT',
              style: pw.TextStyle(font: heavy, fontSize: 12),
            ),
            pw.SizedBox(height: 5),
            text(review.period.dates, size: 9),
            pw.SizedBox(height: 10),
            perforation(),
            line('Income', review.income.minor),
            line('Spending', review.spending.minor),
            perforation(),
            if (showSavings) line('Net to savings', review.savingsChange.minor),
            line(
              showSavings ? 'After savings' : 'Net',
              showSavings ? review.afterSavings.minor : review.net.minor,
              strong: true,
            ),
            perforation(),
            line('Previous income', review.previousIncome.minor),
            line('Previous spending', review.previousSpending.minor),
            if (showSavings)
              line('Previous net to savings', review.previousSavedMinor),
            line(
              showSavings ? 'Previous after savings' : 'Previous net',
              showSavings
                  ? previousNet - review.previousSavedMinor
                  : previousNet,
            ),
            text(
              '${review.ledger.length} entries   /   ${review.currency.code}',
              size: 9,
            ),
          ],
        ),
      ),
    );
  }

  Iterable<pw.Widget> _heading(String title) sync* {
    yield pw.NewPage(freeSpace: 65);
    yield pw.Padding(
      padding: const pw.EdgeInsets.only(top: 18, bottom: 7),
      child: text(title, size: 15, bold: true),
    );
  }

  Future<List<pw.Widget>> compose(
    String note,
    Map<String, String> locationNames,
  ) async {
    final selected = options.sections;
    final period = review.period;
    return [
      text(period.title, size: 29, bold: true),
      pw.SizedBox(height: 4),
      text(
        '${period.dates}  |  ${period.calendar.name.toUpperCase()}  |  ${review.currency.code}',
      ),
      pw.SizedBox(height: 10),
      pw.Divider(thickness: 1, color: PdfColors.black),
      if (selected.contains(ReviewPdfSection.summary)) ...[
        ..._heading('Financial summary'),
        if (options.receipt && period.span == ReviewSpan.month)
          receipt()
        else
          await table(
            [
              'Item',
              period.span == ReviewSpan.month ? 'This month' : 'This year',
              'Previous period',
            ],
            [0.54, 0.23, 0.23],
            [
              [
                'Income',
                money(review.income.minor),
                money(review.previousIncome.minor),
              ],
              [
                'Spending',
                money(review.spending.minor),
                money(review.previousSpending.minor),
              ],
              [
                'Income less spending',
                money(review.net.minor),
                money(previousNet),
              ],
              if (showSavings) ...[
                [
                  'Net to savings',
                  money(review.savingsChange.minor),
                  money(review.previousSavedMinor),
                ],
                [
                  'After savings',
                  money(review.afterSavings.minor),
                  money(previousNet - review.previousSavedMinor),
                ],
              ],
            ],
          ),
        if (review.sources.any((row) => row.current.records.isNotEmpty)) ...[
          ..._heading('Income sources'),
          await table(['Source', 'Income'], [0.77, 0.23], [
            for (final row in review.sources)
              if (row.current.records.isNotEmpty)
                [row.name, money(row.current.minor)],
          ]),
        ],
        if (review.paymentMethods.isNotEmpty) ...[
          ..._heading('Payment methods'),
          await table(['Method', 'Income', 'Spending'], [0.54, 0.23, 0.23], [
            for (final row in review.paymentMethods)
              [row.label, money(row.income.minor), money(row.spending.minor)],
          ]),
        ],
        if (review.months.any(
          (month) => showSavings ? month.hasEntries : month.hasTransactions,
        )) ...[
          ..._heading('Monthly totals'),
          if (review.highestMonth(includeSavings: showSavings) case final best?)
            text(
              showSavings
                  ? 'Most left after savings in ${best.name}'
                  : 'Highest net in ${best.name}',
            ),
          if (review.mostExpensiveMonth case final highest?)
            text('Most spent: ${highest.name}'),
          pw.SizedBox(height: 7),
          await table(
            [
              'Month',
              'Income',
              'Spending',
              if (showSavings) 'Net to savings',
              showSavings ? 'After savings' : 'Net',
            ],
            showSavings
                ? [0.28, 0.18, 0.18, 0.18, 0.18]
                : [0.40, 0.20, 0.20, 0.20],
            [
              for (final row in review.months)
                [
                  row.name,
                  money(row.income.minor),
                  money(row.spending.minor),
                  if (showSavings) money(row.saved.minor),
                  money(showSavings ? row.afterSavings : row.net),
                ],
            ],
          ),
        ],
      ],
      if (selected.contains(ReviewPdfSection.diagram)) ...[
        ..._heading('Money diagram'),
        pw.NewPage(freeSpace: 92),
        diagram(),
        if (review.groups.any((row) => row.current.records.isNotEmpty))
          await table(['Spending by current group', 'Amount'], [0.77, 0.23], [
            for (final row in review.groups)
              if (row.current.records.isNotEmpty)
                [row.name, money(row.current.minor)],
          ]),
      ],
      if (selected.contains(ReviewPdfSection.comparison)) ...[
        ..._heading('Category comparison'),
        text('Previous period: ${review.previousPeriod.dates}', size: 9),
        pw.SizedBox(height: 6),
        if (review.categories.isEmpty)
          text('No category spending in either period.')
        else
          await table(
            ['Category', 'This period', 'Previous', 'Change'],
            [0.43, 0.19, 0.19, 0.19],
            [
              for (final row in review.categories)
                [
                  row.name,
                  money(row.current.minor),
                  money(row.previous.minor),
                  money(row.change),
                ],
            ],
          ),
      ],
      if (period.span == ReviewSpan.month &&
          selected.contains(ReviewPdfSection.allocations)) ...[
        ..._heading('Money plan'),
        if (review.allocations.isEmpty)
          text('No allocations in this period.')
        else ...[
          text(
            'Carried in: ${money(review.carriedIn.minor)}  |  Left to carry: ${money(review.carriedOut.minor)}',
          ),
          pw.SizedBox(height: 6),
          await table(
            [
              'Category',
              'Original',
              'Latest',
              'Carried in',
              'Net moved',
              'Spent',
              'Left',
            ],
            [0.25, 0.125, 0.125, 0.125, 0.125, 0.125, 0.125],
            [
              for (final row in review.allocations)
                [
                  row.released ? '${row.name} (released)' : row.name,
                  money(row.original.minor),
                  money(row.target.minor),
                  money(row.carried.minor),
                  money(row.moved.minor),
                  money(row.spent.minor),
                  row.released ? '-' : money(row.fundsLeft.minor),
                ],
            ],
            size: 8,
          ),
        ],
        if (review.categoryLimits.isNotEmpty) ...[
          ..._heading('Monthly limits'),
          await table(
            ['Category', 'Limit', 'Spent', 'Left'],
            [0.43, 0.19, 0.19, 0.19],
            [
              for (final row in review.categoryLimits)
                [
                  row.name,
                  money(row.limit.minor),
                  money(row.spent.minor),
                  money(row.left.minor),
                ],
            ],
          ),
        ],
      ],
      if (selected.contains(ReviewPdfSection.savings)) ...[
        ..._heading('Savings'),
        await table(['Activity', 'Amount'], [0.77, 0.23], [
          ['Income set aside for savings', money(review.savedIncome.minor)],
          if (review.manualSavings.records.isNotEmpty)
            [
              'Manual deposits less releases',
              money(review.manualSavings.minor),
            ],
          ['Protected savings used', money(review.protectedUsed.minor)],
          if (review.contributions.records.isNotEmpty)
            ['Investment contributions', money(review.contributions.minor)],
          if (review.withdrawals.records.isNotEmpty)
            ['Investment withdrawals', money(review.withdrawals.minor)],
          if (review.investmentIncome.records.isNotEmpty)
            ['Investment income', money(review.investmentIncome.minor)],
        ]),
        if (period.span == ReviewSpan.year &&
            review.savings.any(
              (pot) => pot.balance.minor != 0 || pot.target != null,
            )) ...[
          ..._heading('Savings goals today'),
          await table(
            ['Goal', 'Current balance', 'Current target'],
            [0.56, 0.22, 0.22],
            [
              for (final pot in review.savings)
                if (pot.balance.minor != 0 || pot.target != null)
                  [
                    pot.name,
                    money(pot.balance.minor),
                    pot.target == null ? '' : money(pot.target!.minor),
                  ],
            ],
          ),
        ],
      ],
      if (selected.contains(ReviewPdfSection.travel))
        if (review.travel case final travel?) ...[
          ..._heading('Journeys'),
          await table(['Travel', 'Total'], [0.77, 0.23], [
            ['Journeys started', '${travel.journeys.length}'],
            [
              'Recorded distance',
              travel.recorded.isEmpty
                  ? 'No recording'
                  : AppFormat.distance(travel.metres),
            ],
            [
              'Recorded travel time',
              travel.recorded.isEmpty
                  ? 'No recording'
                  : travel.time.inSeconds < 60
                  ? '${travel.time.inSeconds} s'
                  : AppFormat.duration(travel.time.inSeconds / 60),
            ],
          ]),
          if (options.includeLocations && travel.places.isNotEmpty) ...[
            ..._heading('Frequently visited places'),
            await table(['Place', 'Visits'], [0.77, 0.23], [
              for (final place in travel.places) [place.name, '${place.count}'],
            ]),
          ],
          if (options.includeLocations && travel.routes.isNotEmpty) ...[
            ..._heading('Most repeated routes'),
            await table(['Route', 'Journeys'], [0.77, 0.23], [
              for (final route in travel.routes) [route.name, '${route.count}'],
            ]),
          ],
        ],
      if (selected.contains(ReviewPdfSection.ledger)) ...[
        ..._heading('Transaction ledger'),
        if (review.ledger.isEmpty)
          text('No transactions in this period.')
        else
          await table(
            ['Date', 'Category', 'Amount'],
            [0.23, 0.54, 0.23],
            _ledgerRows(locationNames),
          ),
      ],
      if (options.includeNotes && note.trim().isNotEmpty) ...[
        ..._heading('Personal note'),
        for (final line in _pieces(note, length: 245, lines: 5))
          await _textCell(line, _width, size: 10),
      ],
    ];
  }

  List<List<String>> _ledgerRows(Map<String, String> locations) {
    final rows = <List<String>>[];
    for (final entry in review.ledger) {
      final amount = entry.isExpense
          ? -entry.amountInMinorUnits
          : entry.amountInMinorUnits;
      final name = reviewCategory(entry).name;
      final place = locations[entry.locationId] ?? entry.destinationLabel;
      final details = [
        name,
        if (options.includeNotes && entry.description.trim().isNotEmpty)
          entry.description,
        if (options.includeLocations &&
            place != null &&
            place.trim().isNotEmpty)
          place,
      ];
      final pieces = _pieces(details.join('\n'), length: 200, lines: 5);
      rows.add([
        review.period.calendar.format(entry.date),
        pieces.first,
        money(amount),
      ]);
      for (final continuation in pieces.skip(1)) {
        rows.add(['', continuation, '']);
      }
    }
    return rows;
  }

  Future<pw.Table> table(
    List<String> labels,
    List<double> ratios,
    List<List<String>> rows, {
    double size = 10,
  }) async {
    final children = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: _light),
        children: [
          for (final label in labels)
            pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: text(label, size: size, bold: true),
            ),
        ],
      ),
    ];
    for (final row in rows) {
      final columns = [
        for (final value in row) _pieces(value, length: 210, lines: 5),
      ];
      final height = columns.fold(
        1,
        (count, col) => math.max(count, col.length),
      );
      for (var line = 0; line < height; line++) {
        children.add(
          pw.TableRow(
            children: [
              for (var i = 0; i < ratios.length; i++)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: await _textCell(
                    line < columns[i].length ? columns[i][line] : '',
                    _width * ratios[i] - 12,
                    size: size,
                  ),
                ),
            ],
          ),
        );
      }
    }
    return pw.Table(
      columnWidths: {
        for (var index = 0; index < ratios.length; index++)
          index: pw.FixedColumnWidth(_width * ratios[index]),
      },
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(width: 0.35, color: _rule),
        bottom: pw.BorderSide(width: 0.6, color: _rule),
      ),
      children: children,
    );
  }

  pw.Widget diagram() {
    final net = review.net.minor;
    final short = net < 0;
    final root = short ? 'Spending' : 'Income';
    final first = short ? 'Covered by income' : 'Spending';
    final second = showSavings
        ? 'Net before savings'
        : short
        ? 'Shortfall'
        : 'Surplus';
    pw.Widget node(String title, int amount, double width) => pw.Container(
      width: width,
      padding: const pw.EdgeInsets.all(9),
      decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          text(title, size: 9),
          text(money(amount), size: 14, bold: true),
        ],
      ),
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Row(
        children: [
          node(root, short ? review.spending.minor : review.income.minor, 150),
          pw.CustomPaint(
            size: const PdfPoint(54, 104),
            painter: (canvas, size) {
              canvas
                ..setStrokeColor(PdfColors.black)
                ..setLineWidth(0.8)
                ..moveTo(0, size.y / 2)
                ..lineTo(size.x / 2, size.y / 2)
                ..moveTo(size.x / 2, 24)
                ..lineTo(size.x / 2, size.y - 24)
                ..moveTo(size.x / 2, 24)
                ..lineTo(size.x, 24)
                ..moveTo(size.x / 2, size.y - 24)
                ..lineTo(size.x, size.y - 24)
                ..strokePath();
            },
          ),
          pw.Column(
            children: [
              node(
                first,
                short ? review.income.minor : review.spending.minor,
                174,
              ),
              pw.SizedBox(height: 13),
              node(second, showSavings ? net : net.abs(), 174),
            ],
          ),
        ],
      ),
    );
  }

  /// The PDF standard fonts preserve searchable Latin text. Flutter shapes
  /// complex-script text into a print-resolution cell using system fallback.
  Future<pw.Widget> _textCell(
    String value,
    double width, {
    required double size,
  }) async {
    if (value.runes.every((rune) => rune == 10 || rune >= 32 && rune <= 126)) {
      return text(_wrapLongWords(value), size: size);
    }
    final layout = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(color: const Color(0xff000000), fontSize: size),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: width);
    final height = math.max(layout.height, 1.0);
    const scale = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(scale);
    layout.paint(canvas, ui.Offset.zero);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        (width * scale).ceil(),
        (height * scale).ceil(),
      );
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) {
          throw StateError('Could not render the report text.');
        }
        return pw.Image(
          pw.MemoryImage(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          ),
          width: width,
          height: height,
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
      layout.dispose();
    }
  }

  String _wrapLongWords(String value) =>
      value.replaceAllMapped(RegExp(r'\S{28}(?=\S)'), (m) => '${m.group(0)} ');
}

/// Bound the height of each table row even for pasted notes with many line
/// breaks. Keep all the text in continuation rows.
List<String> _pieces(String text, {required int length, required int lines}) {
  if (text.isEmpty) return [''];
  final parts = <String>[];
  var buffer = StringBuffer();
  var lineCount = 0;
  for (final rune in text.runes) {
    buffer.writeCharCode(rune);
    if (rune == 10) lineCount++;
    if (lineCount >= lines ||
        (buffer.length >= length && rune == 32) ||
        buffer.length >= length + 30) {
      parts.add(buffer.toString().trimRight());
      buffer = StringBuffer();
      lineCount = 0;
    }
  }
  if (buffer.isNotEmpty) parts.add(buffer.toString());
  return parts;
}

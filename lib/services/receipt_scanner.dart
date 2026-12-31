import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/currency.dart';
import 'photo_picker.dart';

class ReceiptScanner {
  static const _channel = MethodChannel('com.tbrnsb.daily_companion/receipt');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<String?> pickPhoto(PhotoSource source) async {
    final photo = await ImagePicker().pickImage(
      source: switch (source) {
        PhotoSource.camera => ImageSource.camera,
        PhotoSource.gallery => ImageSource.gallery,
      },
      requestFullMetadata: false,
    );
    return photo?.path;
  }

  /// The Android channel consumes the temporary picker file. Returns null
  /// when the scan failed. Keep the text only for the current review sheet.
  static Future<List<String>?> readLines(String path) async {
    try {
      final lines = await _channel.invokeMethod<Object?>('readLines', path);
      if (lines is! List || lines.any((line) => line is! String)) return null;
      return lines.cast<String>();
    } on Exception {
      return null;
    }
  }
}

class ReceiptTotal {
  const ReceiptTotal({required this.amount, required this.receiptLine});

  final double amount;
  final String receiptLine;
}

// Normalize only the label and whitespace around printed punctuation.
// Never guess missing digits or substitute letters in an amount.
final _ocrTotal = RegExp(r'\bt[o0]ta[il1]\b', caseSensitive: false);
final _splitSeparator = RegExp(r'(\d)\s*([.,])\s*(?=\d)');
final _totalLabel = RegExp(
  r'\b(?:(grand\s*total|net\s*(?:total|amount|payable)|'
  r'amount\s*(?:due|payable)|total\s*(?:due|payable))|'
  r'(total(?:\s*(?:amount|paid))?|amount\s*paid|payable)|'
  r'(balance\s*due))\b',
  caseSensitive: false,
);
final _otherTotal = RegExp(
  r'\b(?:sub[-\s]*total|total\s*(?:tax|vat|sales tax|gst|discount|savings|'
  r'items?|quantity|qty|rounding|before|change)|'
  r'(?:tax|vat|gst|discount|savings|items?|quantity|qty|change|cash)\s*total)\b',
  caseSensitive: false,
);

const _currency =
    r'(?:NPR|INR|USD|GBP|JPY|EUR|CNY|CAD|AUD|N?Rs(?:\s*\.)?|'
    r'CN¥|[AC]\$|[₹$€£¥₨])';
final _labelOnly = RegExp(
  '^\\s*[:=]?\\s*(?:$_currency)?\\s*\$',
  caseSensitive: false,
);
final _amountStart = RegExp(
  '^\\s*(?:[:=]\\s*)?(?:\\([^\\d)]*\\)\\s*)?(?:$_currency\\s*)?'
  '([0-9]+(?:[., \\u00a0\\u202f][0-9]+)*)(?:\\s*$_currency)?',
  caseSensitive: false,
);
final _dotDecimal = RegExp(
  r'^(?:\d+|\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})+,\d{3}|'
  r'\d{1,3}(?: \d{3})+)(?:\.\d{1,2})?$',
);
final _commaDecimal = RegExp(r'^(?:\d+|\d{1,3}(?:[. ]\d{3})+)(?:,\d{1,2})$');
final _invalidAmountSuffix = RegExp(r'^[\d.,:%-]|^/(?!-)');
final _adjacentWord = RegExp(r'^[a-z]', caseSensitive: false);

/// Ranks labeled totals and keeps the receipt wording for review in the form.
List<ReceiptTotal> parseReceiptTotals(List<String> lines) {
  final candidates = <({ReceiptTotal total, int score, int index})>[];
  for (var index = 0; index < lines.length; index++) {
    final original = lines[index].trim();
    final line = original.replaceAll(_ocrTotal, 'total');
    if (_otherTotal.hasMatch(line)) continue;
    final label = _totalLabel.firstMatch(line);
    if (label == null) continue;

    final tail = line.substring(label.end);
    var amount = _readAmount(tail);
    var receiptLine = original;
    var sameLine = true;
    if (amount == null && _labelOnly.hasMatch(tail)) {
      amount = _readAmount(line.substring(0, label.start), wholeLine: true);
      if (amount == null && index + 1 < lines.length) {
        final next = lines[index + 1].trim();
        amount = _readAmount(next, wholeLine: true);
        receiptLine = '$original\n$next';
        sameLine = false;
      }
    }
    if (amount == null) continue;

    final score = label.group(1) != null ? 6 : (label.group(2) != null ? 4 : 2);
    candidates.add((
      total: ReceiptTotal(amount: amount, receiptLine: receiptLine),
      score: sameLine ? score + 1 : score,
      index: index,
    ));
  }

  candidates.sort((a, b) {
    final score = b.score.compareTo(a.score);
    return score != 0 ? score : a.index.compareTo(b.index);
  });
  final seen = <int>{};
  return candidates
      .map((entry) => entry.total)
      .where((total) => seen.add(moneyMinorUnits(total.amount)))
      .take(5)
      .toList(growable: false);
}

double? _readAmount(String text, {bool wholeLine = false}) {
  text = text.replaceAllMapped(
    _splitSeparator,
    (match) => match[1]! + match[2]!,
  );
  final match = _amountStart.firstMatch(text);
  if (match == null) return null;
  final remainder = text.substring(match.end);
  final suffix = remainder.trimLeft();
  if (_adjacentWord.hasMatch(remainder) ||
      _invalidAmountSuffix.hasMatch(suffix) ||
      (wholeLine && suffix.isNotEmpty && suffix != '/-')) {
    return null;
  }

  final number = match.group(1)!.replaceAll(RegExp(r'[\u00a0\u202f]'), ' ');
  final String decimal;
  if (_dotDecimal.hasMatch(number)) {
    decimal = number.replaceAll(RegExp(r'[, ]'), '');
  } else if (_commaDecimal.hasMatch(number)) {
    decimal = number.replaceAll(RegExp(r'[. ]'), '').replaceAll(',', '.');
  } else {
    return null;
  }

  final amount = double.tryParse(decimal);
  if (amount == null || amount <= 0 || amount * 100 > maxMoneyMinorUnits) {
    return null;
  }
  return amount;
}

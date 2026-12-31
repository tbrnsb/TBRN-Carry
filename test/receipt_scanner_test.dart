import 'package:daily_companion/services/receipt_scanner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ranks and deduplicates totals from a Nepal VAT receipt', () {
    final totals = parseReceiptTotals([
      'Sub-Total Rs. 1,500.00',
      'Total VAT 195.00',
      'Total Items 4',
      'TOTAL Rs. 1,695.00',
      'Grand Total (NPR) 1,695.00',
      'Balance due NRs. 695.00',
    ]);

    expect(totals.map((total) => total.amount), [1695, 695]);
    expect(totals.first.receiptLine, 'Grand Total (NPR) 1,695.00');
  });

  test('reads grouped decimals when OCR splits the label and amount', () {
    final totals = parseReceiptTotals([
      'NET AMOUNT',
      'NPR 1,23,456.78 /-',
      '1.234,50 € TOTAL',
      'Amount paid 1\u202f100,25 EUR',
    ]);

    expect(totals.map((total) => total.amount), [123456.78, 1234.50, 1100.25]);
    expect(totals.first.receiptLine, 'NET AMOUNT\nNPR 1,23,456.78 /-');
  });

  test('keeps original OCR wording and accepts spaces around punctuation', () {
    final totals = parseReceiptTotals([
      'Sub T0TA1 500. 00',
      'TotaI VAT 65 .00',
      'Grand TotaI Rs . 565 . 00',
      'NET AMOUNT NPR',
      '1, 23, 456. 78',
      'T0TAL 4O.00',
      'TOTAL 4 . 1234',
      'TOTAL 13. 00 %',
    ]);

    expect(totals.map((total) => total.amount), [565, 123456.78]);
    expect(totals.first.receiptLine, 'Grand TotaI Rs . 565 . 00');
  });

  test('ignores unsupported amounts and unrelated numbers', () {
    final totals = parseReceiptTotals([
      'Date 21/12/2026',
      'VAT 13%',
      'Total 13 %',
      'Total NPR -20',
      'Total 4O.75',
      'Total 21/12/2026',
      'Total 0',
      'Total 1,2000',
      'Total 9007199254740992',
    ]);

    expect(totals, isEmpty);
  });
}

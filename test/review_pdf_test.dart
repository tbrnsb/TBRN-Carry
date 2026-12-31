import 'dart:convert';
import 'dart:io';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/review.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/services/review_builder.dart';
import 'package:daily_companion/services/review_pdf.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'salary and Kitchen purchase produce a review with optional savings',
    () async {
      final now = DateTime(2026, 12, 29);
      final budget = BudgetCalendar();
      final period = ReviewPeriod.at(
        ReviewSpan.month,
        now,
        CivilCalendar.ad,
        budget,
      );
      final plan = MoneyPlan(Currency.rs)..groups['home'] = 'Home';
      plan.changeGroup('home', period.window.start, 1200000);
      plan.fundCategory('custom:kitchen', 'home', period.window.start, 500000);
      final report = buildMoneyReview(
        period: period,
        budgetCalendar: budget,
        legacyCurrency: Currency.rs,
        plan: plan,
        now: now,
        personalLedger: [
          Income(
            amount: 80000,
            category: 'salary',
            description: 'December salary',
            purpose: IncomePurpose.savings,
            savedMinor: 1000000,
            date: now,
          ),
          Expense(
            amount: 500,
            category: ExpenseCategory.other,
            customCategoryName: 'Kitchen',
            customCategoryId: 'custom:kitchen',
            description: 'Rice and spices',
            date: now,
          ),
        ],
      );
      expect(report.afterSavings.minor, 6950000);
      expect(report.net.minor, 7950000);
      for (final include in [true, false]) {
        final bytes = await ReviewPdf.build(
          report,
          options: ReviewPdfOptions(
            sections: {
              ReviewPdfSection.summary,
              if (include) ReviewPdfSection.savings,
            },
          ),
        );
        expect(latin1.decode(bytes), startsWith('%PDF-'));
        if (Platform.environment['TBRN_PLAN_FIXTURES'] case final dir?) {
          await File(
            '$dir/${include ? "Monthly-review" : "Private-review"}.pdf',
          ).writeAsBytes(bytes);
        }
      }
      // Exercise the annual table and diagram with both sharing choices.
      final annual = buildMoneyReview(
        period: ReviewPeriod.at(ReviewSpan.year, now, CivilCalendar.ad, budget),
        budgetCalendar: budget,
        legacyCurrency: Currency.rs,
        plan: plan,
        now: now,
        personalLedger: report.ledger,
      );
      for (final include in [true, false]) {
        final bytes = await ReviewPdf.build(
          annual,
          options: ReviewPdfOptions(
            sections: {
              ReviewPdfSection.summary,
              ReviewPdfSection.diagram,
              if (include) ReviewPdfSection.savings,
            },
          ),
        );
        expect(latin1.decode(bytes), startsWith('%PDF-'));
        if (Platform.environment['TBRN_PLAN_FIXTURES'] case final dir?) {
          await File(
            '$dir/${include ? "Annual-review" : "Private-annual-review"}.pdf',
          ).writeAsBytes(bytes);
        }
      }
    },
  );

  test(
    'review export writes a paginated PDF from a long synthetic ledger',
    () async {
      final now = DateTime(2026, 4, 30);
      final budget = BudgetCalendar({DateTime(2026, 4, 14): CivilCalendar.bs});
      final period = ReviewPeriod.at(
        ReviewSpan.month,
        now,
        CivilCalendar.bs,
        budget,
      );
      final items = [
        Income(
          amount: 17500,
          category: 'salary',
          description: 'PrivateSalaryNote',
          date: now,
        ),
        for (var i = 0; i < 137; i++)
          Expense(
            amount: i + 10,
            category: ExpenseCategory.other,
            customCategoryName:
                'Brindlecombe Community Supply and Equipment Collective',
            description: 'PrivateTransactionNote $i',
            date: now,
            destinationLabel: 'PrivateDestinationName',
          ),
      ];
      final report = buildMoneyReview(
        period: period,
        budgetCalendar: budget,
        legacyCurrency: Currency.rs,
        plan: MoneyPlan(Currency.rs),
        personalLedger: items,
        now: now,
      );
      final bytes = await ReviewPdf.build(
        report,
        options: const ReviewPdfOptions(
          sections: {
            ReviewPdfSection.summary,
            ReviewPdfSection.diagram,
            ReviewPdfSection.comparison,
            ReviewPdfSection.ledger,
          },
        ),
        note: 'PrivateReviewNote',
      );
      final document = latin1.decode(bytes);
      expect(document, startsWith('%PDF-'));
      expect(document.trimRight(), endsWith('%%EOF'));
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(document).length,
        greaterThan(2),
      );
      expect(ReviewPdf.filename(report), 'tbrn-month-2026-04-14-NPR.pdf');

      // Opt into an invented sample to inspect with a PDF viewer during QA.
      if (Platform.environment['TBRN_REVIEW_PDF_FIXTURE'] case final path?) {
        await File(path).writeAsBytes(bytes);
      }
    },
  );
}

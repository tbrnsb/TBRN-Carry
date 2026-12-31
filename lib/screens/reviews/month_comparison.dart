part of 'reviews_screen.dart';

/// Each row uses the same zero line and scale. A missing month has no bar.
/// The selected month exposes its receipts without a second expansion.
class _MonthComparison extends StatefulWidget {
  const _MonthComparison(this.review, {super.key});
  final MoneyReview review;

  @override
  State<_MonthComparison> createState() => _MonthComparisonState();
}

class _MonthComparisonState extends State<_MonthComparison> {
  String? selectedName;

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    final months = review.months;
    final selected =
        months.where((m) => m.name == selectedName).firstOrNull ??
        (isDaypass ? null : months.lastWhere((m) => m.hasEntries));
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final top = months.fold<int>(
      0,
      (n, m) => m.afterSavings > n ? m.afterSavings : n,
    );
    final bottom = months.fold<int>(
      0,
      (n, m) => -m.afterSavings > n ? -m.afterSavings : n,
    );
    final range = top + bottom;
    final scale = range == 0 ? 0.0 : 60 / range;
    final zero = range == 0 ? 30.0 : top * scale;
    Widget cell(ReviewMonth m) {
      final active = m == selected;
      final negative = m.afterSavings < 0;
      final height = m.afterSavings == 0
          ? 0.0
          : (m.afterSavings.abs() * scale).clamp(1.0, 60.0);
      final value = m.hasEntries
          ? _money(review.currency, m.afterSavings)
          : 'No entries';
      return Semantics(
        button: true,
        selected: active,
        label: '${m.name}, $value',
        child: InkWell(
          key: ValueKey('review-month-${m.name}'),
          onTap: () => setState(() => selectedName = m.name),
          borderRadius: BorderRadius.circular(8),
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: AppMotion.enabled(context)
                  ? AppMotion.fast
                  : Duration.zero,
              decoration: BoxDecoration(
                color: active ? scheme.primaryContainer : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 6),
                  if (!m.hasEntries)
                    SizedBox(
                      height: 64,
                      child: Center(
                        child: Text(
                          '–',
                          style: TextStyle(color: scheme.outline),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: 64,
                      child: Stack(
                        children: [
                          Positioned(
                            top: zero + 2,
                            left: 0,
                            right: 0,
                            height: 1,
                            child: ColoredBox(color: scheme.outline),
                          ),
                          if (m.hasEntries)
                            Positioned(
                              top: zero + 2 - (negative ? 0 : height),
                              height: height == 0 ? 2 : height,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: FractionallySizedBox(
                                  widthFactor: .48,
                                  heightFactor: 1,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: negative
                                          ? scheme.error
                                          : roles.green,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      m.name.split(' ').first.characters.take(3).toString(),
                      style: AppType.meta(scheme).copyWith(
                        fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          review.hasMonthlySavings
              ? 'Monthly totals after savings'
              : isDaypass
              ? 'Monthly net · Tap a month for details'
              : 'Income less spending by month',
          style: AppType.meta(scheme),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final large = MediaQuery.textScalerOf(context).scale(14) > 18;
            final capacity = (box.maxWidth / (large ? 64 : 48)).floor().clamp(
              1,
              12,
            );
            final rows = (months.length / capacity).ceil();
            final columns = (months.length / rows).ceil();
            return Wrap(
              runSpacing: 8,
              children: [
                for (final m in months)
                  SizedBox(width: box.maxWidth / columns - .01, child: cell(m)),
              ],
            );
          },
        ),
        if (selected != null) ...[
          const SizedBox(height: 14),
          Text(selected.name, style: Theme.of(context).textTheme.titleMedium),
          if (!selected.hasEntries)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No entries this month'),
            )
          else ...[
            _AmountRow(review, 'Income', selected.income),
            _AmountRow(review, 'Spending', selected.spending),
            if (selected.saved.minor != 0)
              _AmountRow(review, 'Net to savings', selected.saved),
            _AmountRow(
              review,
              selected.saved.minor == 0
                  ? 'Income less spending'
                  : 'After savings',
              selected.available,
              strong: true,
            ),
          ],
        ],
        const Divider(),
      ],
    );
  }
}

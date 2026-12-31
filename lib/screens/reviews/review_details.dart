part of 'reviews_screen.dart';

class _ReviewSection extends StatelessWidget {
  const _ReviewSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        const SizedBox(height: 4),
        ...children,
      ],
    ),
  );
}

class _ReviewExpansion extends StatelessWidget {
  const _ReviewExpansion({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title, subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(title),
    subtitle: Text(subtitle),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsetsDirectional.only(start: 12, bottom: 8),
    children: children,
  );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.review, this.label, this.amount, {this.strong = false});

  final MoneyReview review;
  final String label;
  final ReviewAmount amount;
  final bool strong;

  @override
  Widget build(BuildContext context) => _OpenSource(
    review: review,
    title: label,
    amount: amount,
    child: _ReviewPair(
      label: label,
      value: _money(review.currency, amount.minor),
      strong: strong,
      chevron: true,
    ),
  );
}

class _ReviewPair extends StatelessWidget {
  const _ReviewPair({
    required this.label,
    required this.value,
    this.strong = false,
    this.chevron = false,
  });

  final String label, value;
  final bool strong, chevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = strong
        ? theme.textTheme.titleMedium
        : theme.textTheme.bodyLarge;
    final name = Text(label, style: style);
    final figure = Text(value, style: style, textAlign: TextAlign.end);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wrap =
                      constraints.maxWidth < 240 ||
                      MediaQuery.textScalerOf(context).scale(16) > 20;
                  return wrap
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [name, const SizedBox(height: 2), figure],
                        )
                      : Row(
                          children: [
                            Expanded(child: name),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: figure,
                              ),
                            ),
                          ],
                        );
                },
              ),
            ),
            if (chevron) ...[
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OpenSource extends StatelessWidget {
  const _OpenSource({
    required this.review,
    required this.title,
    required this.amount,
    required this.child,
  });

  final MoneyReview review;
  final String title;
  final ReviewAmount amount;
  final Widget child;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _SourceScreen(review: review, title: title, amount: amount),
      ),
    ),
    child: child,
  );
}

class _SourceScreen extends StatelessWidget {
  const _SourceScreen({
    required this.review,
    required this.title,
    required this.amount,
  });

  final MoneyReview review;
  final String title;
  final ReviewAmount amount;

  @override
  Widget build(BuildContext context) {
    final rows = [...amount.records]
      ..sort((a, b) {
        if (a.date == null) return b.date == null ? 0 : 1;
        if (b.date == null) return -1;
        return b.date!.compareTo(a.date!);
      });
    return Scaffold(
      appBar: AppBar(title: const Text('Supporting records')),
      body: SafeArea(
        top: false,
        child: ListView.builder(
          padding: AppSpacing.screenPadding,
          itemCount: rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      _money(review.currency, amount.minor),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 14),
                    if (rows.isEmpty) const Text('No supporting records.'),
                    if (rows.isNotEmpty) const Divider(height: 1),
                  ],
                ),
              );
            }
            final row = rows[index - 1];
            final date = row.date;
            final transaction = row.transaction;
            final description = transaction?.description.trim();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: transaction == null
                      ? null
                      : () => _openTransaction(context, transaction),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ReviewPair(
                        label: description == null || description.isEmpty
                            ? row.label
                            : description,
                        value: _money(review.currency, row.minor),
                        chevron: transaction != null,
                      ),
                      if (date != null || (row.note?.isNotEmpty ?? false))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            [
                              if (date != null)
                                review.period.calendar.format(date),
                              if (row.note case final note?
                                  when note.isNotEmpty)
                                note,
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReviewTransaction extends StatelessWidget {
  const _ReviewTransaction({required this.review, required this.transaction});

  final MoneyReview review;
  final Expense transaction;

  @override
  Widget build(BuildContext context) => TransactionRow(
    transaction: transaction,
    currencySymbol: review.currency.symbol,
    title: transaction.description.trim().isEmpty
        ? transaction.categoryMeta.name
        : transaction.description,
    meta: review.period.calendar.format(transaction.date),
    horizontalPadding: 0,
    onTap: () => _openTransaction(context, transaction),
  );
}

void _openTransaction(BuildContext context, Transaction transaction) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => switch (transaction) {
        final Expense expense => ExpenseDetailScreen(expense: expense),
        final Income income => IncomeDetailScreen(income: income),
      },
    ),
  );
}

class _JourneyReview extends StatelessWidget {
  const _JourneyReview({
    required this.review,
    required this.travel,
    required this.showPlaces,
    required this.onShowPlaces,
  });

  final MoneyReview review;
  final ReviewTravel travel;
  final bool showPlaces;
  final ValueChanged<bool> onShowPlaces;

  @override
  Widget build(BuildContext context) => _ReviewSection(
    title: 'Journeys',
    children: [
      _ReviewPair(
        label: 'Journeys started',
        value: '${travel.journeys.length}',
      ),
      _ReviewPair(
        label: 'Recorded distance',
        value: travel.recorded.isEmpty
            ? 'No recording'
            : AppFormat.distance(travel.metres),
      ),
      _ReviewPair(
        label: 'Recorded travel time',
        value: travel.recorded.isEmpty
            ? 'No recording'
            : _travelDuration(travel.time),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Show places and routes'),
        value: showPlaces,
        onChanged: onShowPlaces,
      ),
      if (showPlaces) ...[
        if (travel.journeys.isNotEmpty)
          _ReviewExpansion(
            title: 'Journeys taken',
            subtitle: '${travel.journeys.length}',
            children: [
              for (final journey in travel.journeys)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(journey.title),
                  subtitle: Text(
                    review.period.calendar.format(journey.startTime),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => JourneyDetailScreen(journey: journey),
                    ),
                  ),
                ),
            ],
          ),
        _ReviewExpansion(
          title: 'Frequently visited places',
          subtitle: travel.places.isEmpty
              ? 'No visits recorded'
              : travel.places.first.name,
          children: [
            for (final record in travel.places)
              _ReviewPair(label: record.name, value: '${record.count}'),
          ],
        ),
        _ReviewExpansion(
          title: 'Most repeated routes',
          subtitle: travel.routes.isEmpty
              ? 'No completed routes'
              : travel.routes.first.name,
          children: [
            for (final record in travel.routes)
              _ReviewPair(label: record.name, value: '${record.count}'),
          ],
        ),
      ],
    ],
  );
}

String _travelDuration(Duration time) => time.inSeconds < 60
    ? '${time.inSeconds} s'
    : AppFormat.duration(time.inSeconds / 60);

class _ReviewNote extends StatefulWidget {
  const _ReviewNote({super.key, required this.period, required this.unit});

  final ReviewPeriod period;
  final Currency unit;

  @override
  State<_ReviewNote> createState() => _ReviewNoteState();
}

class _ReviewNoteState extends State<_ReviewNote> {
  late Future<String> _note = ReviewNotes.read(widget.period, widget.unit);

  Future<void> _edit(String note) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _EditReviewNote(
          period: widget.period,
          unit: widget.unit,
          note: note,
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() => _note = ReviewNotes.read(widget.period, widget.unit));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _note,
    builder: (context, snapshot) {
      final note = snapshot.data;
      return _ReviewSection(
        title: 'Personal note',
        children: [
          if (note != null && note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(note),
            ),
          if (snapshot.hasError)
            TextButton(
              onPressed: () => setState(
                () => _note = ReviewNotes.read(widget.period, widget.unit),
              ),
              child: const Text('Reload note'),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: note == null ? null : () => _edit(note),
                icon: const Icon(Icons.edit_outlined),
                label: Text(
                  note?.isNotEmpty ?? false ? 'Edit note' : 'Add note',
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _EditReviewNote extends StatefulWidget {
  const _EditReviewNote({
    required this.period,
    required this.unit,
    required this.note,
  });

  final ReviewPeriod period;
  final Currency unit;
  final String note;

  @override
  State<_EditReviewNote> createState() => _EditReviewNoteState();
}

class _EditReviewNoteState extends State<_EditReviewNote> {
  late final _controller = TextEditingController(text: widget.note);
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ReviewNotes.write(widget.period, widget.unit, _controller.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t save the note. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Personal note'),
      actions: [
        TextButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Text(
            widget.period.name,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            minLines: 5,
            maxLines: null,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Note',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    ),
  );
}

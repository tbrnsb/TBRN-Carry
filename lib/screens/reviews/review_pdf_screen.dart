part of 'reviews_screen.dart';

class _ReviewPdfScreen extends StatefulWidget {
  const _ReviewPdfScreen({
    required this.span,
    required this.anchor,
    required this.calendar,
    required this.currency,
  });

  final ReviewSpan span;
  final DateTime anchor;
  final CivilCalendar calendar;
  final Currency currency;

  @override
  State<_ReviewPdfScreen> createState() => _ReviewPdfScreenState();
}

class _ReviewPdfScreenState extends State<_ReviewPdfScreen> {
  late ReviewSpan _span = widget.span;
  late DateTime _anchor = widget.anchor;
  late CivilCalendar _calendar = widget.calendar;
  late Currency _currency = widget.currency;
  final _sections = {...const ReviewPdfOptions().sections};
  bool _includeLocations = false;
  bool _includeNotes = false;
  bool _working = false;
  bool _receipt = true;

  Future<void> _chooseDay() async {
    final day = await _pickReviewDate(context, _anchor, _calendar);
    if (mounted && day != null) setState(() => _anchor = day);
  }

  Future<void> _export(MoneyReview review, {required bool share}) async {
    final annual = _span == ReviewSpan.year;
    final sections = _sections
        .where(
          (section) =>
              section !=
              (annual ? ReviewPdfSection.allocations : ReviewPdfSection.travel),
        )
        .toSet();
    final options = ReviewPdfOptions(
      sections: sections,
      receipt: _receipt,
      includeLocations: _includeLocations,
      includeNotes: _includeNotes,
    );
    final locationProvider = _includeLocations
        ? context.read<LocationProvider?>()
        : null;
    final names = {
      for (final place in locationProvider?.locations ?? const <Location>[])
        place.id: place.name,
      for (final place
          in locationProvider?.archivedLocations ?? const <Location>[])
        place.id: place.name,
    };
    setState(() => _working = true);
    try {
      final note = options.includeNotes
          ? await ReviewNotes.read(review.period, review.currency)
          : '';
      final bytes = await ReviewPdf.build(
        review,
        options: options,
        note: note,
        locationNames: names,
      );
      if (!mounted) return;
      final name = ReviewPdf.filename(review);
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(bytes, mimeType: 'application/pdf', name: name),
            ],
            fileNameOverrides: [name],
            subject: review.period.title,
          ),
        );
      } else {
        final path = await FilePicker.platform.saveFile(
          dialogTitle: 'Save report PDF',
          fileName: name,
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (mounted && path != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('PDF saved')));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn’t export the PDF. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider?>();
    final budgetCalendar = settings?.budgetCalendar ?? BudgetCalendar.current;
    final period = ReviewPeriod.at(_span, _anchor, _calendar, budgetCalendar);
    final review = _buildReview(context, period, budgetCalendar, _currency);
    final hidden = _span == ReviewSpan.year
        ? ReviewPdfSection.allocations
        : ReviewPdfSection.travel;
    final canExport =
        !_working &&
        (_sections.any((section) => section != hidden) || _includeNotes);
    final style = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Export PDF')),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Align(
          alignment: Alignment.center,
          heightFactor: 1,
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: canExport
                    ? () => _export(review, share: false)
                    : null,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Save PDF'),
              ),
              OutlinedButton.icon(
                onPressed: canExport
                    ? () => _export(review, share: true)
                    : null,
                icon: const Icon(Icons.ios_share_outlined),
                label: const Text('Share PDF'),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: AppSpacing.screenPadding,
              children: [
                if (_working) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Text('Preparing PDF…'),
                ],
                if (_span == ReviewSpan.month &&
                    _sections.contains(ReviewPdfSection.summary))
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _receipt,
                    onChanged: _working
                        ? null
                        : (v) => setState(() => _receipt = v),
                    title: const Text('Monthly receipt'),
                    subtitle: Text(
                      _receipt
                          ? 'Show net and the previous month on a paper slip'
                          : 'Compare income and spending side by side',
                    ),
                  ),
                Text('Report period', style: style.titleLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final span in ReviewSpan.values)
                      ChoiceChip(
                        label: Text(
                          span == ReviewSpan.month ? 'Monthly' : 'Yearly',
                        ),
                        selected: span == _span,
                        onSelected: _working
                            ? null
                            : (_) => setState(() => _span = span),
                      ),
                  ],
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(period.name),
                  subtitle: period.name == period.dates
                      ? null
                      : Text(period.dates),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: _working ? null : _chooseDay,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Currency'),
                  subtitle: const Text(
                    'Uses amounts recorded in this currency.',
                  ),
                  trailing: _CurrencyPicker(
                    currency: _currency,
                    enabled: !_working,
                    onChanged: (unit) => setState(() => _currency = unit),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Date calendar', style: style.titleMedium),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final calendar in CivilCalendar.values)
                      ChoiceChip(
                        label: Text(calendar.label),
                        selected: _calendar == calendar,
                        onSelected: _working
                            ? null
                            : (_) => setState(() => _calendar = calendar),
                      ),
                  ],
                ),
                _ReviewSection(
                  title: 'Sections',
                  children: [
                    for (final section in ReviewPdfSection.values)
                      if (section != hidden)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(section.label),
                          value: _sections.contains(section),
                          onChanged: _working
                              ? null
                              : (checked) => setState(() {
                                  if (checked == true) {
                                    _sections.add(section);
                                  } else {
                                    _sections.remove(section);
                                  }
                                }),
                        ),
                  ],
                ),
                _ReviewSection(
                  title: 'Private details',
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Include places and routes'),
                      value: _includeLocations,
                      onChanged: _working
                          ? null
                          : (value) =>
                                setState(() => _includeLocations = value),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Include notes and descriptions'),
                      value: _includeNotes,
                      onChanged: _working
                          ? null
                          : (value) => setState(() => _includeNotes = value),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

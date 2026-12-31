import 'package:flutter/material.dart';

import '../calendar_screen.dart';
import '../transactions/transactions_screen.dart';
import 'practice_purchase.dart';
import 'practice_controls.dart';

import 'package:daily_companion/content/manual.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_store.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/edition.dart';
import 'package:daily_companion/widgets/app_section.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';

/// The in-app manual: flat chapter rows, grouped, with hairlines between them.
///
/// The guide used to be fourteen icon-topped cards, every chapter the same
/// weight, the first one already open. It is a grouped list now — Start here,
/// Money, Trips and packing, Places and tools — with no numbers and no leading
/// icons. Quick start sits first, then The basics carries slightly more weight
/// than the feature chapters. A closed row shows its one-line summary; a
/// chapter that has a real screen offers one Tertiary way into it, and running
/// that action marks the chapter done with a small check on the right.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  String _query = '';
  bool _searchFirst = false;
  bool _showTour = false;
  String? _selectedGroup;
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _find(String term) {
    _search.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    setState(() {
      _query = term;
      _selectedGroup = null;
      _searchFirst = true;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Chapters the reader has opened, so the check survives a rebuild and is
  /// honest about what this session has done. Nothing is persisted: a guide
  /// read is a moment, not a record.
  final Set<String> _completed = <String>{};

  /// The chapters currently expanded, so the chevron can turn with them.
  final Set<String> _expanded = <String>{};

  /// The chapters that match the query, in their manual order.
  ///
  /// A chapter matches when its TITLE, a PARAGRAPH or its SUMMARY contains the
  /// query — somebody looking for "backup" should find "Your data", whose body
  /// says it even though its title does not, and a summary is what the closed
  /// row shows.
  List<ManualSection> get _matches {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) {
      final group = _selectedGroup;
      return group == null
          ? appManual
          : appManual.where((section) => section.group == group).toList();
    }
    return [
      for (final section in appManual)
        if (q
            .split(RegExp(r'\s+'))
            .every(
              ('${section.title} ${section.summary} ${section.paragraphs.join(' ')}')
                  .toLowerCase()
                  .contains,
            ))
          section,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final matches = _matches;
    final tour = _TutorialCard(
      onReplayFull: () => _replay(
        context,
        TutorialMissions.aroundId,
        source: TutorialSource.helpTour,
      ),
      onReplaySection: (missionId) => _replay(context, missionId),
      onReset: () => _resetTour(context),
    );

    // The groups in the order the manual declares them.
    final groups = <String, List<ManualSection>>{};
    for (final section in matches) {
      groups.putIfAbsent(section.group, () => []).add(section);
    }

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: const Text('How this works'),
        ),
        actions: [
          if (!isDaypass)
            IconButton(
              tooltip: _showTour ? 'Close practice tour' : 'Practice tour',
              icon: Icon(
                _showTour ? Icons.close_rounded : Icons.explore_outlined,
              ),
              onPressed: () {
                _focus.unfocus();
                setState(() => _showTour = !_showTour);
                if (_scroll.hasClients) _scroll.jumpTo(0);
              },
            ),
          IconButton(
            tooltip: 'Find a task',
            icon: const Icon(Icons.search_rounded),
            onPressed: () {
              setState(() => _searchFirst = true);
              if (_scroll.hasClients) _scroll.jumpTo(0);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _focus.requestFocus();
              });
            },
          ),
        ],
      ),
      // The guide reads as a column, not as a stretched page: on a tablet or a
      // desktop window a 1400-wide paragraph is a line nobody can track. The
      // phone is already narrower than the cap, so it stays full width.
      body: Center(
        child: ConstrainedBox(
          key: const ValueKey('help-guide'),
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: AppSpacing.screenPadding,
            children: [
              if ((isDaypass && !_searchFirst) ||
                  (!isDaypass && _showTour)) ...[
                tour,
                const SizedBox(height: AppSpacing.md),
              ],
              if (!isDaypass)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Guide index',
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(fontFamily: 'serif'),
                  ),
                ),
              TextField(
                key: const ValueKey('help-search'),
                controller: _search,
                focusNode: _focus,
                onChanged: (value) {
                  setState(() {
                    _query = value;
                    _searchFirst = true;
                    _selectedGroup = null;
                  });
                  if (value.isNotEmpty) _scroll.jumpTo(0);
                },
                decoration: InputDecoration(
                  filled: isDaypass,
                  fillColor: isDaypass ? scheme.primaryContainer : null,
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () => _find(''),
                        ),
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Search the guide',
                ),
              ),
              if (_query.trim().isEmpty && _searchFirst)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    children: [
                      ChoiceChip(
                        label: const Text('All topics'),
                        selected: _selectedGroup == null,
                        onSelected: (_) =>
                            setState(() => _selectedGroup = null),
                      ),
                      for (final group
                          in appManual.map((section) => section.group).toSet())
                        ChoiceChip(
                          label: Text('Only $group'),
                          selected: _selectedGroup == group,
                          onSelected: (selected) => setState(
                            () => _selectedGroup = selected ? group : null,
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _query.trim().isEmpty
                    ? 'A short guide to each part. Search for a task, or open a chapter.'
                    : '${matches.length} ${matches.length == 1 ? 'chapter' : 'chapters'} found',
                key: const ValueKey('help-intro'),
                style: AppType.meta(scheme),
              ),
              if ((isDaypass && _query.isEmpty) || matches.isEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Common tasks',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                LayoutBuilder(
                  builder: (ctx, box) {
                    final columns =
                        box.maxWidth >= 320 &&
                            MediaQuery.textScalerOf(ctx).scale(14) < 18
                        ? 2
                        : 1;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in const [
                          ('Debts', Icons.handshake_outlined),
                          ('Event icons', Icons.calendar_month_outlined),
                          ('Printer', Icons.print_outlined),
                          ('Celebrations', Icons.celebration_outlined),
                          ('Bills', Icons.event_note_outlined),
                          ('Savings', Icons.savings_outlined),
                          ('Arrival alerts', Icons.location_on_outlined),
                          ('Packing list', Icons.checklist_rounded),
                          ('PDF', Icons.picture_as_pdf_outlined),
                          ('Categories', Icons.sell_outlined),
                        ])
                          SizedBox(
                            width: (box.maxWidth - (columns - 1) * 8) / columns,
                            child: Material(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  _focus.unfocus();
                                  _find(item.$1);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(13),
                                  child: Row(
                                    children: [
                                      Icon(
                                        item.$2,
                                        size: 20,
                                        color: scheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          item.$1,
                                          style: Theme.of(ctx)
                                              .textTheme
                                              .labelLarge,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
              for (final group in groups.entries) ...[
                const SizedBox(height: AppSpacing.lg),
                AppSection(
                  title: group.key,
                  children: [
                    for (var i = 0; i < group.value.length; i++) ...[
                      // EVERY ROW IS RULED, including the first. The old list
                      // drew a rule only BETWEEN rows, so the first chapter of
                      // every group floated under its heading with no edge — and
                      // a group of one had no rule at all.
                      const _Hairline(),
                      _ChapterRow(
                        section: group.value[i],
                        expanded: _expanded.contains(group.value[i].title),
                        completed: _completed.contains(group.value[i].title),
                        onExpansionChanged: (open) => setState(() {
                          if (open) {
                            _expanded.add(group.value[i].title);
                          } else {
                            _expanded.remove(group.value[i].title);
                          }
                        }),
                        onOpen: () => _open(context, group.value[i]),
                        onTryIt: () => _tryIt(context, group.value[i]),
                      ),
                    ],
                  ],
                ),
              ],
              if (matches.isEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Nothing in the guide matches "$_query".',
                  style: AppType.meta(scheme),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              if (isDaypass ? _searchFirst : !_showTour) tour,
            ],
          ),
        ),
      ),
    );
  }

  /// The chapter's one action: mark it done, then open the screen it describes.
  void _open(BuildContext context, ManualSection section) {
    final screen = section.screen;
    if (screen == null) return;
    setState(() => _completed.add(section.title));
    final navigator = Navigator.of(context);
    if (screen is CalendarScreen) {
      CalendarScreen.open(
        context,
        onOpenLedger: () {
          if (!navigator.mounted) return;
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const TransactionsScreen()),
          );
        },
      );
      return;
    }
    navigator.push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  /// Replays the chapter's practice mission from the guide.
  ///
  /// Kept on the chapter row as the contextual entry point; [_TutorialCard] is
  /// the tour-wide list. Both call the same method, so they cannot disagree
  /// about popping first or refusing mid-tour.
  Future<void> _tryIt(BuildContext context, ManualSection section) async {
    final missionId = section.missionId;
    if (missionId == null) return;
    await _replay(context, missionId);
  }

  /// Starts one mission, or the full tour, from the guide.
  ///
  /// Home is the first route, so popping there puts the mission's spotlight on
  /// the real controls it names. A tour already on screen keeps it: the guide
  /// refuses rather than tearing down a mission the user is halfway through.
  ///
  /// A section uses [TutorialSource.help] and runs exactly one mission. The
  /// full replay uses [TutorialSource.helpTour], which chains through all five
  /// missions. Both pass `answerFirstRun: false` to preserve first-run state.
  /// The captured navigator is used to push
  /// the guide back after Done or Skip; the controller never calls it during a
  /// chain, so the full tour is not interrupted between missions.
  Future<void> _replay(
    BuildContext context,
    String missionId, {
    TutorialSource source = TutorialSource.help,
  }) async {
    final controller = TutorialController.maybeOf(context);
    if (controller == null) return;
    if (controller.isMissionRunning) {
      AppSnackBar.show(context, 'Finish this tour first.');
      return;
    }
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    await WidgetsBinding.instance.endOfFrame;
    await controller.startMission(
      missionId,
      source: source,
      answerFirstRun: false,
      onHelpFinished: () {
        if (!navigator.mounted) return;
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const HelpScreen()),
        );
      },
    );
  }

  /// Clears the tour's own markers after an explicit confirmation.
  ///
  /// Appearance setup and the user's records remain separate from tour history.
  Future<void> _resetTour(BuildContext context) async {
    final controller = TutorialController.maybeOf(context);
    if (controller != null && controller.isMissionRunning) {
      AppSnackBar.show(context, 'Finish this tour first.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset the tour?'),
        content: const Text(
          'This clears your saved tour progress. You can replay any section here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('help-reset-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset tour'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await TutorialStore.resetTour();
    if (!context.mounted) return;
    AppSnackBar.show(context, 'Tour progress reset.');
  }
}

/// The tour's two levels of replay plus the explicit reset.
///
/// A card rather than another chapter row: it is a different kind of thing from
/// the guide (it launches the live app), and it should be visible before any
/// reading. The full replay starts at the warm-up; each section starts exactly
/// one mission with the Help source, so nothing chains.
class _TutorialCard extends StatelessWidget {
  const _TutorialCard({
    required this.onReplayFull,
    required this.onReplaySection,
    required this.onReset,
  });

  final VoidCallback onReplayFull;
  final ValueChanged<String> onReplaySection;
  final VoidCallback onReset;

  /// The five missions in tour order, with the label a reader uses for the
  /// section. The mission's own label is "Journey"/"Pack"; the guide says
  /// "Journeys"/"Packs" because it names the area, not the data type.
  static const List<_ReplaySection> _sections = [
    _ReplaySection(
      TutorialMissions.aroundId,
      'Around the app',
      Icons.explore_outlined,
      'Explore the five tabs',
    ),
    _ReplaySection(
      TutorialMissions.moneyId,
      'Transactions',
      Icons.receipt_long_outlined,
      'Log a coffee and find it in your charts',
    ),
    _ReplaySection(
      TutorialMissions.journeyId,
      'Journeys',
      Icons.route_outlined,
      'Start a trip and record a stop',
    ),
    _ReplaySection(
      TutorialMissions.packId,
      'Packs',
      Icons.checklist_rounded,
      'Link a list and pack your first item',
    ),
    _ReplaySection(
      TutorialMissions.settingsId,
      'Settings',
      Icons.tune_rounded,
      'Find widgets and categories',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      key: const ValueKey('help-tutorial-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Tutorial',
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              key: const ValueKey('help-reset-tour'),
              onPressed: onReset,
              child: const Text('Reset tour'),
            ),
          ],
        ),
        Text(
          'Pick a task or take the full tour. You’ll use sample records.',
          style: AppType.body(scheme),
        ),
        const SizedBox(height: 14),
        AppButton.primary(
          key: const ValueKey('help-replay-full'),
          label: 'Replay the full tour',
          onPressed: onReplayFull,
        ),
        const SizedBox(height: 8),
        ListTile(
          key: const ValueKey('help-practice-controls'),
          leading: Icon(Icons.touch_app_outlined, color: scheme.primary),
          title: Text('Try the controls', style: AppType.rowTitle(scheme)),
          subtitle: Text(
            'Print a sample receipt or try a place card',
            style: AppType.meta(scheme),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => PracticeControls.open(context),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        for (final section in _sections) ...[
          ListTile(
            key: ValueKey<String>('help-replay-${section.missionId}'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: Icon(section.icon, color: scheme.primary),
            title: Text(section.label, style: AppType.rowTitle(scheme)),
            subtitle: Text(section.task, style: AppType.meta(scheme)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => onReplaySection(section.missionId),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
        ],
      ],
    );
  }
}

class _ReplaySection {
  const _ReplaySection(this.missionId, this.label, this.icon, this.task);
  final IconData icon;
  final String task;

  final String missionId;
  final String label;
}

/// One chapter: a flat expanding row whose content hangs directly under it.
class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.section,
    required this.expanded,
    required this.completed,
    required this.onExpansionChanged,
    required this.onOpen,
    required this.onTryIt,
  });

  final ManualSection section;
  final bool expanded;
  final bool completed;
  final ValueChanged<bool> onExpansionChanged;
  final VoidCallback onOpen;
  final VoidCallback onTryIt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = AppTokens.of(context);

    // The basics is the one chapter a reader should meet first, so it carries
    // a row title while the feature chapters read as body copy.
    final titleStyle = section.group == 'Start here'
        ? AppType.rowTitle(scheme)
        : AppType.body(scheme);

    return Theme(
      // The expansion highlight runs edge to edge by default; the hairline
      // below the row is the only rule this list wants.
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: PageStorageKey<String>('help-${section.title}'),
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        // NOTHING OPENS ON ITS OWN: the list is a map, not a chapter that was
        // left open at the top.
        initiallyExpanded: expanded,
        onExpansionChanged: onExpansionChanged,
        title: Text(section.title, style: titleStyle),
        // The summary is the closed row's one line: it says what the chapter
        // is for, so the reader can choose without opening every one. Two
        // lines is a hard cap — at 1.3x text a longer line would push the
        // chevron off the row. It goes away when the body opens.
        subtitle: expanded
            ? null
            : Text(
                section.summary,
                style: AppType.meta(scheme),
                maxLines: MediaQuery.textScalerOf(context).scale(16) > 20
                    ? null
                    : 2,
                overflow: TextOverflow.ellipsis,
              ),
        // No leading icon and no number: the words are the marker.
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (completed) ...[
              Icon(
                Icons.check_rounded,
                key: ValueKey<String>('help-complete-${section.title}'),
                size: 16,
                color: tokens.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            AnimatedRotation(
              turns: expanded ? 0.5 : 0,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.fast,
              child: Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
        childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
        children: [
          for (final paragraph in section.paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(paragraph, style: AppType.body(scheme)),
            ),
          // Open only when there is a real screen behind the chapter: a button
          // that promises a screen and opens a form is a broken promise. A
          // flow-only chapter has none. Try it sits beside Open for the three
          // chapters the practice mission teaches.
          if (section.screen != null || section.missionId != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  if (section.screen != null)
                    AppButton.tertiary(
                      label: 'Open',
                      padding: EdgeInsets.zero,
                      onPressed: onOpen,
                    ),
                  if (section.screen != null &&
                      const {
                        'Bills and paydays',
                        'Can I afford this?',
                        'Divide a payday',
                      }.contains(section.title))
                    AppButton.tertiary(
                      label: 'Try an example',
                      padding: EdgeInsets.zero,
                      onPressed: () => PracticePurchase.open(context),
                    ),
                  if (section.missionId != null)
                    AppButton.tertiary(
                      key: ValueKey<String>('help-try-${section.title}'),
                      label: 'Try it',
                      padding: EdgeInsets.zero,
                      onPressed: onTryIt,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A single hairline between chapters. The only rule in the guide.
class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, color: AppTokens.of(context).outline);
  }
}

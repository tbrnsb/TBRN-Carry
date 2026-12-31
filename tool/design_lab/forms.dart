import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// Quiet-style form options for the creation flows, plus a rich-data Overview.
///
/// Query:
///   ?form=overview
///   ?form=journey&option=a|b|c
///   ?form=checklist&option=a|b|c
///   ?form=location&option=a|b|c
///   ?form=expense&option=a|b|c
void main() {
  final query = Uri.base.queryParameters;
  final form = switch (query['form']) {
    'journey' => FormKind.journey,
    'checklist' => FormKind.checklist,
    'location' => FormKind.location,
    'expense' => FormKind.expense,
    _ => FormKind.overview,
  };
  final option = query['option'] ?? 'a';
  runApp(FormsLabApp(form: form, option: option));
}

enum FormKind { overview, journey, checklist, location, expense }

class FormsLabApp extends StatelessWidget {
  const FormsLabApp({super.key, required this.form, required this.option});

  final FormKind form;
  final String option;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkFor(AppPalette.solitude),
      home: switch (form) {
        FormKind.overview => const RichOverview(),
        FormKind.journey => _JourneyForm(option: option),
        FormKind.checklist => _ChecklistForm(option: option),
        FormKind.location => _LocationForm(option: option),
        FormKind.expense => _ExpenseForm(option: option),
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Shared quiet chrome.
// ---------------------------------------------------------------------------

class _QuietForm extends StatelessWidget {
  const _QuietForm({
    required this.title,
    required this.tag,
    required this.children,
    required this.action,
  });

  final String title;
  final String tag;
  final List<Widget> children;
  final String action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Text(
            tag.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              letterSpacing: 1.8,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: () {}, child: Text(action)),
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.label, this.children);
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: scheme.outlineVariant),
          ...children,
        ],
      ),
    );
  }
}

class _QuietRow extends StatelessWidget {
  const _QuietRow({required this.label, required this.value, this.icon});
  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuietField extends StatelessWidget {
  const _QuietField({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextFormField(
        initialValue: value,
        style: theme.textTheme.bodyMedium,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          border: const UnderlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.values, required this.selected});
  final List<String> values;
  final String selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: value == selected
                  ? scheme.surfaceContainerHighest
                  : Colors.transparent,
              border: Border.all(
                color: value == selected
                    ? scheme.outline
                    : scheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(value),
          ),
      ],
    );
  }
}

class _MapPanel extends StatelessWidget {
  const _MapPanel();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.map_rounded, size: 90, color: scheme.outlineVariant),
          const Positioned(
            top: 64,
            child: Icon(Icons.location_pin, size: 32, color: Colors.white),
          ),
          Positioned(
            bottom: 12,
            left: 12,
            child: Text(
              'Nella Ford · 50 m radius',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Rich Overview preview (current card language, more dummy data).
// ---------------------------------------------------------------------------

class RichOverview extends StatelessWidget {
  const RichOverview({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Overview'),
        actions: [
          IconButton(onPressed: () {}, icon: const Icon(Icons.search_rounded)),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.calendar_today_outlined),
          ),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppSurface(
            tier: AppSurfaceTier.accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Balance now',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
                  ),
                ),
                Text(
                  'Rs. 184,250.50',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
                Text(
                  'Net this month + Rs. 50,620',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _MiniStat('IN', 'Rs. 92,000'),
                    const SizedBox(width: 20),
                    _MiniStat('OUT', 'Rs. 41,380'),
                    const Spacer(),
                    _MiniStat('TRIPS', '6'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _Action('Expense', Icons.add_rounded)),
              const SizedBox(width: 8),
              Expanded(child: _Action('Start trip', Icons.route_rounded)),
              const SizedBox(width: 8),
              Expanded(child: _Action('New pack', Icons.checklist_rounded)),
            ],
          ),
          const SizedBox(height: 12),
          AppSurface(
            tier: AppSurfaceTier.raised,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ON THE ROAD',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.tertiary,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ostervale → Brindlecombe',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '2d 4h · 6 stops · Rs. 8,240 spent · 4/7 packed',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: 4 / 7,
                    minHeight: 5,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Next: Lakeside · 4 of 7 packed',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppSurface(
            tier: AppSurfaceTier.raised,
            child: Row(
              children: [
                Icon(
                  Icons.place_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'At Home',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Home · Office · Lakeside',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'Recent',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                'See all',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AppSurface(
            tier: AppSurfaceTier.raised,
            padding: EdgeInsets.zero,
            child: Column(
              children: const [
                _Recent('Lakeside dinner', 'Food · 14 Nov', '- Rs. 1,250.50'),
                _Recent('Taxi to Boudha', 'Travel · 14 Nov', '- Rs. 480'),
                _Recent('November salary', 'Salary · 13 Nov', '+ Rs. 92,000'),
                _Recent('Coffee, Jhamsikhel', 'Food · 12 Nov', '- Rs. 320'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onPrimaryContainer.withValues(alpha: 0.6),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          value,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onPrimaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.icon);
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _Recent extends StatelessWidget {
  const _Recent(this.title, this.meta, this.amount);
  final String title;
  final String meta;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.bodyMedium),
                Text(
                  meta,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(amount, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Start Journey.
// ---------------------------------------------------------------------------

const _journeyFrom = 'Ostervale';
const _journeyTo = 'Brindlecombe';

class _JourneyForm extends StatelessWidget {
  const _JourneyForm({required this.option});
  final String option;

  @override
  Widget build(BuildContext context) {
    return switch (option) {
      'b' => const _JourneyTicket(),
      'c' => const _JourneyBoard(),
      _ => const _JourneyRail(),
    };
  }
}

/// A — dotted route rail: flat one-page form, one thin rule, from/to with a
/// measured connector band and Start right below the route.
class _JourneyRail extends StatelessWidget {
  const _JourneyRail();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New journey')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: const [
          _RuleLabel('The route'),
          SizedBox(height: 12),
          _LabField(
            label: 'From',
            value: _journeyFrom,
            suffixIcon: Icons.my_location_rounded,
          ),
          _RailConnector(),
          _LabField(
            label: 'To',
            value: _journeyTo,
            suffixIcon: Icons.my_location_rounded,
          ),
          SizedBox(height: 16),
          _StartBand(),
          SizedBox(height: 4),
          _MoreRow(),
        ],
      ),
      bottomNavigationBar: const _Pinned('Start journey'),
    );
  }
}

/// B — journey ticket: one outlined surface binds the two legs, Start as a
/// lower ticket band, More options the final ticket row.
class _JourneyTicket extends StatelessWidget {
  const _JourneyTicket();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('New journey')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppSurface(
            tier: AppSurfaceTier.raised,
            padding: EdgeInsets.zero,
            borderRadius: AppRadii.surfaceRadius,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Row(
                    children: [
                      SizedBox(width: 22, child: Center(child: _DotRail())),
                      SizedBox(width: 8),
                      Expanded(
                        child: _LabField(
                          label: 'From',
                          value: _journeyFrom,
                          suffixIcon: Icons.my_location_rounded,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 1,
                            color: scheme.outlineVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const _Swap(),
                      ],
                    ),
                  ),
                  const Row(
                    children: [
                      SizedBox(width: 22, child: Center(child: _DotRail())),
                      SizedBox(width: 8),
                      Expanded(
                        child: _LabField(
                          label: 'To',
                          value: _journeyTo,
                          suffixIcon: Icons.my_location_rounded,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const _StartBand(filled: true, bordered: false),
                  const SizedBox(height: 8),
                  Container(height: 1, color: scheme.outlineVariant),
                  const _MoreRow(),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: const _Pinned('Start journey'),
    );
  }
}

/// C — split route board: two equal outlined columns, a swap band over a short
/// horizontal dotted line, then a Start that spans both columns.
class _JourneyBoard extends StatelessWidget {
  const _JourneyBoard();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: const [
            Row(
              children: [
                Expanded(
                  child: _LabField(
                    label: 'From',
                    value: _journeyFrom,
                    suffixIcon: Icons.my_location_rounded,
                    compact: true,
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: _LabField(
                    label: 'To',
                    value: _journeyTo,
                    suffixIcon: Icons.my_location_rounded,
                    compact: true,
                  ),
                ),
              ],
            ),
            SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: Stack(
                alignment: Alignment.center,
                children: [_DotLine(width: 150), _Swap(horizontal: true)],
              ),
            ),
            SizedBox(height: 12),
            _StartBand(),
            SizedBox(height: 4),
            _MoreRow(),
          ],
        ),
      ),
      bottomNavigationBar: const _Pinned('Start journey'),
    );
  }
}

class _RailConnector extends StatelessWidget {
  const _RailConnector();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Row(
        children: const [
          SizedBox(width: 22, child: Center(child: _DotRail(height: 34))),
          SizedBox(width: 8),
          Spacer(),
          _Swap(),
        ],
      ),
    );
  }
}

class _DotRail extends StatelessWidget {
  const _DotRail({this.height = 40});
  final double height;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return SizedBox(
      width: 4,
      height: height,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 7; i++)
            Container(
              width: i == 0 || i == 6 ? 4 : 2,
              height: i == 0 || i == 6 ? 4 : 2,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
        ],
      ),
    );
  }
}

class _DotLine extends StatelessWidget {
  const _DotLine({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return SizedBox(
      width: width,
      height: 2,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 21; i++)
            Container(
              width: 2,
              height: 2,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
        ],
      ),
    );
  }
}

class _Swap extends StatelessWidget {
  const _Swap({this.horizontal = false});
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: AppRadii.controlRadius,
      ),
      child: Icon(
        horizontal ? Icons.swap_horiz_rounded : Icons.swap_vert_rounded,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

class _StartBand extends StatelessWidget {
  const _StartBand({this.filled = false, this.bordered = true});
  final bool filled;
  final bool bordered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: filled
            ? scheme.surfaceContainerLow
            : (bordered ? null : scheme.surfaceContainerLow),
        border: bordered ? Border.all(color: scheme.outlineVariant) : null,
        borderRadius: AppRadii.controlRadius,
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'START',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Now',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const Spacer(),
          Icon(
            Icons.schedule_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Text('More options', style: theme.textTheme.bodyMedium),
          const Spacer(),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _RuleLabel extends StatelessWidget {
  const _RuleLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
            letterSpacing: 1.8,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Container(height: 1, color: scheme.outlineVariant),
      ],
    );
  }
}

class _LabField extends StatelessWidget {
  const _LabField({
    required this.label,
    required this.value,
    this.suffixIcon,
    this.compact = false,
  });
  final String label;
  final String value;
  final IconData? suffixIcon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: AppRadii.controlRadius,
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return TextFormField(
      initialValue: value,
      style: theme.textTheme.bodyLarge,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        isDense: true,
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        suffixIcon: suffixIcon == null
            ? null
            : Icon(suffixIcon, size: 19, color: scheme.onSurfaceVariant),
        contentPadding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: compact ? 12 : 14,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border,
      ),
    );
  }
}

class _Pinned extends StatelessWidget {
  const _Pinned(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(onPressed: () {}, child: Text(label)),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// New pack.
// ---------------------------------------------------------------------------

class _ChecklistForm extends StatelessWidget {
  const _ChecklistForm({required this.option});
  final String option;

  @override
  Widget build(BuildContext context) {
    return switch (option) {
      'b' => const _PackPanels(),
      'c' => const _PackLedger(),
      _ => const _PackFlat(),
    };
  }
}

/// A — title-led flat list: the name is the page title, items and links are
/// single rows with no card around them.
class _PackFlat extends StatelessWidget {
  const _PackFlat();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            TextFormField(
              initialValue: 'Brindlecombe',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
              decoration: const InputDecoration.collapsed(hintText: 'Name'),
            ),
            const SizedBox(height: 8),
            const _Disclosure(),
            const SizedBox(height: 24),
            const _ItemRow('Passport'),
            const _ItemRow('Charger'),
            const _ItemRow('Trail shoes'),
            const SizedBox(height: 8),
            const _QuickAdd(),
            const SizedBox(height: 24),
            const _LinkRow('Journey', '$_journeyFrom → $_journeyTo'),
            Container(height: 1, color: scheme.outlineVariant),
            const _LinkRow('Place', 'Nella Ford'),
            const SizedBox(height: 24),
            const _RuleLabel('Start from'),
            const _PresetRow('Nella Ford overnight', '6 items'),
            const _PresetRow('Home weekend', '4 items'),
          ],
        ),
      ),
      bottomNavigationBar: const _Pinned('Create pack'),
    );
  }
}

/// B — three quiet panels: identity, items and links each get one raised
/// surface; presets stay flat below.
class _PackPanels extends StatelessWidget {
  const _PackPanels();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('New pack')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppSurface(
            tier: AppSurfaceTier.raised,
            padding: const EdgeInsets.all(16),
            borderRadius: AppRadii.surfaceRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: 'Brindlecombe',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration.collapsed(hintText: 'Name'),
                ),
                const SizedBox(height: 8),
                const _Disclosure(),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppSurface(
            tier: AppSurfaceTier.raised,
            padding: EdgeInsets.zero,
            borderRadius: AppRadii.surfaceRadius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(
                        'Items',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '3',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const _QuickAdd(),
                  const SizedBox(height: 8),
                  Container(height: 1, color: scheme.outlineVariant),
                  const _ItemRow('Passport'),
                  const _ItemRow('Charger'),
                  const _ItemRow('Trail shoes'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          AppSurface(
            tier: AppSurfaceTier.raised,
            padding: EdgeInsets.zero,
            borderRadius: AppRadii.surfaceRadius,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: _LinkRow('Journey', '$_journeyFrom → $_journeyTo'),
                ),
                Container(height: 1, color: scheme.outlineVariant),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: _LinkRow('Place', 'Nella Ford'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _PresetRow('Nella Ford overnight', '6 items'),
          const _PresetRow('Home weekend', '4 items'),
        ],
      ),
      bottomNavigationBar: const _Pinned('Create pack'),
    );
  }
}

/// C — quick-add ledger: the quick-add leads the item block, saved items are
/// ruled ledger rows, and the two links become outlined selector tiles.
class _PackLedger extends StatelessWidget {
  const _PackLedger();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('New pack')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const _LabField(label: 'Name', value: 'Brindlecombe', compact: true),
          const SizedBox(height: 4),
          const _Disclosure(),
          const SizedBox(height: 16),
          const _QuickAdd(),
          const SizedBox(height: 4),
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) Container(height: 1, color: scheme.outlineVariant),
            _LedgerRow(const ['Passport', 'Charger', 'Trail shoes'][i]),
          ],
          const SizedBox(height: 20),
          const Row(
            children: [
              Expanded(
                child: _SelectorTile(
                  label: 'Journey',
                  value: '$_journeyFrom → $_journeyTo',
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: _SelectorTile(label: 'Place', value: 'Nella Ford'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PresetChip('Nella Ford overnight', '6'),
              _PresetChip('Home weekend', '4'),
            ],
          ),
        ],
      ),
      bottomNavigationBar: const _Pinned('Create pack'),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outline, width: 1.5),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.close_rounded, size: 18),
            color: scheme.onSurfaceVariant,
            tooltip: 'Remove',
          ),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outline, width: 1.5),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _QuickAdd extends StatelessWidget {
  const _QuickAdd();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: AppRadii.controlRadius,
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 48,
            child: TextField(
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: 'Add an item',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerLow,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                border: border,
                enabledBorder: border,
                focusedBorder: border,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: AppRadii.controlRadius,
          ),
          child: Icon(Icons.add_rounded, size: 22, color: scheme.onSurface),
        ),
      ],
    );
  }
}

class _Disclosure extends StatelessWidget {
  const _Disclosure();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Icon(Icons.add_rounded, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(
            'Add description',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Text(label, style: theme.textTheme.bodyMedium),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _PresetRow extends StatelessWidget {
  const _PresetRow(this.name, this.detail);
  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Icon(
            Icons.checklist_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(name, style: theme.textTheme.bodyMedium)),
          Text(
            detail,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.add_rounded, size: 18, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _SelectorTile extends StatelessWidget {
  const _SelectorTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      height: 96,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: AppRadii.controlRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip(this.name, this.count);
  final String name;
  final String count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: AppRadii.pillRadius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(name, style: theme.textTheme.bodySmall),
          const SizedBox(width: 6),
          Text(
            count,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add place.
// ---------------------------------------------------------------------------

class _LocationForm extends StatelessWidget {
  const _LocationForm({required this.option});
  final String option;

  @override
  Widget build(BuildContext context) {
    return switch (option) {
      'b' => const _QuietForm(
        title: 'Add place',
        tag: 'Option B · map-first',
        action: 'Save place',
        children: [
          _MapPanel(),
          SizedBox(height: 12),
          _Section('Place', [
            _QuietField(label: 'Name', value: 'Lakeside'),
            _QuietRow(label: 'Notify distance', value: '50 m'),
            _QuietRow(label: 'Icon', value: 'Water'),
          ]),
        ],
      ),
      'c' => const _QuietForm(
        title: 'Add place',
        tag: 'Option C · current location',
        action: 'Save place',
        children: [
          _Section('Where', [
            _QuietRow(
              label: 'Use where I am now',
              value: '27.7172, 85.3240',
              icon: Icons.my_location_rounded,
            ),
            _QuietRow(
              label: 'Paste a maps link',
              value: 'Optional',
              icon: Icons.link,
            ),
          ]),
          _Section('Place', [
            _QuietField(label: 'Name', value: 'Lakeside'),
            _QuietRow(label: 'Notify distance', value: '50 m'),
          ]),
          _Section('Recent', [
            _QuietRow(label: 'Home', value: 'Saved'),
            _QuietRow(label: 'Office', value: 'Saved'),
          ]),
        ],
      ),
      _ => const _QuietForm(
        title: 'Add place',
        tag: 'Option A · quiet form',
        action: 'Save place',
        children: [
          _Section('Place', [
            _QuietField(label: 'Name', value: 'Lakeside'),
            _QuietField(
              label: 'Description',
              value: 'The quiet end of the lake',
            ),
          ]),
          _Section('Where', [
            _QuietRow(label: 'Coordinates', value: '27.7172, 85.3240'),
            _QuietRow(label: 'Notify distance', value: '50 m'),
            _QuietRow(label: 'Icon', value: 'Water'),
          ]),
        ],
      ),
    };
  }
}

// ---------------------------------------------------------------------------
// Add expense.
// ---------------------------------------------------------------------------

class _ExpenseForm extends StatelessWidget {
  const _ExpenseForm({required this.option});
  final String option;

  @override
  Widget build(BuildContext context) {
    return switch (option) {
      'b' => _QuietForm(
        title: 'Add expense',
        tag: 'Option B · keypad-first',
        action: 'Save expense',
        children: const [
          _Section('Amount', [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Rs. 1,250.50',
                style: TextStyle(fontSize: 38, fontWeight: FontWeight.w700),
              ),
            ),
            _Keypad(),
          ]),
          _Section('Category', [
            _Chips(
              values: ['Food', 'Travel', 'Gear', 'Other'],
              selected: 'Food',
            ),
          ]),
        ],
      ),
      'c' => _QuietForm(
        title: 'Add expense',
        tag: 'Option C · quick add',
        action: 'Save expense',
        children: const [
          _Section('Amount', [_QuietField(label: 'Amount', value: '1250.50')]),
          _Section('Category', [
            _Chips(
              values: ['Food', 'Travel', 'Gear', 'Other'],
              selected: 'Food',
            ),
          ]),
          _Section('More details', [
            _QuietRow(label: 'Description', value: 'Lakeside dinner'),
            _QuietRow(label: 'Paid with', value: 'Cash'),
            _QuietRow(label: 'Date', value: 'Today, 14:20'),
          ]),
        ],
      ),
      _ => _QuietForm(
        title: 'Add expense',
        tag: 'Option A · quiet form',
        action: 'Save expense',
        children: const [
          _Section('Amount', [
            _QuietField(label: 'Amount', value: '1250.50'),
            _QuietRow(
              label: 'Calculator',
              value: 'Open',
              icon: Icons.calculate,
            ),
          ]),
          _Section('Category', [
            _Chips(
              values: ['Food', 'Travel', 'Gear', 'Other'],
              selected: 'Food',
            ),
          ]),
          _Section('Details', [
            _QuietField(label: 'Description', value: 'Lakeside dinner'),
            _QuietRow(label: 'Paid with', value: 'Cash'),
            _QuietRow(label: 'Date', value: 'Today, 14:20'),
            _QuietRow(label: 'Journey', value: 'Ostervale → Brindlecombe'),
          ]),
        ],
      ),
    };
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad();

  @override
  Widget build(BuildContext context) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '='];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final key in keys)
          Container(
            width: 88,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(key, style: const TextStyle(fontSize: 16)),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// Three UI directions for TBRN Carry, rendered with the app's real theme,
/// type scale and Solitude palette.
///
/// This is a design lab, not the production app. It exists so a direction can
/// be judged at phone size before it is implemented across every screen.
///
///   ?variant=quiet|panel|editorial
///   ?screen=overview|settings
void main() {
  final query = Uri.base.queryParameters;
  final variant = switch (query['variant']) {
    'panel' => DesignVariant.panel,
    'editorial' => DesignVariant.editorial,
    _ => DesignVariant.quiet,
  };
  final screen = query['screen'] == 'settings'
      ? DesignScreen.settings
      : DesignScreen.overview;
  runApp(DesignLabApp(variant: variant, screen: screen));
}

enum DesignVariant { quiet, panel, editorial }

enum DesignScreen { overview, settings }

class DesignLabApp extends StatelessWidget {
  const DesignLabApp({super.key, required this.variant, required this.screen});

  final DesignVariant variant;
  final DesignScreen screen;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TBRN Design Lab',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkFor(AppPalette.solitude),
      home: switch (variant) {
        DesignVariant.quiet => QuietScreen(screen: screen, variant: variant),
        DesignVariant.panel => PanelScreen(screen: screen, variant: variant),
        DesignVariant.editorial => EditorialScreen(
          screen: screen,
          variant: variant,
        ),
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Shared content. Realistic numbers, no lorem ipsum.
// ---------------------------------------------------------------------------

const _balance = 'Rs. 184,250.50';
const _income = 'Rs. 92,000';
const _expenses = 'Rs. 41,380';
const _net = '+ Rs. 50,620';
const _cash = 'Rs. 12,450';
const _online = 'Rs. 28,930';

class _Txn {
  const _Txn(this.title, this.meta, this.amount, {this.income = false});
  final String title;
  final String meta;
  final String amount;
  final bool income;
}

const _recent = [
  _Txn('Lakeside dinner', 'Food · 14 Nov', '- Rs. 1,250.50'),
  _Txn('Taxi to Boudha', 'Travel · 14 Nov', '- Rs. 480'),
  _Txn('November salary', 'Salary · 13 Nov', '+ Rs. 92,000', income: true),
  _Txn('Coffee, Jhamsikhel', 'Food · 12 Nov', '- Rs. 320'),
];

class _Palette {
  _Palette(this.scheme);
  final ColorScheme scheme;

  Color get bg => scheme.surface;
  Color get panel => scheme.surfaceContainerLow;
  Color get panelHigh => scheme.surfaceContainerHigh;
  Color get ink => scheme.onSurface;
  Color get muted => scheme.onSurfaceVariant;
  Color get line => scheme.outlineVariant;
  Color get accent => scheme.primary;
  Color get good => scheme.tertiary;
  Color get bad => scheme.error;
}

_Palette _p(BuildContext context) => _Palette(Theme.of(context).colorScheme);

TextStyle _num(TextStyle? base) => (base ?? const TextStyle()).copyWith(
  fontFeatures: const [FontFeature.tabularFigures()],
);

// ---------------------------------------------------------------------------
// Quiet: flat, typographic, no cards, hairlines only.
// ---------------------------------------------------------------------------

class QuietScreen extends StatelessWidget {
  const QuietScreen({super.key, required this.screen, required this.variant});

  final DesignScreen screen;
  final DesignVariant variant;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          children: [
            _QuietTopBar(
              title: screen == DesignScreen.overview ? 'Overview' : 'Settings',
            ),
            const SizedBox(height: 28),
            if (screen == DesignScreen.overview)
              ..._quietOverview(context, theme, p)
            else
              ..._quietSettings(context, theme, p),
          ],
        ),
      ),
      bottomNavigationBar: screen == DesignScreen.overview
          ? const _QuietNav(active: 0)
          : null,
    );
  }

  List<Widget> _quietOverview(
    BuildContext context,
    ThemeData theme,
    _Palette p,
  ) {
    return [
      Text(
        'TOTAL BALANCE',
        style: theme.textTheme.labelSmall?.copyWith(
          color: p.muted,
          letterSpacing: 1.8,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _balance,
        style: _num(theme.textTheme.displaySmall).copyWith(
          color: p.ink,
          fontWeight: FontWeight.w300,
          letterSpacing: -1.4,
          fontSize: 42,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        '$_net this month',
        style: theme.textTheme.bodyMedium?.copyWith(color: p.good),
      ),
      const SizedBox(height: 24),
      Container(height: 1, color: p.line),
      const SizedBox(height: 18),
      Row(
        children: [
          Expanded(
            child: _QuietStat(label: 'INCOME', value: _income),
          ),
          Expanded(
            child: _QuietStat(label: 'EXPENSES', value: _expenses),
          ),
          Expanded(
            child: _QuietStat(label: 'CASH', value: _cash),
          ),
        ],
      ),
      const SizedBox(height: 18),
      Container(height: 1, color: p.line),
      const SizedBox(height: 26),
      _QuietSection('Recent', p),
      const SizedBox(height: 6),
      for (final txn in _recent) _QuietTxnRow(txn: txn),
      const SizedBox(height: 30),
      _QuietSection('On the road', p),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ostervale → Brindlecombe',
                  style: theme.textTheme.titleMedium?.copyWith(color: p.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  '2d 4h · 6 stops · Rs. 8,240 spent · 4 of 7 packed',
                  style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: 0.57,
                    minHeight: 3,
                    backgroundColor: p.line,
                    valueColor: AlwaysStoppedAnimation(p.accent),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),
      Text(
        'Solitude · quiet direction',
        style: theme.textTheme.labelSmall?.copyWith(
          color: p.muted,
          letterSpacing: 0.8,
        ),
      ),
    ];
  }

  List<Widget> _quietSettings(
    BuildContext context,
    ThemeData theme,
    _Palette p,
  ) {
    return [
      _QuietSettingsGroup(
        title: 'APPEARANCE',
        rows: const [
          _SettingRowData('Theme', 'Solitude'),
          _SettingRowData('Brightness', 'Dark'),
          _SettingRowData('Number format', '1,234.56'),
        ],
      ),
      _QuietSettingsGroup(
        title: 'JOURNEYS',
        rows: const [
          _SettingRowData('Record trip path', 'On', switchOn: true),
          _SettingRowData('Auto-save stops', 'On', switchOn: true),
          _SettingRowData('Notify distance', '50 m'),
        ],
      ),
      _QuietSettingsGroup(
        title: 'ALERTS',
        rows: const [
          _SettingRowData('Transaction reminder', '20:00'),
          _SettingRowData('Journey reminder', '08:00'),
        ],
      ),
      _QuietSettingsGroup(
        title: 'DATA',
        rows: const [
          _SettingRowData('Widgets', '3 presets'),
          _SettingRowData('Help', 'How this works'),
          _SettingRowData('Backup', 'Last: 2 days ago'),
        ],
      ),
      const SizedBox(height: 20),
      Text(
        'No heroes. No grouped cards. Settings as a plain, readable document.',
        style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
      ),
    ];
  }
}

class _QuietTopBar extends StatelessWidget {
  const _QuietTopBar({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Row(
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: p.ink,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
          ),
        ),
        const Spacer(),
        Icon(Icons.search_rounded, size: 20, color: p.muted),
        const SizedBox(width: 18),
        Icon(Icons.calendar_today_outlined, size: 19, color: p.muted),
        const SizedBox(width: 18),
        Icon(Icons.settings_outlined, size: 20, color: p.muted),
      ],
    );
  }
}

class _QuietStat extends StatelessWidget {
  const _QuietStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: p.muted, letterSpacing: 1.2),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: _num(Theme.of(context).textTheme.bodyMedium)
              .copyWith(color: p.ink, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _QuietSection extends StatelessWidget {
  const _QuietSection(this.title, this.p);
  final String title;
  final _Palette p;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(color: p.ink, fontWeight: FontWeight.w600),
    );
  }
}

class _QuietTxnRow extends StatelessWidget {
  const _QuietTxnRow({required this.txn});
  final _Txn txn;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: txn.income ? p.good : p.muted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.title,
                  style: theme.textTheme.bodyMedium?.copyWith(color: p.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  txn.meta,
                  style: theme.textTheme.labelSmall?.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          Text(
            txn.amount,
            style: _num(theme.textTheme.bodyMedium).copyWith(
              color: txn.income ? p.good : p.ink,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingRowData {
  const _SettingRowData(this.label, this.value, {this.switchOn = false});
  final String label;
  final String value;
  final bool switchOn;
}

class _QuietSettingsGroup extends StatelessWidget {
  const _QuietSettingsGroup({required this.title, required this.rows});
  final String title;
  final List<_SettingRowData> rows;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelSmall?.copyWith(
              color: p.muted,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: p.line),
          for (final row in rows)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.line, width: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.label,
                      style: theme.textTheme.bodyMedium?.copyWith(color: p.ink),
                    ),
                  ),
                  Text(
                    row.value,
                    style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                  ),
                  if (row.switchOn) ...[
                    const SizedBox(width: 10),
                    Icon(Icons.check_rounded, size: 15, color: p.accent),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _QuietNav extends StatelessWidget {
  const _QuietNav({required this.active});
  final int active;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    const labels = ['Money', 'Trips', 'Pack', 'Places'];
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line, width: 0.5)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (var i = 0; i < labels.length; i++)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: i == active ? p.accent : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  labels[i],
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: i == active ? p.ink : p.muted,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Panel: instrument grid, bordered cells, tabular numbers.
// ---------------------------------------------------------------------------

class PanelScreen extends StatelessWidget {
  const PanelScreen({super.key, required this.screen, required this.variant});

  final DesignScreen screen;
  final DesignVariant variant;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            _PanelTopBar(
              title: screen == DesignScreen.overview
                  ? 'OVERVIEW'
                  : 'CONFIGURATION',
            ),
            const SizedBox(height: 16),
            if (screen == DesignScreen.overview)
              ..._panelOverview(context, theme, p)
            else
              ..._panelSettings(context, theme, p),
          ],
        ),
      ),
      bottomNavigationBar: screen == DesignScreen.overview
          ? const _PanelNav(active: 0)
          : null,
    );
  }

  List<Widget> _panelOverview(
    BuildContext context,
    ThemeData theme,
    _Palette p,
  ) {
    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BALANCE / ALL TIME',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: p.muted,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _balance,
                    style: _num(theme.textTheme.headlineMedium).copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'MONTH NET',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: p.muted,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _net,
                  style: _num(theme.textTheme.titleMedium)
                      .copyWith(color: p.good, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: _PanelCell(label: 'INCOME', value: _income),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _PanelCell(label: 'EXPENSES', value: _expenses),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: _PanelCell(label: 'CASH', value: _cash),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _PanelCell(label: 'ONLINE', value: _online),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'MONTH RUNWAY',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: p.muted,
                    letterSpacing: 1.2,
                  ),
                ),
                const Spacer(),
                Text(
                  '45%',
                  style: _num(theme.textTheme.labelSmall)
                      .copyWith(color: p.ink),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: 0.45,
                minHeight: 8,
                backgroundColor: p.panelHigh,
                valueColor: AlwaysStoppedAnimation(p.accent),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Rs. 41,380 of Rs. 92,000 income spent',
              style: theme.textTheme.labelSmall?.copyWith(color: p.muted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _PanelLabel('RECENT'),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          children: [
            _PanelTableHeader(),
            for (final txn in _recent.take(3)) _PanelTxnRow(txn: txn),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _PanelLabel('ACTIVE JOURNEY'),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'KATHMANDU → POKHARA',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: p.ink,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                Text(
                  'LIVE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: p.good,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _PanelMetric('2d 4h', 'ELAPSED'),
                _PanelMetric('6', 'STOPS'),
                _PanelMetric('4/7', 'PACKED'),
                _PanelMetric('8,240', 'SPENT'),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      Text(
        'Solitude · panel direction',
        style: theme.textTheme.labelSmall?.copyWith(
          color: p.muted,
          letterSpacing: 0.8,
        ),
      ),
    ];
  }

  List<Widget> _panelSettings(
    BuildContext context,
    ThemeData theme,
    _Palette p,
  ) {
    return [
      Row(
        children: [
          Expanded(
            child: _PanelCell(label: 'THEME', value: 'Solitude'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _PanelCell(label: 'BRIGHTNESS', value: 'Dark'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _PanelCell(label: 'NUMBER FORMAT', value: '1,234.56'),
      const SizedBox(height: 20),
      _PanelLabel('JOURNEYS'),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Column(
          children: [
            _PanelSettingRow('Record trip path', 'ON'),
            _PanelSettingRow('Auto-save stops', 'ON'),
            _PanelSettingRow('Notify distance', '50 M'),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _PanelLabel('ALERTS'),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Column(
          children: [
            _PanelSettingRow('Transaction reminder', '20:00'),
            _PanelSettingRow('Journey reminder', '08:00'),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _PanelLabel('SYSTEM'),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
          color: p.panel,
          border: Border.all(color: p.line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Column(
          children: [
            _PanelSettingRow('Widgets', '3 PRESETS'),
            _PanelSettingRow('Help', 'OPEN'),
            _PanelSettingRow('Backup', '2 DAYS AGO'),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Text(
        'Settings as a control panel: every value a labelled cell.',
        style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
      ),
    ];
  }
}

class _PanelTopBar extends StatelessWidget {
  const _PanelTopBar({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: p.ink,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'NOV 2026',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: p.muted, letterSpacing: 1.4),
            ),
          ],
        ),
        const Spacer(),
        _PanelIcon(Icons.search_rounded),
        const SizedBox(width: 8),
        _PanelIcon(Icons.settings_outlined),
      ],
    );
  }
}

class _PanelIcon extends StatelessWidget {
  const _PanelIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        border: Border.all(color: p.line, width: 0.8),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Icon(icon, size: 17, color: p.muted),
    );
  }
}

class _PanelCell extends StatelessWidget {
  const _PanelCell({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.panel,
        border: Border.all(color: p.line, width: 0.8),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: p.muted, letterSpacing: 1.1),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: _num(Theme.of(context).textTheme.titleMedium)
                .copyWith(color: p.ink, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _PanelLabel extends StatelessWidget {
  const _PanelLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: _p(context).muted,
        letterSpacing: 1.8,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _PanelTableHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: p.muted, letterSpacing: 0.8);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line, width: 0.8)),
      ),
      child: Row(
        children: [
          Expanded(child: Text('DETAIL', style: style)),
          Text('AMOUNT', style: style),
        ],
      ),
    );
  }
}

class _PanelTxnRow extends StatelessWidget {
  const _PanelTxnRow({required this.txn});
  final _Txn txn;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.title,
                  style: theme.textTheme.bodySmall?.copyWith(color: p.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  txn.meta,
                  style: theme.textTheme.labelSmall?.copyWith(color: p.muted),
                ),
              ],
            ),
          ),
          Text(
            txn.amount,
            style: _num(theme.textTheme.bodySmall)
                .copyWith(color: txn.income ? p.good : p.ink),
          ),
        ],
      ),
    );
  }
}

class _PanelMetric extends StatelessWidget {
  const _PanelMetric(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: _num(Theme.of(context).textTheme.titleSmall)
                .copyWith(color: p.ink, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: p.muted, letterSpacing: 0.9),
          ),
        ],
      ),
    );
  }
}

class _PanelSettingRow extends StatelessWidget {
  const _PanelSettingRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: p.ink),
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: p.muted, letterSpacing: 0.8),
          ),
        ],
      ),
    );
  }
}

class _PanelNav extends StatelessWidget {
  const _PanelNav({required this.active});
  final int active;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    const labels = ['MONEY', 'TRIPS', 'PACK', 'PLACES'];
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line, width: 0.8)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: i == active ? p.accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: i == active ? p.ink : p.muted,
                    letterSpacing: 1.1,
                    fontWeight: i == active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Editorial: airy, oversized type, rules, no boxes.
// ---------------------------------------------------------------------------

class EditorialScreen extends StatelessWidget {
  const EditorialScreen({
    super.key,
    required this.screen,
    required this.variant,
  });

  final DesignScreen screen;
  final DesignVariant variant;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: [
            Row(
              children: [
                Text(
                  'TBRN',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: p.muted,
                    letterSpacing: 3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Icon(Icons.more_horiz_rounded, size: 20, color: p.muted),
              ],
            ),
            const SizedBox(height: 26),
            if (screen == DesignScreen.overview)
              ..._editorialOverview(context, theme, p)
            else
              ..._editorialSettings(context, theme, p),
          ],
        ),
      ),
      bottomNavigationBar: screen == DesignScreen.overview
          ? const _EditorialNav(active: 0)
          : null,
    );
  }

  List<Widget> _editorialOverview(
    BuildContext context,
    ThemeData theme,
    _Palette p,
  ) {
    return [
      Text(
        'November',
        style: theme.textTheme.displaySmall?.copyWith(
          color: p.ink,
          fontWeight: FontWeight.w300,
          letterSpacing: -1.8,
          fontSize: 46,
        ),
      ),
      Text(
        'The ledger, quietly.',
        style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
      ),
      const SizedBox(height: 30),
      Container(height: 1, color: p.line),
      const SizedBox(height: 22),
      Text(
        'TOTAL BALANCE',
        style: theme.textTheme.labelSmall?.copyWith(
          color: p.muted,
          letterSpacing: 2.4,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        _balance,
        style: _num(theme.textTheme.displaySmall).copyWith(
          color: p.ink,
          fontWeight: FontWeight.w700,
          letterSpacing: -2.2,
          fontSize: 46,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        '$_net this month',
        style: theme.textTheme.bodyMedium?.copyWith(color: p.good),
      ),
      const SizedBox(height: 26),
      Container(height: 1, color: p.line),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: _EditorialStat('Income', _income)),
          Expanded(child: _EditorialStat('Expenses', _expenses)),
          Expanded(child: _EditorialStat('Cash', _cash)),
        ],
      ),
      const SizedBox(height: 16),
      Container(height: 1, color: p.line),
      const SizedBox(height: 34),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            'Recent',
            style: theme.textTheme.headlineSmall?.copyWith(
              color: p.ink,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.6,
            ),
          ),
          const Spacer(),
          Text(
            '4 entries',
            style: theme.textTheme.labelSmall?.copyWith(color: p.muted),
          ),
        ],
      ),
      const SizedBox(height: 12),
      for (final txn in _recent) _EditorialTxnRow(txn: txn),
      const SizedBox(height: 36),
      Text(
        'On the road',
        style: theme.textTheme.headlineSmall?.copyWith(
          color: p.ink,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.6,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        'Ostervale → Brindlecombe',
        style: theme.textTheme.titleLarge?.copyWith(
          color: p.ink,
          fontWeight: FontWeight.w300,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        '2 days, 4 hours. Six stops. Rs. 8,240 spent. Four of seven packed.',
        style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
      ),
      const SizedBox(height: 14),
      ClipRRect(
        borderRadius: BorderRadius.circular(1),
        child: LinearProgressIndicator(
          value: 0.57,
          minHeight: 2,
          backgroundColor: p.line,
          valueColor: AlwaysStoppedAnimation(p.accent),
        ),
      ),
      const SizedBox(height: 30),
      Text(
        'Solitude · editorial direction',
        style: theme.textTheme.labelSmall?.copyWith(
          color: p.muted,
          letterSpacing: 1,
        ),
      ),
    ];
  }

  List<Widget> _editorialSettings(
    BuildContext context,
    ThemeData theme,
    _Palette p,
  ) {
    return [
      Text(
        'Settings',
        style: theme.textTheme.displaySmall?.copyWith(
          color: p.ink,
          fontWeight: FontWeight.w300,
          letterSpacing: -1.8,
          fontSize: 46,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'The things you change once, and then forget.',
        style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
      ),
      const SizedBox(height: 30),
      _EditorialSettingSection(
        title: 'Appearance',
        rows: const [
          ('Theme', 'Solitude'),
          ('Brightness', 'Dark'),
          ('Number format', '1,234.56'),
        ],
      ),
      _EditorialSettingSection(
        title: 'Journeys',
        rows: const [
          ('Record trip path', 'On'),
          ('Auto-save stops', 'On'),
          ('Notify distance', '50 m'),
        ],
      ),
      _EditorialSettingSection(
        title: 'Alerts',
        rows: const [
          ('Transaction reminder', '20:00'),
          ('Journey reminder', '08:00'),
        ],
      ),
      _EditorialSettingSection(
        title: 'Data',
        rows: const [
          ('Widgets', '3 presets'),
          ('Help', 'How this works'),
          ('Backup', '2 days ago'),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Settings as an essay: fewer boxes, more air, one idea per section.',
        style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
      ),
    ];
  }
}

class _EditorialStat extends StatelessWidget {
  const _EditorialStat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: _num(Theme.of(context).textTheme.titleMedium)
              .copyWith(color: p.ink, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: p.muted),
        ),
      ],
    );
  }
}

class _EditorialTxnRow extends StatelessWidget {
  const _EditorialTxnRow({required this.txn});
  final _Txn txn;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line, width: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.meta.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: p.muted,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  txn.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            txn.amount,
            style: _num(theme.textTheme.titleMedium).copyWith(
              color: txn.income ? p.good : p.ink,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorialSettingSection extends StatelessWidget {
  const _EditorialSettingSection({required this.title, required this.rows});
  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              color: p.ink,
              fontWeight: FontWeight.w300,
            ),
          ),
          const SizedBox(height: 6),
          Container(height: 1, color: p.line),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.$1,
                      style: theme.textTheme.bodyMedium?.copyWith(color: p.ink),
                    ),
                  ),
                  Text(
                    row.$2,
                    style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _EditorialNav extends StatelessWidget {
  const _EditorialNav({required this.active});
  final int active;

  @override
  Widget build(BuildContext context) {
    final p = _p(context);
    const labels = ['Money', 'Trips', 'Pack', 'Places'];
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line, width: 0.5)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    labels[i],
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: i == active ? p.ink : p.muted,
                      letterSpacing: 0.6,
                      fontWeight: i == active
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: 18,
                    height: 1,
                    color: i == active ? p.accent : Colors.transparent,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

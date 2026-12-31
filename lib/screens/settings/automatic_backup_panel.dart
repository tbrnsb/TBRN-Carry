import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../services/automatic_backup.dart';

class AutomaticBackupPanel extends StatefulWidget {
  const AutomaticBackupPanel({super.key, required this.disabled});
  final bool disabled;

  @override
  State<AutomaticBackupPanel> createState() => _AutomaticBackupPanelState();
}

class _AutomaticBackupPanelState extends State<AutomaticBackupPanel>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _status;
  bool _pending = false;
  String? _error;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_read());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_pending) unawaited(_read());
  }

  int _sequence = 0;

  Future<void> _read([String action = 'status', String? frequency]) async {
    final sequence = ++_sequence;
    _refresh?.cancel();
    if (action != 'status') {
      setState(() {
        _pending = true;
        _error = null;
      });
    }
    try {
      final result = await AutomaticBackup.request(action, frequency);
      if (!mounted || sequence != _sequence) return;
      setState(() {
        _status = result;
        _error = null;
      });
      if (result['busy'] == true) {
        _refresh = Timer(const Duration(seconds: 2), () => _read());
      }
    } on MissingPluginException {
      // The control is Android-only.
    } on PlatformException catch (e) {
      if (mounted && sequence == _sequence) {
        setState(
          () => _error = e.message ?? 'Could not check the backup folder.',
        );
      }
    } finally {
      if (mounted && _pending && sequence == _sequence) {
        setState(() => _pending = false);
      }
    }
  }

  static const names = {
    'DAILY': 'Daily',
    'WEEKLY': 'Weekly',
    'MONTHLY': 'Monthly',
  };

  Future<void> _options({bool changeFolder = false}) async {
    final enabled = _status?['enabled'] == true;
    final choosing = !enabled || changeFolder;
    var selected = _status?['frequency'] as String? ?? 'DAILY';
    final value = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final theme = Theme.of(context);
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    choosing ? 'Keep one backup' : 'Backup schedule',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    choosing
                        ? 'Choose a private folder outside TBRN Carry. The JSON file includes your money, trips, places and photos. Anyone with access to the folder can read it.'
                        : 'Android runs the backup when it can. If it misses a date, TBRN Carry checks again when you open the app.',
                  ),
                  const SizedBox(height: 12),
                  for (final option in names.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      key: ValueKey('backup-period-${option.key}'),
                      selected: selected == option.key,
                      title: Text(option.value),
                      trailing: Icon(
                        selected == option.key
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      onTap: () => update(() => selected = option.key),
                    ),
                  const Divider(height: 24),
                  if (choosing) ...[
                    const Text(
                      'The first copy saves now. We check each new file before removing the old one. A local file survives uninstalling. Choose a synced folder in case you lose your phone.',
                    ),
                    if (changeFolder)
                      const Text(
                        'The last copy in the old folder stays there.',
                      ),
                  ] else
                    const Text(
                      'Changing the schedule can start a backup now if one is due.',
                    ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    key: const ValueKey('backup-confirm'),
                    onPressed: () => Navigator.pop(context, selected),
                    icon: Icon(
                      choosing ? Icons.folder_open_outlined : Icons.check,
                    ),
                    label: Text(choosing ? 'Choose folder' : 'Save schedule'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (value == null || !mounted || widget.disabled) return;
    await _read(choosing ? 'choose' : 'frequency', value);
  }

  String _date(int ms) =>
      DateFormat('d MMM y, h:mm a')
          .format(DateTime.fromMillisecondsSinceEpoch(ms));

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s == null && _error == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final enabled = s?['enabled'] == true;
    final busy = _pending || s?['busy'] == true;
    final disabled = widget.disabled || busy;
    final last = s?['last'] as int? ?? 0;
    final next = s?['next'] as int? ?? 0;
    final failed = s?['failed'] == true;
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('auto-backup-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Automatic backup'),
          subtitle: Text(
            enabled
                ? '${names[s?['frequency']]} · ${s?['folder']}'
                : 'Save a daily, weekly or monthly copy.',
          ),
          value: enabled,
          onChanged: disabled
              ? null
              : (on) async {
                  if (on) {
                    await _options();
                  } else {
                    await _read('disable');
                    if (context.mounted && _error == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Automatic backup is off. Your last file stays in the folder.',
                          ),
                        ),
                      );
                    }
                  }
                },
        ),
        if (busy)
          const LinearProgressIndicator(semanticsLabel: 'Updating backup'),
        if (_error != null || failed)
          Semantics(
            liveRegion: true,
            child: Text(
              _error ?? 'Couldn’t verify the new backup. Check storage space and folder access, then try again.',
              style: TextStyle(color: colors.error),
            ),
          ),
        if (_error != null && !enabled)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: disabled ? null : () => _read(),
              child: const Text('Check again'),
            ),
          ),
        if (enabled) ...[
          if (last > 0) ...[
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Last verified · ${_date(last)}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Next due · ${_date(next)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else if (!busy)
            const Text('No verified copy yet.'),
          if (s?['extra'] == true)
            const Text('An older copy may still be in your folder.'),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                key: const ValueKey('auto-backup-save'),
                onPressed: disabled ? null : () => _read('save'),
                child: Text(failed ? 'Try again' : 'Update file'),
              ),
              TextButton(
                onPressed: disabled ? null : () => _options(),
                child: const Text('Schedule'),
              ),
              TextButton(
                onPressed: disabled ? null : () => _options(changeFolder: true),
                child: const Text('Change folder'),
              ),
            ],
          ),
        ],
        const Divider(),
      ],
    );
  }
}

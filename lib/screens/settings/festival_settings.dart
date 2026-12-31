import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/festival_updates.dart';
import '../../widgets/settings_controls.dart';

class FestivalCredit extends StatelessWidget {
  const FestivalCredit(this.source, {super.key});
  final DateSource source;
  @override
  Widget build(BuildContext context) {
    final local = source == DateSource.trisambat;
    final url = local
        ? 'https://trisambat.com/'
        : 'https://calendar.google.com/calendar/embed?src=en.np%23holiday%40group.v.calendar.google.com';
    return TextButton(
      onPressed: () async {
        try {
          if (await launchUrl(
            Uri.parse(url),
            mode: LaunchMode.externalApplication,
          )) {
            return;
          }
        } catch (_) {
          // No browser available.
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Couldn’t open the calendar source.')),
          );
        }
      },
      child: Text(
        local ? 'Dates from trisambat.com' : 'Dates from Google Calendar',
      ),
    );
  }
}

Future<void> showFestivalSettings(
  BuildContext context,
  FestivalUpdates updates,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: ListenableBuilder(
        listenable: updates,
        builder: (context, _) {
          final type = Theme.of(context).textTheme;
          final checked = updates.lastChecked;
          final year = updates.currentYear;
          final target = year < 2084 ? 2084 : year;
          final count = updates.festivalCount(target);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Festival dates', style: type.headlineSmall),
              const SizedBox(height: 12),
              Text(
                count > 0
                    ? '$target BS · $count ${count == 1 ? "festival" : "festivals"} saved offline'
                    : 'Waiting for published festival dates for $target BS.',
              ),
              if (year <= 2083)
                const Text(
                  'The app includes Nepali festival dates through 2083 BS.',
                ),
              const SizedBox(height: 12),
              SettingsSwitchRow(
                label: 'Automatic updates',
                value: updates.automatic,
                supporting: 'Check weekly when you use the app. Saved dates work offline.',
                onChanged: updates.setAutomatic,
              ),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Only public calendars are downloaded. Your birthdays, trips and transactions stay on this phone.',
                style: type.bodyMedium,
              ),
              const Wrap(
                children: [
                  FestivalCredit(DateSource.trisambat),
                  FestivalCredit(DateSource.google),
                ],
              ),
              if (checked != null)
                Text(
                  'Last checked ${DateFormat.yMMMd().add_jm().format(checked)}',
                  style: type.bodySmall,
                ),
              if (updates.incomplete && !updates.checking)
                const Text(
                  'Some updates were unavailable. Saved dates are still in use.',
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: updates.checking
                    ? null
                    : () => updates.refresh(manual: true),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(updates.checking ? 'Checking…' : 'Check now'),
              ),
            ],
          );
        },
      ),
    ),
  ),
);

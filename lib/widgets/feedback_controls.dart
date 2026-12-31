import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../services/app_haptics.dart';
import '../services/printer_audio.dart';

class FeedbackControls extends StatelessWidget {
  const FeedbackControls({super.key});
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.tune_rounded),
      title: const Text('Vibration and volume'),
      subtitle: Text(
        'Haptics ${settings.hapticFeedbackEnabled ? "${settings.hapticIntensity}%" : "off"} · Receipt ${settings.printerSoundEnabled ? "${settings.printerVolume}%" : "off"}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => ChangeNotifierProvider.value(
          value: settings,
          child: const _Levels(),
        ),
      ),
    );
  }
}

class _Levels extends StatefulWidget {
  const _Levels();
  @override
  State<_Levels> createState() => _LevelsState();
}

class _LevelsState extends State<_Levels> with WidgetsBindingObserver {
  bool touchOff = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkTouch();
  }

  Future<void> _checkTouch() async {
    final request = ++_request;
    final info = await AppHaptics.hardwareStatus();
    if (!mounted || request != _request) return;
    final off = info.contains('Android touch feedback is off');
    if (off != touchOff) {
      setState(() {
        touchOff = off;
        if (!soundTest) message = '';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkTouch();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String message = '';
  bool soundTest = false;
  Future<void> sample(
    Future<String> Function() action, {
    bool sound = false,
  }) async {
    final result = await action();
    if (!mounted) return;
    setState(() {
      soundTest = sound;
      message = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);
    final android = theme.platform == TargetPlatform.android;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Vibration and volume', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            _FeedbackLevel(
              label: 'Haptics',
              control: 'Intensity',
              icon: Icons.vibration_outlined,
              enabled: settings.hapticFeedbackEnabled,
              level: settings.hapticIntensity,
              toggle: settings.setHapticFeedback,
              save: settings.setHapticIntensity,
              preview: () =>
                  android ? sample(AppHaptics.preview) : AppHaptics.tap(),
            ),
            if (android) ...[
              if (touchOff)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Android touch feedback is off. Open Android vibration settings, choose Vibration and haptics and turn on Touch feedback.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              SwitchListTile(
                key: const ValueKey('direct-haptics'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Direct pulses'),
                subtitle: Text(
                  settings.directHaptics
                      ? 'Pulse strength follows the intensity slider.'
                      : 'Using Android’s built-in taps. Turn this on if you can’t feel them.',
                ),
                value: settings.directHaptics,
                onChanged: settings.hapticFeedbackEnabled
                    ? (value) {
                        setState(() => message = '');
                        settings.setDirectHaptics(value);
                      }
                    : null,
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed:
                        settings.hapticFeedbackEnabled &&
                            settings.hapticIntensity > 0 &&
                            !touchOff
                        ? () => sample(() => AppHaptics.preview('motor'))
                        : null,
                    child: const Text('Test two pulses'),
                  ),
                  TextButton(
                    onPressed: () => sample(AppHaptics.openSystemSettings),
                    child: const Text('Android vibration settings'),
                  ),
                ],
              ),
            ],
            if (!soundTest && message.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: Text(message, style: theme.textTheme.bodyMedium),
              ),
            const Divider(height: 24),
            _FeedbackLevel(
              label: 'Receipt sound',
              control: 'Volume',
              icon: Icons.volume_up_outlined,
              enabled: settings.printerSoundEnabled,
              level: settings.printerVolume,
              toggle: settings.setPrinterSound,
              save: settings.setPrinterVolume,
              preview: () => sample(PrinterAudio.preview, sound: true),
            ),
            Text(
              'The sound test uses media volume, even in silent mode.',
              style: theme.textTheme.bodySmall,
            ),
            if (soundTest && message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(liveRegion: true, child: Text(message)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Drag locally. Save and play one sample on release, including keyboard edits.
class _FeedbackLevel extends StatefulWidget {
  const _FeedbackLevel({
    required this.label,
    required this.control,
    required this.icon,
    required this.enabled,
    required this.level,
    required this.toggle,
    required this.save,
    required this.preview,
  });
  final String label, control;
  final IconData icon;
  final bool enabled;
  final int level;
  final Future<void> Function(bool) toggle;
  final Future<void> Function(int) save;
  final VoidCallback preview;

  @override
  State<_FeedbackLevel> createState() => _FeedbackLevelState();
}

class _FeedbackLevelState extends State<_FeedbackLevel> {
  int? drag;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = drag ?? widget.level;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(widget.label, style: theme.textTheme.titleMedium),
          value: widget.enabled,
          onChanged: widget.toggle,
        ),
        Row(
          children: [
            Expanded(
              child: Text(widget.control, style: theme.textTheme.bodyMedium),
            ),
            Text('$value%', style: theme.textTheme.labelLarge),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: widget.control,
                child: Slider(
                  key: ValueKey('feedback-${widget.control}'),
                  value: value.toDouble(),
                  min: 0,
                  max: 100,
                  divisions: 20,
                  semanticFormatterCallback: (v) => '${v.round()}%',
                  onChanged: widget.enabled
                      ? (v) => setState(() => drag = v.round())
                      : null,
                  onChangeEnd: widget.enabled
                      ? (v) async {
                          final level = v.round();
                          setState(() => drag = null);
                          await widget.save(level);
                          if (mounted && widget.enabled) widget.preview();
                        }
                      : null,
                ),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Test ${widget.label.toLowerCase()}',
              onPressed: widget.enabled && widget.level > 0
                  ? widget.preview
                  : null,
              icon: Icon(widget.icon),
            ),
          ],
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/place_autocomplete_field.dart';

enum _PinChoice { keep, replace, remove }

Future<void> editJourneyDetails(BuildContext context, Journey journey) {
  final journeys = context.read<JourneyProvider>();
  final places = context.read<LocationProvider?>()?.locations ?? [];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _JourneyDetailsEditor(
      journey: journeys.getJourneyById(journey.id) ?? journey,
      journeys: journeys,
      places: places,
    ),
  );
}

class _JourneyDetailsEditor extends StatefulWidget {
  const _JourneyDetailsEditor({
    required this.journey,
    required this.journeys,
    required this.places,
  });

  final Journey journey;
  final JourneyProvider journeys;
  final List<Location> places;

  @override
  State<_JourneyDetailsEditor> createState() => _JourneyDetailsEditorState();
}

class _JourneyDetailsEditorState extends State<_JourneyDetailsEditor> {
  late final _title = TextEditingController(text: widget.journey.customTitle);
  late final _origin = TextEditingController(text: widget.journey.origin);
  late final _destination = TextEditingController(
    text: widget.journey.destination,
  );
  Location? _originPlace;
  Location? _destinationPlace;
  _PinChoice _originPin = _PinChoice.keep;
  _PinChoice _destinationPin = _PinChoice.keep;
  late final _originStop = widget.journey.sortedStops.first;
  late final _destinationStop = widget.journey.sortedStops.last;
  late final _inferredOrigin = _inferredPlace(_originStop);
  late final _inferredDestination = _inferredPlace(_destinationStop);
  bool _showErrors = false;
  bool _saving = false;
  bool _saveFailed = false;

  @override
  void dispose() {
    _title.dispose();
    _origin.dispose();
    _destination.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final origin = _origin.text.trim();
    final destination = _destination.text.trim();
    if (origin.isEmpty || destination.isEmpty) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    final saved = await widget.journeys.editJourneyIdentity(
      widget.journey.id,
      customTitle: title == widget.journey.customTitle ? null : title,
      origin: origin == widget.journey.origin ? null : origin,
      destination: destination == widget.journey.destination
          ? null
          : destination,
      originPlace: switch (_originPin) {
        _PinChoice.replace => _originPlace,
        _PinChoice.keep when origin != widget.journey.origin => _inferredOrigin,
        _ => null,
      },
      destinationPlace: switch (_destinationPin) {
        _PinChoice.replace => _destinationPlace,
        _PinChoice.keep when destination != widget.journey.destination =>
          _inferredDestination,
        _ => null,
      },
      removeOriginPin:
          _originPin == _PinChoice.remove ||
          (_originPin == _PinChoice.keep &&
              !_hasPin(_originStop, _inferredOrigin) &&
              _originPlace != null),
      removeDestinationPin:
          _destinationPin == _PinChoice.remove ||
          (_destinationPin == _PinChoice.keep &&
              !_hasPin(_destinationStop, _inferredDestination) &&
              _destinationPlace != null),
      retainInferredDestinationPin:
          _destinationPin == _PinChoice.keep && _inferredDestination != null,
    );
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
    }
  }

  Location? _inferredPlace(JourneyStop stop) =>
      stop.locationId == null &&
          stop.latitude == null &&
          stop.longitude == null &&
          stop.matchSavedPlace
      ? exactSavedPlaceMatch(widget.places, stop.name)
      : null;

  bool _hasPin(JourneyStop stop, Location? inferred) =>
      stop.locationId != null ||
      (stop.latitude != null && stop.longitude != null) ||
      inferred != null;

  void _pickOrigin(Location? place, {bool selected = false}) {
    setState(() {
      _originPlace = place;
      if (selected ||
          (place != null &&
              !_hasPin(_originStop, _inferredOrigin) &&
              _originPin != _PinChoice.remove)) {
        _originPin = _PinChoice.replace;
      } else if (place == null && _originPin == _PinChoice.replace) {
        _originPin = _PinChoice.keep;
      }
    });
  }

  void _pickDestination(Location? place, {bool selected = false}) {
    setState(() {
      _destinationPlace = place;
      if (selected ||
          (place != null &&
              !_hasPin(_destinationStop, _inferredDestination) &&
              _destinationPin != _PinChoice.remove)) {
        _destinationPin = _PinChoice.replace;
      } else if (place == null && _destinationPin == _PinChoice.replace) {
        _destinationPin = _PinChoice.keep;
      }
    });
  }

  Widget _pinChoices({
    required String endpoint,
    required bool hasPin,
    required Location? candidate,
    required _PinChoice choice,
    required ValueChanged<_PinChoice> onChanged,
  }) {
    if (!hasPin && candidate == null) return const SizedBox.shrink();
    return InputDecorator(
      decoration: InputDecoration(labelText: '$endpoint pin'),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<_PinChoice>(
          key: ValueKey('edit-journey-${endpoint.toLowerCase()}-pin'),
          value: choice,
          isExpanded: true,
          items: [
            DropdownMenuItem(
              value: _PinChoice.keep,
              child: Text(hasPin ? 'Keep current pin' : 'Keep unpinned'),
            ),
            if (candidate != null)
              DropdownMenuItem(
                value: _PinChoice.replace,
                child: Text(
                  hasPin
                      ? 'Replace with ${candidate.name}'
                      : 'Use ${candidate.name} pin',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const DropdownMenuItem(
              value: _PinChoice.remove,
              child: Text('Remove pin'),
            ),
          ],
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Edit journey', style: AppType.rowTitle(theme.colorScheme)),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('edit-journey-title'),
              controller: _title,
              decoration: const InputDecoration(
                labelText: 'Trip name (optional)',
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: AppSpacing.sm),
            PlaceAutocompleteField(
              key: const ValueKey('edit-journey-origin'),
              controller: _origin,
              label: 'Start',
              places: widget.places,
              decoration: InputDecoration(
                labelText: 'Start',
                errorText: _showErrors && _origin.text.trim().isEmpty
                    ? 'Enter a start'
                    : null,
              ),
              onChanged: (name) =>
                  _pickOrigin(exactSavedPlaceMatch(widget.places, name)),
              onSelected: (place) => _pickOrigin(place, selected: true),
            ),
            _pinChoices(
              endpoint: 'Start',
              hasPin: _hasPin(_originStop, _inferredOrigin),
              candidate: _originPlace,
              choice: _originPin,
              onChanged: (value) => setState(() => _originPin = value),
            ),
            const SizedBox(height: AppSpacing.sm),
            PlaceAutocompleteField(
              key: const ValueKey('edit-journey-destination'),
              controller: _destination,
              label: 'Destination',
              places: widget.places,
              decoration: InputDecoration(
                labelText: 'Destination',
                errorText: _showErrors && _destination.text.trim().isEmpty
                    ? 'Enter a destination'
                    : null,
              ),
              onChanged: (name) =>
                  _pickDestination(exactSavedPlaceMatch(widget.places, name)),
              onSelected: (place) => _pickDestination(place, selected: true),
            ),
            _pinChoices(
              endpoint: 'Destination',
              hasPin: _hasPin(_destinationStop, _inferredDestination),
              candidate: _destinationPlace,
              choice: _destinationPin,
              onChanged: (value) => setState(() => _destinationPin = value),
            ),
            if (_saveFailed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Could not save this journey. Try again.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              key: const ValueKey('edit-journey-save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:daily_companion/models/location.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Suggests saved places without moving the fields below it.
class PlaceAutocompleteField extends StatefulWidget {
  const PlaceAutocompleteField({
    super.key,
    required this.controller,
    required this.label,
    this.onUseCurrentLocation,
    this.onSelected,
    this.onChanged,
    this.focusNode,
    this.decoration,
    this.style,
    this.places,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback? onUseCurrentLocation;
  final ValueChanged<Location>? onSelected;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;
  final InputDecoration? decoration;
  final TextStyle? style;
  final Iterable<Location>? places;

  @override
  State<PlaceAutocompleteField> createState() => _PlaceAutocompleteFieldState();
}

class _PlaceAutocompleteFieldState extends State<PlaceAutocompleteField> {
  final FocusNode _localFocus = FocusNode();

  @override
  void dispose() {
    _localFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focus = widget.focusNode ?? _localFocus;
    return RawAutocomplete<Location>(
      textEditingController: widget.controller,
      focusNode: focus,
      displayStringForOption: (place) => place.name,
      optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
      onSelected: (place) {
        widget.onSelected?.call(place);
        focus.unfocus();
      },
      optionsBuilder: (value) {
        final needle = _placeKey(value.text);
        if (needle.isEmpty) return const [];
        final places =
            widget.places ?? context.read<LocationProvider?>()?.locations ?? [];
        final matches = places.where(
          (place) => _placeKey(place.name).contains(needle),
        );
        return [
          ...matches.where((place) => _placeKey(place.name) == needle),
          ...matches.where((place) => _placeKey(place.name) != needle),
        ];
      },
      fieldViewBuilder: (context, controller, focusNode, submit) => TextField(
        controller: controller,
        focusNode: focusNode,
        style: widget.style,
        decoration:
            widget.decoration ??
            InputDecoration(
              labelText: widget.label,
              suffixIcon: widget.onUseCurrentLocation == null
                  ? null
                  : IconButton(
                      tooltip: 'Use my current location',
                      icon: const Icon(Icons.my_location_rounded),
                      onPressed: widget.onUseCurrentLocation,
                    ),
            ),
        onChanged: widget.onChanged,
        onSubmitted: (_) => submit(),
      ),
      optionsViewBuilder: (context, select, options) {
        final places = options.toList(growable: false);
        final highlighted = AutocompleteHighlightedOption.of(context);
        return Material(
          elevation: 4,
          borderRadius: AppRadii.controlRadius,
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 192),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: places.length,
              itemBuilder: (context, index) {
                final place = places[index];
                final hasDuplicate = places.any(
                  (other) =>
                      other.id != place.id &&
                      _placeKey(other.name) == _placeKey(place.name),
                );
                return ListTile(
                  selected: index == highlighted,
                  title: Text(place.name),
                  subtitle: hasDuplicate
                      ? Text(
                          '${place.latitude.toStringAsFixed(5)}, '
                          '${place.longitude.toStringAsFixed(5)}',
                        )
                      : null,
                  onTap: () => select(place),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

String _placeKey(String name) => name.trim().toLowerCase();

/// Resolves typed text when it identifies a single saved place.
Location? exactSavedPlaceMatch(Iterable<Location> places, String name) {
  final key = _placeKey(name);
  if (key.isEmpty) return null;
  final matches = places.where((place) => _placeKey(place.name) == key);
  return matches.length == 1 ? matches.first : null;
}

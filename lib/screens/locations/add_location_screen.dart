import 'place_card_editor.dart';
import 'place_card_surface.dart';
import '../../providers/settings_provider.dart';
import '../map/offline_road_layer.dart';
import '../../services/nepal_roads.dart';
import '../../services/place_link_resolver.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/screens/map/map_tile_tone.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/location_settings.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_section.dart';

/// Add or edit a saved place.
///
/// A full screen rather than the dialog it replaced. The order is: a preview
/// of where this will be, what it is called, how to say where it is (paste a
/// link, use where you are, or type it), how close counts as arrival, and the
/// paint that helps you find it in the list.
///
/// The v3 rules that shape the form:
/// - Errors appear after the field has been touched or after Save, never on a
///   pristine screen (`AutovalidateMode.onUserInteraction`).
/// - The preview map is dimmed under a "Not set" label until a position
///   exists; the moment a link, a fix or typed coordinates arrive it is a map
///   again.
/// - The icon grid is a responsive 5–6 columns with the full set behind "More
///   icons".
/// - Notify distance is a slider, pinned to the product rule of 1–200 m.
class AddLocationScreen extends StatefulWidget {
  const AddLocationScreen({
    super.key,
    this.location,
    this.initialName,
    this.initialLatitude,
    this.initialLongitude,
  });

  /// Null to add a new place.
  final Location? location;
  final String? initialName;

  /// A position to open the form WITH, without editing anything.
  ///
  /// This is what makes "save the spot you keep spending at" possible. The
  /// coordinates are known — the app has them on four transactions already — so
  /// asking for them again is busywork, and the only thing the user actually has
  /// to supply is the name.
  ///
  /// SEPARATE FROM [location] ON PURPOSE. Pre-filling by passing a whole `Location`
  /// would flip the screen into edit mode, change the title to "Edit place", and
  /// route the save to `updateLocation` — so offering to save a new spot would
  /// overwrite whatever place happened to be constructed. Two parameters, two
  /// intents.
  final double? initialLatitude;
  final double? initialLongitude;

  static Future<bool?> show(
    BuildContext context, {
    Location? location,
    String? initialName,
    double? initialLatitude,
    double? initialLongitude,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddLocationScreen(
          location: location,
          initialName: initialName,
          initialLatitude: initialLatitude,
          initialLongitude: initialLongitude,
        ),
      ),
    );
  }

  @override
  State<AddLocationScreen> createState() => _AddLocationScreenState();
}

class _AddLocationScreenState extends State<AddLocationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _latitude;
  late final TextEditingController _longitude;
  late final TextEditingController _description;
  late final TextEditingController _link;

  /// The notify distance in metres.
  ///
  /// A slider, not a text field: the value has a hard floor and ceiling (1–200,
  /// owner decision in LOGIC_QUESTIONS §v3-1), and a control that can only
  /// produce a legal value cannot be given an illegal one. The 50 m default is
  /// `Location.defaultRadiusMeters`, so the form and the model cannot drift.
  late double _radiusMeters;

  late String _iconKey;
  Location? _style;
  Future<void> _designCard() async {
    final prior = _style ?? widget.location;
    final draft = Location(
      name: _name.text.trim().isEmpty ? 'New place' : _name.text.trim(),
      latitude: double.tryParse(_latitude.text) ?? 0,
      longitude: double.tryParse(_longitude.text) ?? 0,
      description: _description.text,
      icon: _iconKey,
      artwork: prior?.artwork ?? 'contours',
      color: prior?.color,
      artStrength: prior?.artStrength ?? .16,
      mirrorArtwork: prior?.mirrorArtwork ?? false,
      radiusMeters: _radiusMeters,
    );
    final styled = await choosePlaceCard(context, draft);
    if (styled != null && mounted) {
      setState(() {
        _style = styled;
        _iconKey = styled.icon ?? _iconKey;
      });
    }
  }

  String? _journeyId;
  bool _locating = false;
  String? _linkProblem;
  bool _resolving = false;
  String? _importedName;

  /// Whether the two coordinate fields are on screen.
  ///
  /// See [_openCoordinates] for what drives the default.
  bool _coordinatesOpen = false;

  /// Whether the icon picker shows the full grid or just its first row.
  ///
  /// See [_iconsOpen] for what drives the default.
  bool _iconsOpen = false;

  /// Resolves [_iconsOpen]'s default once the screen knows its width.
  bool _iconsResolved = false;

  bool get _isEditing => widget.location != null;

  /// The lowest notify distance the product allows.
  ///
  /// Not in the model: `Location` clamps to the same floor inline, and the
  /// slider is the only control that has to state the floor. Owner decision
  /// (LOGIC_QUESTIONS §v3-1): 1–200 m, not 50–200.
  static const double _minRadiusMeters = 1.0;

  /// The columns the picker uses at this width: 5 on a 360 phone, 6 when
  /// there is room for a sixth. Stated as a width rule rather than a fixed
  /// count so a small phone is not a cramped grid and a large one is not a
  /// short row with wasted edge.
  static int _columnsForWidth(double width) => width >= 400 ? 6 : 5;

  int _columns(BuildContext context) =>
      _columnsForWidth(MediaQuery.sizeOf(context).width);

  @override
  void initState() {
    super.initState();
    final existing = widget.location;
    final seededLat = existing?.latitude ?? widget.initialLatitude;
    final seededLng = existing?.longitude ?? widget.initialLongitude;
    _name = TextEditingController(
      text: existing?.name ?? widget.initialName ?? '',
    );
    _latitude = TextEditingController(
      text: seededLat == null ? '' : seededLat.toStringAsFixed(6),
    );
    _longitude = TextEditingController(
      text: seededLng == null ? '' : seededLng.toStringAsFixed(6),
    );
    _description = TextEditingController(text: existing?.description ?? '');
    _link = TextEditingController();
    _radiusMeters = existing?.radiusMeters ?? Location.defaultRadiusMeters;
    _iconKey = existing?.icon ?? PlaceIcons.defaultKey;
    _journeyId = existing?.journeyId;

    // The preview follows what is typed into the hidden coordinate fields
    // too: a fold is not a reason for the map to stay dim once numbers are
    // there.
    _latitude.addListener(_onCoordinatesChanged);
    _longitude.addListener(_onCoordinatesChanged);
    // The name drives the save button's enabled state, so its edits have to
    // rebuild the bar the same way the coordinates do.
    _name.addListener(_onFormChanged);

    // Coordinates are the two fields nobody types when a link or a GPS fix can
    // fill them, so a blank form starts with them hidden. Editing a place, or
    // arriving WITH coordinates (save-this-spot from a transaction), opens
    // them: a form that knows the numbers but hides them reads as if they
    // were never there.
    _coordinatesOpen = _isEditing || (seededLat != null && seededLng != null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_iconsResolved) return;
    _iconsResolved = true;
    // The picker starts expanded whenever the chosen icon is not in the first
    // row — an edit that hid the current choice would look like the choice was
    // lost. A place with no icon, or one in the first row, starts collapsed.
    final iconIndex = PlaceIcons.keys.indexOf(_iconKey);
    _iconsOpen = iconIndex < 0 || iconIndex >= _columns(context);
  }

  void _onCoordinatesChanged() {
    if (mounted) setState(() {});
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  /// Whether the form holds everything a place needs, by the SAME rules its
  /// validators state: a name and an in-range coordinate pair. The radius is a
  /// slider bounded to 1–200 m, so it cannot be invalid; the button only has
  /// to wait for the three typed facts.
  ///
  /// Only the BUTTON STATE is decided here. [_save] still runs the form's
  /// validators, so the rules themselves did not move.
  bool _saving = false;
  bool get _canSave =>
      !_saving &&
      !_resolving &&
      !_locating &&
      _name.text.trim().isNotEmpty &&
      _enteredPoint != null;

  @override
  void dispose() {
    _name.removeListener(_onFormChanged);
    _name.dispose();
    _latitude.removeListener(_onCoordinatesChanged);
    _longitude.removeListener(_onCoordinatesChanged);
    _latitude.dispose();
    _longitude.dispose();
    _description.dispose();
    _link.dispose();
    super.dispose();
  }

  /// The entered pair, or null when either field is empty or out of range.
  ///
  /// An out-of-range pair is not a location: the preview must stay dim rather
  /// than put a pin in the sea and claim the place exists.
  ({double latitude, double longitude})? get _enteredPoint {
    final latitude = double.tryParse(_latitude.text.trim());
    final longitude = double.tryParse(_longitude.text.trim());
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite) {
      return null;
    }
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;
    return (latitude: latitude, longitude: longitude);
  }

  Future<void> _applyLink() async {
    if (_resolving || _saving || _locating) return;
    final input = _link.text;
    final previous = (_latitude.text, _longitude.text);
    final short = PlaceLinkResolver.shortLink(input) != null;
    if (short) {
      setState(() {
        _resolving = true;
        _linkProblem = null;
      });
    }
    final parsed = await const PlaceLinkResolver().resolve(input);
    if (!mounted) return;
    if (short) setState(() => _resolving = false);
    if (_saving ||
        _link.text != input ||
        previous != (_latitude.text, _longitude.text)) {
      return;
    }
    if (parsed == null) {
      setState(() {
        _linkProblem = short
            ? 'Couldn’t open the link. Check your connection or paste coordinates.'
            : PlaceLinkParser.looksLikeALink(input)
            ? 'No pin found. Paste a dropped pin or coordinates.'
            : 'Paste a Maps link or coordinates.';
      });
      return;
    }
    setState(() {
      _linkProblem = null;
      _latitude.text = parsed.latitude.toStringAsFixed(6);
      _longitude.text = parsed.longitude.toStringAsFixed(6);
      // The link just filled the hidden fields, so hiding them again would
      // look like nothing happened. Opening them shows the user what arrived.
      _coordinatesOpen = true;
      // A link usually carries the place name, so take it rather than making
      // the user retype what they just pasted.
      final name = parsed.name;
      if (_name.text.trim().isEmpty || _name.text == _importedName) {
        _name.text = name ?? '';
        _importedName = name;
      }
    });
    AppHaptics.select();
  }

  Future<void> _useCurrentLocation() async {
    if (_saving || _locating || _resolving) return;
    final before = (_latitude.text, _longitude.text, _link.text);
    setState(() {
      _locating = true;
      _linkProblem = null;
    });
    final provider = context.read<LocationProvider>();
    await provider.updateCurrentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    // Keep edits made during the permission prompt or a slow GPS fix.
    if (before != (_latitude.text, _longitude.text, _link.text)) return;
    // The provider keeps its last fix for map continuity even after a timeout.
    final position = provider.status == LocationStatus.ready
        ? provider.currentPosition
        : null;
    if (position == null) {
      // When the only way forward is a permission the app cannot request again
      // (the user chose "don't ask again", or the phone's location toggle is
      // off), a bare error gives the user no next step. Background location
      // can only ever be granted here, so this is the one route to it.
      if (provider.needsSystemSettings) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(provider.error ?? 'Could not get a location fix.'),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => openAppSettingsForLocation(context),
            ),
          ),
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.error ?? 'Could not get a location fix.'),
        ),
      );
      return;
    }
    setState(() {
      _latitude.text = position.latitude.toStringAsFixed(6);
      _longitude.text = position.longitude.toStringAsFixed(6);
      // Same rule as a pasted link: the fix just arrived, show it.
      _coordinatesOpen = true;
    });
  }

  Future<void> _save() async {
    if (_saving || _locating || _resolving) return;
    if (!_formKey.currentState!.validate()) {
      // The validators of a FOLDED pair still ran (the fields stay mounted),
      // but their errors are offstage — a refusal the user cannot see reads as
      // a dead button. Opening the fold shows the "Needed" marks where they
      // belong, and the snackbar says what to do next. No save happens.
      if (!_coordinatesOpen && _enteredPoint == null) {
        setState(() => _coordinatesOpen = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Enter coordinates, paste a link or use your location.',
            ),
          ),
        );
      }
      return;
    }
    final provider = context.read<LocationProvider>();
    final journeys = context.read<JourneyProvider>();

    final location = Location(
      id: widget.location?.id,
      pinned: widget.location?.pinned ?? false,
      artwork: (_style ?? widget.location)?.artwork ?? 'contours',
      artStrength: (_style ?? widget.location)?.artStrength ?? .16,
      mirrorArtwork: (_style ?? widget.location)?.mirrorArtwork ?? false,
      color: (_style ?? widget.location)?.color,
      notificationsEnabled: widget.location?.notificationsEnabled ?? true,
      createdAt: widget.location?.createdAt,
      name: _name.text.trim(),
      latitude: double.parse(_latitude.text.trim()),
      longitude: double.parse(_longitude.text.trim()),
      description: _description.text.trim(),
      radiusMeters: _radiusMeters,
      // Editing preserves the trip exactly as it was; a new place joins the
      // active trip by default. Falling back to the active trip while editing
      // would silently re-file a place the user had deliberately left unfiled.
      journeyId: _isEditing
          ? _journeyId
          : (_journeyId ?? journeys.activeJourney?.id),
      icon: _iconKey,
    );

    setState(() => _saving = true);
    final saved = _isEditing
        ? await provider.updateLocation(location)
        : await provider.addLocation(location);
    if (!mounted) return;
    if (!saved) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t save this place. Try again.')),
      );
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final journeys = context.watch<JourneyProvider>().journeys;
    final point = _enteredPoint;
    final columns = _columns(context);
    // The Add place bar is a sibling, but the form still needs to end above it:
    // 48 for the button, the bar's own 16dp padding above and below, and the
    // device's bottom inset. Without this the icon grid's last row scrolls
    // flush against the bar.
    final saveBarExtent =
        48 + AppSpacing.md * 2 + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit place' : 'Add place')),
      body: Form(
        key: _formKey,
        // Errors after touch or Save. The folded coordinate pair stays mounted
        // (Visibility maintainState), so a Save still runs its validators —
        // the fold is a layout state, not a way to skip validation.
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          key: const ValueKey('place-form-scroll'),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            saveBarExtent,
          ),
          children: [
            // Edge-to-edge within the section, dimmed until a position exists.
            _PlacePreviewMap(
              latitude: point?.latitude,
              longitude: point?.longitude,
            ),
            const SizedBox(height: AppSpacing.lg),

            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Phewa Lake',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Give it a name' : null,
            ),
            const SizedBox(height: AppSpacing.lg),

            // The two awkward fields, so every way of avoiding typing them is
            // right here rather than scattered.
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _link,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (_) {
                    if (_linkProblem != null) {
                      setState(() => _linkProblem = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Paste a Google Maps link',
                    hintText: 'goo.gl/maps/… or maps.app.goo.gl/…',
                    errorText: _linkProblem,
                    errorMaxLines: 4,
                    suffixIcon: IconButton(
                      tooltip: 'Use the coordinates from this link',
                      icon: _resolving
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                semanticsLabel: 'Opening Maps link',
                              ),
                            )
                          : const Icon(Icons.link_rounded),
                      onPressed: _saving || _resolving || _locating
                          ? null
                          : _applyLink,
                    ),
                  ),
                  onSubmitted: (_) => _applyLink(),
                ),
                const SizedBox(height: AppSpacing.sm),
                // Flexible, not a bare Row child: a Row lays non-flex
                // children out with unbounded width, and at 1.3x the label
                // plus the icon is wider than a 360 phone. Flexible bounds the
                // button and lets its label ellipsize rather than overflow.
                Row(
                  children: [
                    Flexible(
                      child: AppButton.secondary(
                        key: const ValueKey('use-where-i-am'),
                        label: _locating
                            ? 'Finding location…'
                            : 'Use where I am',
                        icon: _locating ? null : Icons.my_location_rounded,
                        onPressed: _saving || _locating || _resolving
                            ? null
                            : _useCurrentLocation,
                      ),
                    ),
                  ],
                ),

                // The disclosure, not a permanently open pair of fields: the
                // coordinates are the fields most often filled by the controls
                // above, so a blank form keeps them folded and the action names
                // what opening it is for.
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    Flexible(
                      // IntrinsicWidth so the button is the width of its
                      // LABEL: the Ink would otherwise fill the Row and the
                      // label would read as centred under the form.
                      child: IntrinsicWidth(
                        child: AppButton.tertiary(
                          key: const ValueKey('toggle-coordinates'),
                          label: _coordinatesOpen
                              ? 'Hide coordinates'
                              : 'Enter coordinates',
                          onPressed: () => setState(
                            () => _coordinatesOpen = !_coordinatesOpen,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Visibility(
                  visible: _coordinatesOpen,
                  maintainState: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _latitude,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Latitude',
                            ),
                            validator: (v) {
                              final parsed = double.tryParse((v ?? '').trim());
                              if (parsed == null || !parsed.isFinite) {
                                return 'Needed';
                              }
                              if (parsed < -90 || parsed > 90) {
                                return '−90 to 90';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: TextFormField(
                            controller: _longitude,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Longitude',
                            ),
                            validator: (v) {
                              final parsed = double.tryParse((v ?? '').trim());
                              if (parsed == null || !parsed.isFinite) {
                                return 'Needed';
                              }
                              if (parsed < -180 || parsed > 180) {
                                return '−180 to 180';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),

            // Notify distance sits ABOVE the icon section on purpose: it is
            // the setting with consequences (when an alert fires and when a
            // journey stops), while the icon is paint.
            AppSection(
              title: 'Notify distance',
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: tokens.primary,
                          thumbColor: tokens.primary,
                          inactiveTrackColor: tokens.field,
                        ),
                        child: Slider(
                          key: const ValueKey('notify-distance'),
                          value: _radiusMeters.clamp(
                            _minRadiusMeters,
                            Location.maxRadiusMeters,
                          ),
                          min: _minRadiusMeters,
                          max: Location.maxRadiusMeters,
                          divisions:
                              (Location.maxRadiusMeters - _minRadiusMeters)
                                  .round(),
                          label: '${_radiusMeters.round()} m',
                          onChanged: (value) =>
                              setState(() => _radiusMeters = value),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    // The current value, in words as well as in the thumb's
                    // position: a slider alone cannot be read to the metre.
                    Text(
                      '${_radiusMeters.round()} m',
                      key: const ValueKey('notify-distance-value'),
                      style: AppType.rowTitle(scheme),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),

            AppSection(
              title: 'Icon',
              trailing: TextButton(
                key: const ValueKey('toggle-more-icons'),
                onPressed: () => setState(() => _iconsOpen = !_iconsOpen),
                child: Text(_iconsOpen ? 'Fewer icons' : 'More icons'),
              ),
              children: [
                // A grid rather than a dropdown: the whole point is to see the
                // options, and a menu of 28 icons hides all but one at a time.
                // One row is the default; the rest sit behind the text action.
                GridView.count(
                  key: const ValueKey('place-icon-grid'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: columns,
                  mainAxisSpacing: AppSpacing.xs,
                  crossAxisSpacing: AppSpacing.xs,
                  children: [
                    for (final key in _visibleIconKeys(columns))
                      _IconChoice(
                        iconKey: key,
                        selected: key == _iconKey,
                        onTap: () => setState(() => _iconKey = key),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (context.watch<SettingsProvider?>() != null) ...[
              ListTile(
                key: const ValueKey('place-card-choose'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.palette_outlined, color: scheme.primary),
                title: const Text('Place card'),
                subtitle: Text(
                  placePatterns[(_style ?? widget.location)?.artwork ??
                          'contours'] ??
                      'Custom design',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _designCard,
              ),
              const Divider(height: 20),
            ],
            AppSection(
              title: 'Details',
              children: [
                TextFormField(
                  controller: _description,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    hintText: 'Gate is on the north side',
                  ),
                ),
                if (journeys.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String?>(
                    initialValue: _journeyId,
                    decoration: const InputDecoration(labelText: 'Trip'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Not part of a trip'),
                      ),
                      for (final j in journeys)
                        DropdownMenuItem<String?>(
                          value: j.id,
                          child: Text(
                            j.destination.isEmpty ? 'Trip' : j.destination,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _journeyId = v),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: SizedBox(
            width: double.infinity,
            child: AppButton.primary(
              key: const ValueKey('save-place'),
              label: _saving
                  ? 'Saving…'
                  : _isEditing
                  ? 'Save changes'
                  : 'Add place',
              icon: _isEditing ? Icons.check_rounded : Icons.add_rounded,
              // Disabled until the form could actually be saved: a button
              // that always looks live and then refuses is a dead end.
              onPressed: _canSave ? _save : null,
            ),
          ),
        ),
      ),
    );
  }

  /// The icon keys the picker currently shows.
  ///
  /// Collapsed is one row. The selected icon is ALWAYS among them: choosing an
  /// icon and then collapsing the grid must not look like the choice was
  /// dropped, so a selected icon beyond the first row is appended (and wraps
  /// onto its own row) rather than hidden.
  List<String> _visibleIconKeys(int columns) {
    if (_iconsOpen) return PlaceIcons.keys;
    final firstRow = PlaceIcons.keys.take(columns).toList();
    if (!firstRow.contains(_iconKey)) firstRow.add(_iconKey);
    return firstRow;
  }
}

/// The map preview, dimmed under "Not set" until there is a position.
class _PlacePreviewMap extends StatelessWidget {
  const _PlacePreviewMap({this.latitude, this.longitude});

  final double? latitude;
  final double? longitude;

  /// The fallback centre while nothing is set. The map is still drawn — a
  /// blank grey rectangle would say "broken", not "not set yet" — but it is
  /// under a dimmed overlay with the label that answers the question.
  static const _fallbackCentre = LatLng(27.7172, 85.3240);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final isSet = latitude != null && longitude != null;
    final point = isSet ? LatLng(latitude!, longitude!) : _fallbackCentre;
    final tileWrapper = MapTileTone.tileWrapperFor(scheme.brightness);

    return ClipRRect(
      borderRadius: AppRadii.surfaceRadius,
      child: SizedBox(
        height: 180,
        child: Stack(
          children: [
            FlutterMap(
              key: ValueKey('place-map-${latitude ?? 'x'},${longitude ?? 'x'}'),
              options: MapOptions(
                initialCenter: point,
                initialZoom: 14,
                backgroundColor: tokens.field,
              ),
              children: [
                if (NepalRoads.covers(point))
                  OfflineRoadLayer(
                    compact: true,
                    key: tileWrapper == null
                        ? null
                        : const ValueKey('place-map-tile-filter'),
                  )
                else
                  TileLayer(
                    // Marked only when the dark tone is on, so the light page's
                    // raw tiles are distinguishable from a filtered layer.
                    key: tileWrapper == null
                        ? null
                        : const ValueKey('place-map-tile-filter'),
                    // Same per-tile treatment as the full Map screen: the OSM
                    // source stays, only the colour is mapped into the theme.
                    tileBuilder: tileWrapper == null
                        ? null
                        : (context, tile, image) => tileWrapper(tile),
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.tbrnsb.daily_companion',
                  ),
                if (isSet)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: point,
                        width: 34,
                        height: 34,
                        child: Icon(
                          Icons.location_pin,
                          size: 34,
                          color: tokens.primary,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (!isSet)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    key: const ValueKey('map-not-set'),
                    color: tokens.card.withValues(alpha: 0.72),
                    child: Center(
                      child: Text('Not set', style: AppType.rowTitle(scheme)),
                    ),
                  ),
                ),
              ),
            // The attribution stays, set or not: OpenStreetMap's terms do not
            // stop applying because the coordinates are missing.
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                color: tokens.card.withValues(alpha: 0.85),
                child: Text(
                  isSet
                      ? '${latitude!.toStringAsFixed(4)}, '
                            '${longitude!.toStringAsFixed(4)}\n'
                            '© OpenStreetMap'
                      : '© OpenStreetMap',
                  style: AppType.meta(scheme),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({
    required this.iconKey,
    required this.selected,
    required this.onTap,
  });

  /// The stored icon key.
  ///
  /// Named `iconKey` and not `key`: a `String` field called `key` is an
  /// invalid override of `Widget.key`, which is a `Key?`.
  final String iconKey;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final icon = PlaceIcons.resolve(iconKey);

    return Semantics(
      // A stable identity for this cell, so selection state can be read back
      // rather than inferred from pixel colours.
      key: ValueKey('place-icon-$iconKey'),
      button: true,
      selected: selected,
      label: iconKey,
      child: Material(
        color: tokens.field,
        borderRadius: AppRadii.controlRadius,
        child: InkWell(
          borderRadius: AppRadii.controlRadius,
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: AppRadii.controlRadius,
              border: Border.all(
                color: selected ? tokens.primary : tokens.cardBorder,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Icon(
              icon,
              size: 20,
              color: selected ? tokens.primary : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

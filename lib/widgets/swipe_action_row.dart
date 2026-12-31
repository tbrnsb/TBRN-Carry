import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/design_roles.dart';

/// A row with a right-to-left swipe tray and a press-and-hold actions menu.
///
/// The tray is part of the row rather than a route or a menu, because the three
/// actions are about the record under the thumb and a swipe is how a ledger row
/// is asked what can be done to it. The row translates roughly half its width —
/// three 64dp actions — so the reading line and the amount are still in view
/// while the actions are offered.
///
/// ONLY RIGHT-TO-LEFT. A left-to-right drag is not the row's gesture: it belongs
/// to the ledger, whose swipe moves to the previous filter. The custom
/// recognizer below is what makes the row refuse it so the ancestor can win.
///
/// A drag past the delete threshold acts immediately instead of opening the
/// tray. That is deliberate: a long swipe is a decision, and opening a tray the
/// user was not reaching for would make the gesture feel unresponsive.
///
/// Vertical scrolling is untouched: only horizontal drags are claimed, so the
/// surrounding list keeps its vertical gesture.
class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.id,
    required this.title,
    required this.child,
    required this.onDetail,
    required this.onArchive,
    required this.onDelete,
    this.onMenuDelete,
    this.extraActions = const [],
    this.trailing,
  });

  /// The transaction id, used in the tray's ValueKeys so a test can tell rows
  /// apart in a list.
  final String id;

  final String title;
  final Widget child;
  final VoidCallback onDetail;
  final VoidCallback onArchive;
  final VoidCallback onDelete;
  final VoidCallback? onMenuDelete;
  final List<({String label, VoidCallback onSelected})> extraActions;
  final Widget? trailing;

  /// One action's width. Three of these is the row's half-width on a phone.
  static const double actionWidth = 64;

  /// How far past the full tray a drag must go before it counts as a delete.
  static const double deleteFraction = 0.75;

  /// The velocity at which a flick snaps the tray open, in logical pixels per
  /// second.
  static const double _flingVelocity = 300;

  /// Which row's tray is open, if any.
  ///
  /// ONE at a time. A static notifier rather than an InheritedWidget because a
  /// tray has no screen-level owner: every row needs to hear that another row
  /// opened, and the Transactions screen needs one call to dismiss whichever
  /// row is open when a tap lands outside it.
  static final ValueNotifier<String?> openRowId = ValueNotifier<String?>(null);

  /// Closes whichever row has its tray open. Safe when none is.
  static void closeOpenRow() => openRowId.value = null;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow> {
  /// How far the row is translated left; 0 is closed, negative is open.
  double _offset = 0;

  /// The raw horizontal distance of the current drag, before the visual offset
  /// is bounded. Delete is judged on this, so a flick past the tray still
  /// counts even though the row cannot translate further than the tray.
  double _dragDistance = 0;

  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    SwipeActionRow.openRowId.addListener(_onOpenRowChanged);
  }

  @override
  void dispose() {
    SwipeActionRow.openRowId.removeListener(_onOpenRowChanged);
    super.dispose();
  }

  /// Another row opened (or the screen dismissed the tray): close this one.
  void _onOpenRowChanged() {
    if (SwipeActionRow.openRowId.value == widget.id) return;
    if (_offset == 0) return;
    setState(() {
      _dragging = false;
      _dragDistance = 0;
      _offset = 0;
    });
  }

  double _trayWidth(double width) =>
      math.min(SwipeActionRow.actionWidth * 3, width * 0.7);

  bool get _isOpen => _offset != 0;

  void _onDragStart(DragStartDetails details) {
    setState(() {
      _dragging = true;
      _dragDistance = 0;
    });
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final width = context.size?.width ?? 0;
    final trayWidth = _trayWidth(width);
    // A little past the tray, so the row visibly gives during an over-drag
    // without leaving a hole the width of the screen.
    final limit = trayWidth * 1.15;
    setState(() {
      _dragDistance += details.delta.dx;
      _offset = _dragDistance.clamp(-limit, 0);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final width = context.size?.width ?? 0;
    final velocity = details.primaryVelocity ?? 0;

    // A quick flick reveals actions. Only distance can trigger deletion.
    if (width > 0 && _dragDistance <= -width * SwipeActionRow.deleteFraction) {
      AppHaptics.destructive();
      _close();
      widget.onDelete();
      return;
    }

    final trayWidth = _trayWidth(width);
    final shouldOpen =
        _dragDistance <= -trayWidth * 0.35 ||
        velocity < -SwipeActionRow._flingVelocity;
    if (shouldOpen) AppHaptics.select();
    setState(() {
      _dragging = false;
      _offset = shouldOpen ? -trayWidth : 0;
    });
    _syncOpenRow(shouldOpen);
  }

  void _close() {
    if (!mounted) return;
    setState(() {
      _dragging = false;
      _dragDistance = 0;
      _offset = 0;
    });
    if (SwipeActionRow.openRowId.value == widget.id) {
      SwipeActionRow.openRowId.value = null;
    }
  }

  void _run(VoidCallback action) {
    AppHaptics.tap();
    _close();
    action();
  }

  List<({String label, VoidCallback onSelected})> get _menuActions => [
    (label: 'Details', onSelected: widget.onDetail),
    ...widget.extraActions,
    (label: 'Archive', onSelected: widget.onArchive),
    (label: 'Delete', onSelected: widget.onMenuDelete ?? widget.onDelete),
  ];

  Future<void> _showActions() async {
    SwipeActionRow.closeOpenRow();
    AppHaptics.tap();
    final overlay = Navigator.of(context).overlay!.context;
    final overlayBox = overlay.findRenderObject()! as RenderBox;
    final row = context.findRenderObject()! as RenderBox;
    final origin = row.localToGlobal(
      row.size.centerLeft(Offset.zero),
      ancestor: overlayBox,
    );
    final action = await showMenu<VoidCallback>(
      context: context,
      semanticLabel: 'Actions for ${widget.title}',
      position: RelativeRect.fromSize(
        Rect.fromPoints(origin, origin),
        overlayBox.size,
      ),
      items: [
        for (final action in _menuActions)
          PopupMenuItem(value: action.onSelected, child: Text(action.label)),
      ],
    );
    if (mounted && action != null) _run(action);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final trayWidth = _trayWidth(width);

        Widget content = MergeSemantics(
          child: Semantics(
            onLongPress: _showActions,
            customSemanticsActions: {
              for (final action in _menuActions)
                CustomSemanticsAction(label: action.label): () =>
                    _run(action.onSelected),
            },
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onLongPress: _showActions,
              onSecondaryTap: _showActions,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                      _showActions,
                },
                child: widget.child,
              ),
            ),
          ),
        );
        final trailing = widget.trailing;
        if (trailing != null) {
          content = Row(
            children: [
              Expanded(child: content),
              trailing,
            ],
          );
        }
        if (_isOpen) {
          // Tapping the row itself closes the tray instead of opening the
          // detail route: the next tap after revealing actions should dismiss
          // them. The overlay covers the row only, so the actions stay tappable.
          content = Stack(
            fit: StackFit.passthrough,
            children: [
              ExcludeSemantics(child: content),
              Positioned.fill(
                child: Semantics(
                  label: 'Close actions for ${widget.title}',
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _close,
                  ),
                ),
              ),
            ],
          );
        }

        return ClipRect(
          child: RawGestureDetector(
            key: ValueKey('swipe-row-${widget.id}'),
            behavior: HitTestBehavior.opaque,
            gestures: {
              _LeftwardHorizontalDragGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    _LeftwardHorizontalDragGestureRecognizer
                  >(
                    () => _LeftwardHorizontalDragGestureRecognizer(
                      debugOwner: this,
                    ),
                    (recognizer) {
                      recognizer
                        ..onStart = _onDragStart
                        ..onUpdate = _onDragUpdate
                        ..onEnd = _onDragEnd
                        ..onCancel = _settleWithoutVelocity;
                    },
                  ),
            },
            child: Stack(
              children: [
                if (_offset < 0)
                  Positioned(
                    top: 0,
                    right: 0,
                    bottom: 0,
                    width: trayWidth,
                    child: _tray(context, trayWidth),
                  ),
                AnimatedContainer(
                  key: ValueKey('swipe-content-${widget.id}'),
                  duration: _dragging || MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  transform: Matrix4.translationValues(_offset, 0, 0),
                  child: content,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _settleWithoutVelocity() {
    final width = context.size?.width ?? 0;
    final trayWidth = _trayWidth(width);
    final shouldOpen = _dragDistance <= -trayWidth * 0.35;
    setState(() {
      _dragging = false;
      _offset = shouldOpen ? -trayWidth : 0;
    });
    _syncOpenRow(shouldOpen);
  }

  /// Publishes this row as the one open tray, or clears it.
  void _syncOpenRow(bool open) {
    if (open) {
      SwipeActionRow.openRowId.value = widget.id;
    } else if (SwipeActionRow.openRowId.value == widget.id) {
      SwipeActionRow.openRowId.value = null;
    }
  }

  Widget _tray(BuildContext context, double trayWidth) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);
    final actionWidth = trayWidth / 3;

    return Row(
      children: [
        _SwipeAction(
          key: ValueKey('swipe-action-detail-${widget.id}'),
          width: actionWidth,
          icon: Icons.info_outline_rounded,
          label: 'Detail',
          background: roles.surface2,
          foreground: roles.text,
          onTap: () => _run(widget.onDetail),
        ),
        _SwipeAction(
          key: ValueKey('swipe-action-archive-${widget.id}'),
          width: actionWidth,
          icon: Icons.archive_outlined,
          label: 'Archive',
          background: scheme.primaryContainer,
          foreground: scheme.onPrimaryContainer,
          onTap: () => _run(widget.onArchive),
        ),
        _SwipeAction(
          key: ValueKey('swipe-action-delete-${widget.id}'),
          width: actionWidth,
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
          background: scheme.error,
          foreground: scheme.onError,
          onTap: () => _run(widget.onDelete),
        ),
      ],
    );
  }
}

/// A horizontal drag recognizer that only accepts a right-to-left drag.
///
/// The ordinary recognizer accepts either direction, so a row would swallow a
/// left-to-right drag that may belong to a horizontal surface above it. Staying
/// "possible" on rightward movement leaves the arena open — while a leftward
/// drag is claimed here and opens the tray.
class _LeftwardHorizontalDragGestureRecognizer
    extends HorizontalDragGestureRecognizer {
  _LeftwardHorizontalDragGestureRecognizer({super.debugOwner});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final slop = computeHitSlop(pointerDeviceKind, gestureSettings);
    return globalDistanceMoved < -slop;
  }
}

class _SwipeAction extends StatelessWidget {
  const _SwipeAction({
    super.key,
    required this.width,
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final double width;
  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
        child: Material(
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          color: background,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: foreground),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

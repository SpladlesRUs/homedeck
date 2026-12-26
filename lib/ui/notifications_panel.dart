import 'dart:io';

import 'package:flutter/rendering.dart';

import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state copy.
const String kNotificationsEmptyCopy = 'No notifications';

/// Icon per notification kind.
IconData notificationIcon(NotificationKind kind) => switch (kind) {
  NotificationKind.gamesAdded => Icons.library_add_rounded,
  NotificationKind.gameRemoved => Icons.delete_outline_rounded,
  NotificationKind.launchFailed => Icons.error_outline_rounded,
  NotificationKind.scanError => Icons.sync_problem_rounded,
  NotificationKind.setupError => Icons.build_circle_outlined,
  NotificationKind.achievementUnlocked => Icons.emoji_events_rounded,
};

Color _accentFor(NotificationKind kind) => switch (kind) {
  NotificationKind.gamesAdded => HomeDeckColors.cyan,
  NotificationKind.achievementUnlocked => const Color(0xFFFFC857),
  NotificationKind.gameRemoved => HomeDeckColors.muted,
  NotificationKind.launchFailed ||
  NotificationKind.scanError ||
  NotificationKind.setupError => const Color(0xFFFF7A7A),
};

/// RT-style Notifications slide-over (M83): local events HomeDeck saw,
/// newest first, with time and an icon or the game's art.
///
/// [focus] is HomeScreen's D-pad row: `0..entries.length-1` a notification,
/// `entries.length` the "Clear all" button. A ([onActivate]) opens the
/// related place, X ([onDismiss]) removes one row, B closes. Pointer taps
/// do the same. The panel never opens by itself.
class NotificationsPanel extends StatelessWidget {
  const NotificationsPanel({
    super.key,
    required this.scale,
    required this.onClear,
    required this.onClose,
    this.entries = const [],
    this.focus = 0,
    this.fresh = const {},
    this.now,
    this.artFor,
    this.onActivate,
    this.onDismiss,
  });

  final double scale;
  final List<HomeDeckNotification> entries;
  final int focus;

  /// Ids that were unread when the panel opened: bold with a dot.
  final Set<String> fresh;

  /// Clock for the row times (defaults to now).
  final DateTime? now;

  /// Cover art for a row (first game with art), or null for the icon.
  final File? Function(HomeDeckNotification entry)? artFor;
  final ValueChanged<int>? onActivate;
  final ValueChanged<int>? onDismiss;
  final VoidCallback onClear;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final clearFocused = entries.isNotEmpty && focus == entries.length;
    // Let enlarged text use more of the window before wrapping the fixed
    // header/footer into the list's height. Parent constraints cap the width.
    final textScale =
        (MediaQuery.textScalerOf(context).scale(22 * scale) / (22 * scale))
            .clamp(1.0, double.infinity);
    return Actions(
      actions: {
        DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
          onInvoke: (_) {
            onClose();
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: Colors.black.withValues(alpha: 0.45),
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 440 * scale * textScale,
                minWidth: 320 * scale,
              ),
              child: Material(
                key: const Key('notifications-panel'),
                color: const Color(0xFF1B2433),
                elevation: 8,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.horizontal(
                    left: Radius.circular(24),
                  ),
                  side: BorderSide(color: HomeDeckColors.cyan, width: 2),
                ),
                child: SafeArea(
                  child: Padding(
                    // Reserve list height as enlarged text consumes chrome
                    // height, preserving the delivered text scale.
                    padding: EdgeInsets.fromLTRB(
                      22 * scale,
                      20 * scale / textScale,
                      22 * scale,
                      18 * scale / textScale,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Notifications',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('notifications-close'),
                              button: true,
                              label: 'Close notifications',
                              onTap: onClose,
                              child: GestureDetector(
                                onTap: onClose,
                                child: Text(
                                  'Close · B',
                                  style: TextStyle(
                                    color: HomeDeckColors.muted,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13 * scale,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 16 * scale),
                        Expanded(
                          child: entries.isEmpty
                              ? Center(
                                  child: Text(
                                    kNotificationsEmptyCopy,
                                    style: TextStyle(
                                      color: HomeDeckColors.muted,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15 * scale,
                                    ),
                                  ),
                                )
                              : _NotificationList(
                                  entries: entries,
                                  focus: focus,
                                  fresh: fresh,
                                  scale: scale,
                                  now: now ?? DateTime.now(),
                                  artFor: artFor,
                                  onActivate: onActivate,
                                  onDismiss: onDismiss,
                                ),
                        ),
                        if (entries.isNotEmpty) ...[
                          SizedBox(height: 8 * scale),
                          Text(
                            'A open · X dismiss · B close',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 12 * scale,
                            ),
                          ),
                        ],
                        SizedBox(height: 12 * scale),
                        Semantics(
                          key: const Key('notifications-clear'),
                          button: true,
                          selected: clearFocused,
                          label: 'Clear all notifications',
                          onTap: onClear,
                          child: GestureDetector(
                            onTap: onClear,
                            child: AnimatedContainer(
                              key: clearFocused
                                  ? const Key('notifications-clear-focus')
                                  : null,
                              duration: const Duration(milliseconds: 120),
                              padding: EdgeInsets.symmetric(
                                vertical: 12 * scale,
                              ),
                              decoration: BoxDecoration(
                                color: clearFocused
                                    ? HomeDeckColors.cyan.withValues(
                                        alpha: 0.35,
                                      )
                                    : const Color(0x3322D3EE),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: clearFocused
                                      ? HomeDeckColors.cyan
                                      : HomeDeckColors.cyan.withValues(
                                          alpha: 0.5,
                                        ),
                                  width: clearFocused ? 2 : 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Clear all',
                                style: TextStyle(
                                  color: HomeDeckColors.cyan,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14 * scale,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationList extends StatefulWidget {
  const _NotificationList({
    required this.entries,
    required this.focus,
    required this.scale,
    required this.now,
    this.fresh = const {},
    this.artFor,
    this.onActivate,
    this.onDismiss,
  });

  final List<HomeDeckNotification> entries;
  final int focus;
  final Set<String> fresh;
  final double scale;
  final DateTime now;
  final File? Function(HomeDeckNotification entry)? artFor;
  final ValueChanged<int>? onActivate;
  final ValueChanged<int>? onDismiss;

  @override
  State<_NotificationList> createState() => _NotificationListState();
}

class _NotificationListState extends State<_NotificationList> {
  final _keys = <String, GlobalKey>{};

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  Size? _viewportSize;
  TextScaler? _textScaler;
  bool _revealScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    if (_viewportSize != size || _textScaler != textScaler) {
      _viewportSize = size;
      _textScaler = textScaler;
      _scheduleReveal();
    }
  }

  void _scheduleReveal() {
    if (_revealScheduled) return;
    _revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (!mounted ||
          widget.focus < 0 ||
          widget.focus >= widget.entries.length) {
        return;
      }
      // Read the latest selection after layout, including rapid updates or
      // dismissal of the previously selected entry.
      final rowContext = _keys[widget.entries[widget.focus].id]?.currentContext;
      if (rowContext != null && rowContext.mounted) {
        Scrollable.ensureVisible(rowContext, alignment: 0.5);
      }
    });
  }

  @override
  void didUpdateWidget(covariant _NotificationList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _keys.removeWhere(
      (id, _) => !widget.entries.any((entry) => entry.id == id),
    );
    final oldId =
        oldWidget.focus >= 0 && oldWidget.focus < oldWidget.entries.length
        ? oldWidget.entries[oldWidget.focus].id
        : null;
    final newId = widget.focus >= 0 && widget.focus < widget.entries.length
        ? widget.entries[widget.focus].id
        : null;
    if (oldWidget.focus != widget.focus ||
        oldWidget.scale != widget.scale ||
        oldId != newId) {
      _scheduleReveal();
    }
  }

  double _retainedOffset(ScrollMetrics position) {
    if (widget.focus < 0 || widget.focus >= widget.entries.length) {
      return position.pixels;
    }
    final row = _keys[widget.entries[widget.focus].id]?.currentContext
        ?.findRenderObject();
    if (row is! _NotificationGeometryBox || !row.hasSize) {
      return position.pixels;
    }
    final viewport = RenderAbstractViewport.of(row);
    final top = viewport.getOffsetToReveal(row, 0, rect: row.bounds).offset;
    final bottom = viewport.getOffsetToReveal(row, 1, rect: row.bounds).offset;
    if (bottom > top) return position.pixels;
    return position.pixels.clamp(bottom, top);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: _RetainNotificationSelection(offsetFor: _retainedOffset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < widget.entries.length; index++)
            _NotificationGeometry(
              key: _keyFor(widget.entries[index].id),
              child: _NotificationRow(
                index: index,
                entry: widget.entries[index],
                focused: index == widget.focus,
                fresh:
                    widget.fresh.contains(widget.entries[index].id) ||
                    !widget.entries[index].read,
                scale: widget.scale,
                time: notificationTimeLabel(
                  widget.entries[index].at,
                  widget.now,
                ),
                art: widget.artFor?.call(widget.entries[index]),
                onTap: widget.onActivate == null
                    ? null
                    : () => widget.onActivate!(index),
                onDismiss: widget.onDismiss == null
                    ? null
                    : () => widget.onDismiss!(index),
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationGeometry extends SingleChildRenderObjectWidget {
  const _NotificationGeometry({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _NotificationGeometryBox();
}

class _NotificationGeometryBox extends RenderProxyBox {
  Rect bounds = Rect.zero;

  @override
  void performLayout() {
    super.performLayout();
    // Capture during our own layout, where reading size is permitted.
    bounds = Offset.zero & size;
  }
}

/// Correct during viewport layout, before paint, even when a resize arrives
/// while the scroll position is already being corrected or is out of range.
/// Default range-maintaining physics can defer those cases to a ballistic
/// activity, leaving the selected row clipped until that activity finishes.
class _RetainNotificationSelection extends ScrollPhysics {
  const _RetainNotificationSelection({required this.offsetFor, super.parent});

  final double Function(ScrollMetrics) offsetFor;

  @override
  _RetainNotificationSelection applyTo(ScrollPhysics? ancestor) =>
      _RetainNotificationSelection(
        offsetFor: offsetFor,
        parent: buildParent(ancestor),
      );

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) =>
      offsetFor(newPosition)
          .clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent);
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.index,
    required this.entry,
    required this.focused,
    required this.scale,
    required this.time,
    this.fresh = false,
    this.art,
    this.onTap,
    this.onDismiss,
  });

  final int index;
  final HomeDeckNotification entry;
  final bool focused;
  final bool fresh;
  final double scale;
  final String time;
  final File? art;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final side = 52 * scale;
    final accent = _accentFor(entry.kind);
    final iconFace = Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Icon(
        notificationIcon(entry.kind),
        key: Key('notification-icon-$index'),
        color: accent,
        size: 26 * scale,
      ),
    );
    final file = art;
    final picture = file == null
        ? iconFace
        : Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: side,
                  height: side,
                  child: Image(
                    key: Key('notification-art-$index'),
                    image: artImage(file, width: tileCoverDecodeWidth),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => iconFace,
                  ),
                ),
              ),
              Positioned(
                right: -4 * scale,
                bottom: -4 * scale,
                child: Container(
                  padding: EdgeInsets.all(2 * scale),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1B2433),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    notificationIcon(entry.kind),
                    color: accent,
                    size: 16 * scale,
                  ),
                ),
              ),
            ],
          );
    return Semantics(
      key: Key('notification-row-$index'),
      button: true,
      selected: focused,
      label: entry.detail.isEmpty
          ? entry.title
          : '${entry.title}. ${entry.detail}',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          key: focused ? const Key('notification-focus') : null,
          duration: const Duration(milliseconds: 120),
          margin: EdgeInsets.symmetric(vertical: 4 * scale),
          padding: EdgeInsets.all(8 * scale),
          decoration: BoxDecoration(
            color: focused
                ? HomeDeckColors.cyan.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: focused ? HomeDeckColors.cyan : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              picture,
              SizedBox(width: 14 * scale),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (fresh) ...[
                          Container(
                            key: Key('notification-new-$index'),
                            width: 8 * scale,
                            height: 8 * scale,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: 6 * scale),
                        ],
                        Expanded(
                          child: Text(
                            entry.title,
                            key: Key('notification-title-$index'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: fresh
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(width: 8 * scale),
                        Text(
                          time,
                          key: Key('notification-time-$index'),
                          style: TextStyle(
                            color: HomeDeckColors.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 12 * scale,
                          ),
                        ),
                      ],
                    ),
                    if (entry.detail.isNotEmpty) ...[
                      SizedBox(height: 4 * scale),
                      Text(
                        entry.detail,
                        key: Key('notification-detail-$index'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: HomeDeckColors.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 13 * scale,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onDismiss != null) ...[
                SizedBox(width: 6 * scale),
                Semantics(
                  key: Key('notification-dismiss-$index'),
                  button: true,
                  label: 'Dismiss',
                  onTap: onDismiss,
                  child: GestureDetector(
                    onTap: onDismiss,
                    child: Padding(
                      padding: EdgeInsets.all(4 * scale),
                      child: Icon(
                        Icons.close_rounded,
                        color: focused ? Colors.white : HomeDeckColors.muted,
                        size: 18 * scale,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

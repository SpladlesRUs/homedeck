import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// M79 Home edit mode: the banner and the small edit bar above Home.
///
/// No traversal of its own: `HomeScreen` owns [focusedIndex] (D-pad) and
/// runs [onTap] for A, a mouse click or a touch.
class HomeEditBar extends StatelessWidget {
  const HomeEditBar({
    super.key,
    required this.metrics,
    required this.items,
    required this.focusedIndex,
    required this.picked,
    required this.standard,
    required this.onTap,
    this.message,
  });

  final HomeDeckMetrics metrics;

  /// Row ids: `done`, `remove`, `media`, `add-page`, `remove-page`, `layout`.
  final List<String> items;
  final int? focusedIndex;

  /// A tile is being carried (the banner explains drop / cancel).
  final bool picked;

  /// Standard layout (Move and pages exist).
  final bool standard;
  final ValueChanged<String> onTap;

  /// Last edit feedback ("Only an empty page can be removed."), if any.
  final String? message;

  static const _labels = <String, (String, IconData)>{
    'done': ('Done', Icons.check_rounded),
    'remove': ('Remove (X)', Icons.remove_circle_outline_rounded),
    'media': ('Media (Y)', Icons.image_outlined),
    'add-page': ('Add page', Icons.add_box_outlined),
    'remove-page': ('Remove page', Icons.indeterminate_check_box_outlined),
    'layout': ('Layout', Icons.view_quilt_outlined),
  };

  @override
  Widget build(BuildContext context) {
    final theme = AppearanceScope.of(context);
    final scale = metrics.scale;
    final banner = picked
        ? 'Moving  ·  D-pad / LB RB to move  ·  A: drop  ·  B: cancel'
        : standard
        ? 'Editing Home — A: pick up / B: done'
        : 'Editing Home — X: remove / Y: media / B: done';
    return Padding(
      key: const Key('home-edit-bar'),
      padding: EdgeInsets.fromLTRB(16 * scale, 2 * scale, 16 * scale, 4 * scale),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            banner,
            // `move-mode-hint` kept for the tile-menu Move path (pre-M79).
            key: Key(picked ? 'move-mode-hint' : 'home-edit-banner'),
            style: TextStyle(
              color: theme.accent,
              fontWeight: FontWeight.w800,
              fontSize: 14 * scale,
            ),
          ),
          if (message != null)
            Padding(
              padding: EdgeInsets.only(top: 2 * scale),
              child: Text(
                message!,
                key: const Key('home-edit-message'),
                style: TextStyle(
                  color: HomeDeckColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 12 * scale,
                ),
              ),
            ),
          SizedBox(height: 6 * scale),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8 * scale,
            runSpacing: 6 * scale,
            children: [
              for (var i = 0; i < items.length; i++)
                _EditChip(
                  id: items[i],
                  label: _labels[items[i]]?.$1 ?? items[i],
                  icon: _labels[items[i]]?.$2 ?? Icons.circle_outlined,
                  focused: focusedIndex == i,
                  accent: theme.accent,
                  scale: scale,
                  onTap: () => onTap(items[i]),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditChip extends StatelessWidget {
  const _EditChip({
    required this.id,
    required this.label,
    required this.icon,
    required this.focused,
    required this.accent,
    required this.scale,
    required this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool focused;
  final Color accent;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: Key('home-edit-$id'),
      button: true,
      label: label,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: focused ? const Key('home-edit-bar-focus') : null,
          padding: EdgeInsets.symmetric(
            horizontal: 12 * scale,
            vertical: 6 * scale,
          ),
          decoration: BoxDecoration(
            color: focused ? accent.withValues(alpha: 0.28) : HomeDeckColors.pill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: focused ? accent : const Color(0x33FFFFFF),
              width: focused ? 2.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16 * scale, color: Colors.white),
              SizedBox(width: 6 * scale),
              Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13 * scale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// M79 pencil on the Home top bar. Filled while edit mode is on; ringed
/// while the D-pad has it.
class HomeEditButton extends StatelessWidget {
  const HomeEditButton({
    super.key,
    required this.metrics,
    required this.active,
    required this.focused,
    required this.onTap,
  });

  final HomeDeckMetrics metrics;
  final bool active;
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppearanceScope.of(context).accent;
    final size = 34 * metrics.scale;
    return Semantics(
      key: const Key('home-edit-button'),
      button: true,
      selected: active,
      label: active ? 'Done editing Home' : 'Edit Home',
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: focused ? const Key('home-edit-button-focus') : null,
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? accent : HomeDeckColors.pill,
            border: Border.all(
              color: focused ? accent : const Color(0x33FFFFFF),
              width: focused ? 3 : 1,
            ),
            boxShadow: focused
                ? [BoxShadow(color: accent.withValues(alpha: 0.6), blurRadius: 10)]
                : null,
          ),
          child: Icon(
            Icons.edit_rounded,
            size: 18 * metrics.scale,
            color: active ? Colors.black : Colors.white,
          ),
        ),
      ),
    );
  }
}

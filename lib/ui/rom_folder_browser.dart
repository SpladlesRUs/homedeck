import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/face_button_scope.dart';
import 'package:material_ui/material_ui.dart';

/// M94 Settings "Add ROM folder" browser, drawn over Settings. HomeScreen
/// drives it (D-pad moves, A opens / adds, B goes up); it never takes focus,
/// so the Settings "Add ROM folder" button keeps it and its Enter is A here.
/// The selected row is kept fully inside the list viewport.
class RomFolderBrowser extends StatefulWidget {
  const RomFolderBrowser({
    super.key,
    required this.session,
    required this.scale,
    required this.onActivateRow,
    required this.onBack,
    this.message,
  });

  final RomFolderSession session;
  final double scale;

  /// A tapped row was selected; activate it like A.
  final VoidCallback onActivateRow;
  final VoidCallback onBack;

  /// Why the last pick was not added (duplicate / inside / full), if any.
  final String? message;

  @override
  State<RomFolderBrowser> createState() => _RomFolderBrowserState();
}

class _RomFolderBrowserState extends State<RomFolderBrowser> {
  final _selectedKey = GlobalKey();
  int? _revealed;
  String? _revealedPath;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant RomFolderBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_changed);
      widget.session.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  void _revealSelected() {
    final session = widget.session;
    if (_revealed == session.selected && _revealedPath == session.path) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedKey.currentContext;
      if (!mounted || row == null || !row.mounted) {
        return;
      }
      _revealed = session.selected;
      _revealedPath = session.path;
      final box = row.findRenderObject();
      final scrollable = Scrollable.maybeOf(row);
      if (box is! RenderBox || !box.hasSize || scrollable == null) {
        return;
      }
      final viewport = scrollable.context.findRenderObject();
      if (viewport is! RenderBox || !viewport.hasSize) {
        return;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top < 0 || top + box.size.height > viewport.size.height) {
        Scrollable.ensureVisible(row, alignment: top < 0 ? 0 : 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    final buttons = FaceButtonScope.of(context);
    final session = widget.session;
    final scale = widget.scale;
    final rows = session.rows;
    if (!session.busy) {
      _revealSelected();
    }
    return ExcludeFocus(
      child: Material(
        color: Colors.black.withValues(alpha: 0.45),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 680,
              maxHeight: MediaQuery.sizeOf(context).height * 0.86,
            ),
            child: Material(
              key: const Key('rom-folder-browser'),
              color: look.panel,
              elevation: 10,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: HomeDeckColors.cyan, width: 3),
              ),
              child: Padding(
                padding: EdgeInsets.all(24 * scale.clamp(0.8, 1.3)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add ROM folder',
                      style: TextStyle(
                        color: look.panelText,
                        fontWeight: FontWeight.w800,
                        fontSize: 26 * scale,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      session.path ??
                          'Pick a drive or folder. ${buttons.select} opens '
                              'it, ${buttons.back} goes up.',
                      key: const Key('rom-folder-browser-path'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: session.path == null
                            ? look.panelMuted
                            : look.panelText,
                        fontWeight: FontWeight.w700,
                        fontSize: 16 * scale,
                      ),
                    ),
                    if (widget.message != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        widget.message!,
                        key: const Key('rom-folder-browser-message'),
                        style: TextStyle(
                          color: look.panelMuted,
                          fontSize: 15 * scale,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Flexible(
                      child: session.busy
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(
                                child: CircularProgressIndicator(
                                  color: HomeDeckColors.cyan,
                                ),
                              ),
                            )
                          : ListView(
                              key: const Key('rom-folder-browser-list'),
                              shrinkWrap: true,
                              children: [
                                for (var i = 0; i < rows.length; i++)
                                  _row(look, rows[i], i, scale),
                                if (session.folders.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      session.path == null
                                          ? 'No drives found.'
                                          : 'No folders inside this one.',
                                      style: TextStyle(
                                        color: look.panelMuted,
                                        fontSize: 16 * scale,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '(${buttons.select}) Open / Add    '
                      '(${buttons.back}) Up',
                      style: TextStyle(
                        color: look.panelMuted,
                        fontSize: 15 * scale,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(HomeDeckAppearance look, String row, int index, double scale) {
    final session = widget.session;
    final focused = session.selected == index;
    final (icon, label) = switch (row) {
      kRomBrowseUseRow => (Icons.add_circle_rounded, 'Add this folder'),
      kRomBrowseUpRow => (Icons.arrow_upward_rounded, session.upLabel),
      _ => (
        Icons.folder_rounded,
        session.path == null ? row : row.split(RegExp(r'[\\/]')).last,
      ),
    };
    return GestureDetector(
      key: focused ? _selectedKey : ValueKey('rom-folder-row-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        session.focusRow(index);
        widget.onActivateRow();
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: EdgeInsets.symmetric(
          horizontal: 14 * scale,
          vertical: 10 * scale,
        ),
        decoration: BoxDecoration(
          color: focused ? const Color(0x3322D3EE) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused ? HomeDeckColors.cyan : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: row == kRomBrowseUseRow
                  ? HomeDeckColors.cyan
                  : look.panelMuted,
              size: 24 * scale,
            ),
            SizedBox(width: 12 * scale),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: look.panelText,
                  fontWeight: FontWeight.w700,
                  fontSize: 18 * scale,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

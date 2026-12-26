import 'package:homedeck/core/custom_music.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the M92 custom music browser panel.
const String kCustomMusicPickerId = 'custom-music-picker';

/// Label of the remove row shown first while a custom file is set.
const String kCustomMusicRemoveLabel = 'Stop using custom music';

/// M92 Settings "Custom music" browser, shown over Settings. HomeScreen
/// drives [session] with the D-pad (move), A (open a folder / pick a file)
/// and B (up one folder, then close). A tap selects a row; a tap on the
/// selected row activates it ([onActivateRow]). It never takes Flutter
/// focus, so the Settings row keeps it for when the browser closes.
class CustomMusicPicker extends StatefulWidget {
  const CustomMusicPicker({
    super.key,
    required this.session,
    required this.scale,
    required this.onActivateRow,
    required this.onBack,
  });

  final MusicPickerSession session;
  final double scale;

  /// A on the selected row (from a tap on it).
  final VoidCallback onActivateRow;

  /// The header Back button (same as B).
  final VoidCallback onBack;

  @override
  State<CustomMusicPicker> createState() => _CustomMusicPickerState();
}

class _CustomMusicPickerState extends State<CustomMusicPicker> {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();
  Size? _viewport;
  TextScaler? _textScaler;

  GlobalKey _keyFor(int index) => _keys.putIfAbsent(index, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSession);
  }

  @override
  void didUpdateWidget(covariant CustomMusicPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_onSession);
      widget.session.addListener(_onSession);
    }
    if (oldWidget.scale != widget.scale) {
      _reveal();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    if (_viewport != size || _textScaler != textScaler) {
      _viewport = size;
      _textScaler = textScaler;
      _reveal();
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    _scroll.dispose();
    super.dispose();
  }

  void _onSession() {
    if (!mounted) return;
    setState(() {});
    _reveal();
  }

  /// Keep the selected row on screen after layout (moves, a new listing,
  /// a resize or a text scale change).
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = _keys[widget.session.selected]?.currentContext;
      if (row != null && row.mounted) {
        Scrollable.ensureVisible(row, alignment: 0.5);
      } else if (_scroll.hasClients && widget.session.selected == 0) {
        _scroll.jumpTo(0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final scale = widget.scale;
    final current = session.current;
    final where = session.path ?? 'Pick a folder';
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 680 * scale,
            maxHeight: MediaQuery.sizeOf(context).height * 0.86,
          ),
          child: Material(
            key: const Key(kCustomMusicPickerId),
            color: HomeDeckColors.canvas,
            elevation: 10,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: HomeDeckColors.cyan, width: 2),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                22 * scale,
                18 * scale,
                22 * scale,
                16 * scale,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.library_music_rounded,
                        color: HomeDeckColors.cyan,
                        size: 26 * scale,
                      ),
                      SizedBox(width: 10 * scale),
                      Expanded(
                        child: Text(
                          'Custom music',
                          style: TextStyle(
                            color: HomeDeckColors.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 22 * scale,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Back',
                        child: InkWell(
                          key: const Key('custom-music-back'),
                          canRequestFocus: false,
                          onTap: widget.onBack,
                          child: Padding(
                            padding: EdgeInsets.all(6 * scale),
                            child: Text(
                              'B Back',
                              style: TextStyle(
                                color: HomeDeckColors.muted,
                                fontWeight: FontWeight.w700,
                                fontSize: 14 * scale,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 4 * scale),
                  Text(
                    where,
                    key: const Key('custom-music-path'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: HomeDeckColors.muted,
                      fontSize: 14 * scale,
                    ),
                  ),
                  if (current != null)
                    Text(
                      'Now: ${customMusicName(current)}',
                      key: const Key('custom-music-current'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: HomeDeckColors.cyan,
                        fontSize: 14 * scale,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  SizedBox(height: 10 * scale),
                  Flexible(child: _list(session, scale)),
                  SizedBox(height: 10 * scale),
                  Text(
                    'A opens a folder or picks a song · B goes back',
                    maxLines: 2,
                    style: TextStyle(
                      color: HomeDeckColors.muted,
                      fontSize: 13 * scale,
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

  Widget _list(MusicPickerSession session, double scale) {
    if (session.busy) {
      return Padding(
        padding: EdgeInsets.all(24 * scale),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (session.rowCount == 0) {
      return Padding(
        key: const Key('custom-music-empty'),
        padding: EdgeInsets.all(24 * scale),
        child: Text(
          session.path == null
              ? 'No folders to browse'
              : 'No folders or audio files here',
          textAlign: TextAlign.center,
          style: TextStyle(color: HomeDeckColors.muted, fontSize: 15 * scale),
        ),
      );
    }
    final offset = session.hasRemoveRow ? 1 : 0;
    return SingleChildScrollView(
      controller: _scroll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < session.rowCount; i++)
            _Row(
              key: _keyFor(i),
              index: i,
              selected: i == session.selected,
              scale: scale,
              icon: i < offset
                  ? Icons.music_off_rounded
                  : session.entries[i - offset].folder
                  ? Icons.folder_rounded
                  : Icons.music_note_rounded,
              label: i < offset
                  ? kCustomMusicRemoveLabel
                  : session.entries[i - offset].name,
              onTap: () {
                if (session.selected == i) {
                  widget.onActivateRow();
                } else {
                  session.focusRow(i);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.index,
    required this.selected,
    required this.scale,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final double scale;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: Key('custom-music-row-$index'),
        canRequestFocus: false,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          margin: EdgeInsets.symmetric(vertical: 3 * scale),
          padding: EdgeInsets.symmetric(
            horizontal: 14 * scale,
            vertical: 10 * scale,
          ),
          decoration: BoxDecoration(
            color: selected ? const Color(0x337AE7FF) : HomeDeckColors.glass,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? HomeDeckColors.cyan : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: HomeDeckColors.cyan, size: 22 * scale),
              SizedBox(width: 12 * scale),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: HomeDeckColors.ink,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 17 * scale,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

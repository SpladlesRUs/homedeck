import 'package:homedeck/core/collection_name_entry.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:material_ui/material_ui.dart';

/// One row of the Add to collection picker.
class CollectionPickRow {
  const CollectionPickRow({
    required this.label,
    this.icon = Icons.collections_bookmark_rounded,
    this.checked = false,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final bool danger;

  /// The game is already in this collection (picking it takes it out).
  final bool checked;
}

/// Shared card chrome for the M73 sheets.
class _Card extends StatelessWidget {
  const _Card({
    required this.sheetKey,
    required this.scale,
    required this.child,
    this.maxWidth = 520,
  });

  final Key sheetKey;
  final double scale;
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Material(
            key: sheetKey,
            color: const Color(0xFF1B2433),
            elevation: 8,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: HomeDeckColors.cyan, width: 2),
            ),
            child: Padding(padding: EdgeInsets.all(22 * scale), child: child),
          ),
        ),
      ),
    );
  }
}

TextStyle _title(double scale) => TextStyle(
  color: Colors.white,
  fontWeight: FontWeight.w800,
  fontSize: 22 * scale,
);

TextStyle _hint(double scale) =>
    TextStyle(color: HomeDeckColors.muted, fontSize: 12 * scale);

/// A list of rows on a card: "Add to collection" (New collection, then
/// every collection) and a collection's options (Rename / Delete). D-pad /
/// A / B are routed here by HomeScreen; this widget draws and takes taps.
class CollectionPickerSheet extends StatelessWidget {
  const CollectionPickerSheet({
    super.key,
    this.sheetKey = const Key('collection-picker'),
    this.title = 'Add to collection',
    this.rowKeyPrefix = 'collection-pick',
    required this.gameName,
    required this.rows,
    required this.selected,
    required this.scale,
    required this.onPick,
    required this.onClose,
  });

  final Key sheetKey;
  final String title;
  final String rowKeyPrefix;

  /// Subtitle: the game being added, or the collection's name.
  final String gameName;
  final List<CollectionPickRow> rows;
  final int selected;
  final double scale;
  final ValueChanged<int> onPick;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return _Card(
      sheetKey: sheetKey,
      scale: scale,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: _title(scale)),
          SizedBox(height: 4 * scale),
          Text(
            gameName,
            key: Key('$rowKeyPrefix-subtitle'),
            style: TextStyle(
              color: HomeDeckColors.cyan,
              fontWeight: FontWeight.w700,
              fontSize: 15 * scale,
            ),
          ),
          SizedBox(height: 10 * scale),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < rows.length; i++) _row(i, rows[i]),
                ],
              ),
            ),
          ),
          SizedBox(height: 8 * scale),
          Text('A choose   B close', style: _hint(scale)),
        ],
      ),
    );
  }

  Widget _row(int index, CollectionPickRow row) {
    final focused = index == selected;
    final child = Semantics(
      key: Key('$rowKeyPrefix-$index'),
      button: true,
      selected: focused,
      label: row.label,
      onTap: () => onPick(index),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onPick(index),
        child: Container(
          margin: EdgeInsets.symmetric(vertical: 3 * scale),
          padding: EdgeInsets.symmetric(
            horizontal: 14 * scale,
            vertical: 12 * scale,
          ),
          decoration: BoxDecoration(
            color: focused
                ? HomeDeckColors.cyanDeep.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12 * scale),
            border: Border.all(
              color: focused ? HomeDeckColors.cyan : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Icon(
                row.icon,
                color: row.danger
                    ? HomeDeckColors.danger
                    : HomeDeckColors.muted,
                size: 20 * scale,
              ),
              SizedBox(width: 12 * scale),
              Expanded(
                child: Text(
                  row.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: row.danger ? HomeDeckColors.danger : Colors.white,
                    fontWeight: focused ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 16 * scale,
                  ),
                ),
              ),
              if (row.checked)
                Icon(
                  Icons.check_rounded,
                  key: Key('$rowKeyPrefix-$index-checked'),
                  color: HomeDeckColors.cyan,
                  size: 20 * scale,
                ),
            ],
          ),
        ),
      ),
    );
    return _RevealPickerSelection(selected: focused, child: child);
  }
}

/// Controller selection is model-driven, so it does not gain keyboard focus
/// (and therefore does not get Focus's automatic scroll-into-view behavior).
class _RevealPickerSelection extends StatefulWidget {
  const _RevealPickerSelection({required this.selected, required this.child});

  final bool selected;
  final Widget child;

  @override
  State<_RevealPickerSelection> createState() => _RevealPickerSelectionState();
}

class _RevealPickerSelectionState extends State<_RevealPickerSelection> {
  Size? _viewportSize;
  TextScaler? _textScaler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    if (_viewportSize != size || _textScaler != textScaler) {
      _viewportSize = size;
      _textScaler = textScaler;
      _reveal();
    }
  }

  @override
  void didUpdateWidget(_RevealPickerSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) _reveal();
  }

  void _reveal() {
    if (!widget.selected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Rapid reversals or closing the sheet supersede earlier selections.
      // Jump after layout rather than running competing scroll animations.
      if (mounted && widget.selected) {
        Scrollable.ensureVisible(context, alignment: 0.5);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Name a new collection or rename one: the text plus the on-screen
/// keyboard (Done saves; Start saves too).
class CollectionNameSheet extends StatelessWidget {
  const CollectionNameSheet({
    super.key,
    required this.entry,
    required this.scale,
    required this.onKey,
    required this.onClose,
  });

  final CollectionNameEntry entry;
  final double scale;
  final void Function(int row, int col) onKey;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final text = entry.text;
    return _Card(
      sheetKey: const Key('collection-name-sheet'),
      scale: scale,
      maxWidth: 820,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.renameId == null ? 'New collection' : 'Rename collection',
            style: _title(scale),
          ),
          SizedBox(height: 10 * scale),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: 14 * scale,
              vertical: 12 * scale,
            ),
            decoration: BoxDecoration(
              color: HomeDeckColors.canvasDeep,
              borderRadius: BorderRadius.circular(14 * scale),
              border: Border.all(color: HomeDeckColors.glassEdge),
            ),
            child: Text(
              text.isEmpty ? entry.placeholder : '$text▏',
              key: const Key('collection-name-text'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: text.isEmpty ? HomeDeckColors.muted : HomeDeckColors.ink,
                fontSize: 18 * scale,
              ),
            ),
          ),
          SizedBox(height: 8 * scale),
          Text(
            'A type   X delete   Y space   Start or Save keeps the name   '
            'B cancel',
            style: _hint(scale),
          ),
          SizedBox(height: 10 * scale),
          OnScreenKeyboard(
            keyPrefix: 'collection',
            row: entry.keyRow,
            col: entry.keyCol,
            scale: scale,
            onTap: onKey,
            doneLabel: 'Save',
          ),
        ],
      ),
    );
  }
}

/// "Delete collection?" — the games stay in the Library.
class CollectionDeleteConfirm extends StatelessWidget {
  const CollectionDeleteConfirm({
    super.key,
    required this.name,
    required this.scale,
    required this.onConfirm,
    required this.onCancel,
    this.keyPrefix = 'collection-delete',
    this.title = 'Delete collection?',
    this.hint = 'Its games stay in your Library.',
    this.confirmLabel = 'Delete',
  });

  final String name;
  final double scale;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  /// Keys `<prefix>-confirm` (the sheet), `<prefix>-ok`, `<prefix>-cancel`;
  /// the M73 remove-from-collection confirm uses `collection-remove`.
  final String keyPrefix;
  final String title;
  final String hint;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    return _Card(
      sheetKey: Key('$keyPrefix-confirm'),
      scale: scale,
      maxWidth: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: _title(scale)),
          SizedBox(height: 10 * scale),
          Text(
            name,
            style: TextStyle(
              color: HomeDeckColors.cyan,
              fontWeight: FontWeight.w700,
              fontSize: 20 * scale,
            ),
          ),
          SizedBox(height: 6 * scale),
          Text(hint, style: _hint(scale)),
          SizedBox(height: 22 * scale),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                key: Key('$keyPrefix-cancel'),
                onPressed: onCancel,
                child: const Text(
                  'Cancel  ·  B',
                  style: TextStyle(color: HomeDeckColors.muted, fontSize: 16),
                ),
              ),
              const SizedBox(width: 16),
              FilledButton(
                key: Key('$keyPrefix-ok'),
                onPressed: onConfirm,
                style: FilledButton.styleFrom(
                  backgroundColor: HomeDeckColors.danger,
                  foregroundColor: Colors.white,
                ),
                child: Text('$confirmLabel  ·  A'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

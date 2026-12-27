import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// The D-pad keyboard ([SearchKeys.rows]) shared by Global Search (M70) and
/// collection names (M73). Keys are `<keyPrefix>-key-<key>`.
class OnScreenKeyboard extends StatelessWidget {
  const OnScreenKeyboard({
    super.key,
    required this.keyPrefix,
    required this.row,
    required this.col,
    required this.scale,
    required this.onTap,
    this.doneLabel,
    this.rows = SearchKeys.rows,
    this.selectedKeyBuilder,
    this.labelFor,
    this.isWide,
  });

  final String keyPrefix;
  final int row;
  final int col;
  final double scale;
  final void Function(int row, int col) onTap;

  /// Replaces "Done" on the Done key.
  final String? doneLabel;

  /// Key rows; M82 game settings add a symbol row for paths / arguments.
  final List<List<String>> rows;

  /// Optional host behavior for the selected key, such as scroll reveal.
  final Widget Function(Widget child)? selectedKeyBuilder;

  /// M97: a host label for [key] (null keeps the default); lets a
  /// case-sensitive keyboard show lowercase letters.
  final String? Function(String key)? labelFor;

  /// M97: host wide keys besides Space / ⌫ / Clear / Done.
  final bool Function(String key)? isWide;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: Key('$keyPrefix-keyboard'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 3 * scale),
            // M80: the 12-key accent row shrinks to fit narrow sheets (the
            // collection name sheet).
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var c = 0; c < rows[r].length; c++)
                    _key(rows[r][c], r, c),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _key(String key, int r, int c) {
    final focused = row == r && col == c;
    final wide = SearchKeys.isAction(key) || (isWide?.call(key) ?? false);
    final label =
        labelFor?.call(key) ??
        (key == SearchKeys.done && doneLabel != null
            ? doneLabel!
            : SearchKeys.label(key));
    final keyWidget = Semantics(
      button: true,
      selected: focused,
      label: label,
      child: GestureDetector(
        key: Key('$keyPrefix-key-$key'),
        onTap: () => onTap(r, c),
        child: Container(
          width: (wide ? 120 : 52) * scale,
          height: 44 * scale,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: focused ? HomeDeckColors.cyan : HomeDeckColors.glass,
            borderRadius: BorderRadius.circular(10 * scale),
            border: Border.all(
              color: focused ? HomeDeckColors.cyan : HomeDeckColors.glassEdge,
              width: 2,
            ),
          ),
          // The keyboard already scales to the available sheet space. Fit
          // each complete label too: large platform text otherwise receives
          // a tight key height and clips before the outer keyboard is fitted.
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: focused
                      ? HomeDeckColors.canvasDeep
                      : HomeDeckColors.ink,
                  fontSize: 16 * scale,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 3 * scale),
      child: focused && selectedKeyBuilder != null
          ? selectedKeyBuilder!(keyWidget)
          : keyWidget,
    );
  }
}

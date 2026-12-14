import 'package:homedeck/core/game_settings.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_overrides.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:material_ui/material_ui.dart';

/// M82 Ally: Steam shows its own "launch with arguments" confirmation,
/// which the controller and Enter cannot answer. HomeDeck never clicks it.
const steamLaunchOptionsHint =
    'Steam asks to confirm launch options; use the touchscreen or mouse.';

/// Label of a Game settings row.
String gameSettingsRowLabel(GameSettingsRow row, GameLaunchKind kind) =>
    switch (row) {
      GameSettingsRow.name => 'Name',
      GameSettingsRow.hidden => 'Hide from Library and Home',
      GameSettingsRow.folder => 'Library folder',
      GameSettingsRow.args => switch (kind) {
        GameLaunchKind.rom => 'Emulator arguments',
        GameLaunchKind.steam => 'Steam launch options',
        GameLaunchKind.store => 'Launch options',
        _ => 'Launch arguments',
      },
      GameSettingsRow.workingDirectory => 'Working folder',
      GameSettingsRow.maximized => 'Start maximized',
      GameSettingsRow.reset => 'Reset all game settings',
      GameSettingsRow.back => 'Done',
    };

/// The M82 per-game settings panel (iiSU's per-game options). D-pad
/// selection, A and the keyboard are driven by HomeScreen; taps run a row
/// or press a key directly.
class GameSettingsPanel extends StatelessWidget {
  const GameSettingsPanel({
    super.key,
    required this.session,
    required this.raw,
    required this.effective,
    required this.overrides,
    required this.scale,
    required this.onRow,
    required this.onKey,
  });

  final GameSettingsSession session;

  /// The game as scanned (store name, scanned folder, launch target).
  final AppRecord raw;

  /// The game with its settings applied.
  final AppRecord effective;
  final GameOverrides overrides;
  final double scale;
  final ValueChanged<GameSettingsRow> onRow;
  final void Function(int row, int col) onKey;

  String _value(GameSettingsRow row, GameLaunchKind kind) {
    switch (row) {
      case GameSettingsRow.name:
        return overrides.name == null
            ? effective.displayName
            : '${effective.displayName}  (store: ${raw.displayName})';
      case GameSettingsRow.hidden:
        return overrides.hidden ? 'Hidden' : 'Shown';
      case GameSettingsRow.folder:
        final label = gameFolderLabel(gameFolderWire(effective));
        return overrides.folder == null ? label : '$label  (moved)';
      case GameSettingsRow.args:
        if (kind == GameLaunchKind.store) {
          return storeLaunchOptionsHint(raw);
        }
        final args = overrides.args;
        if (args != null) {
          return args;
        }
        if (kind == GameLaunchKind.rom) {
          final template = raw.targets.values.firstOrNull?.argsTemplate;
          return template == null || template.trim().isEmpty
              ? '{rom} (default)'
              : '$template (default)';
        }
        return 'None';
      case GameSettingsRow.workingDirectory:
        return overrides.workingDirectory ?? 'Default';
      case GameSettingsRow.maximized:
        return overrides.maximized ? 'On' : 'Off';
      case GameSettingsRow.reset:
      case GameSettingsRow.back:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = gameLaunchKind(raw);
    final rows = gameSettingsRows(raw);
    final entry = session.entry;
    return Material(
      key: const Key('game-settings-panel'),
      color: Colors.black.withValues(alpha: 0.55),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 860 * scale),
          child: Container(
            margin: EdgeInsets.all(24 * scale),
            padding: EdgeInsets.fromLTRB(
              28 * scale,
              22 * scale,
              28 * scale,
              18 * scale,
            ),
            decoration: BoxDecoration(
              color: HomeDeckColors.canvas,
              borderRadius: BorderRadius.circular(24 * scale),
              border: Border.all(color: HomeDeckColors.cyan, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Game settings',
                  style: TextStyle(
                    color: HomeDeckColors.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 15 * scale,
                  ),
                ),
                Text(
                  effective.displayName,
                  key: const Key('game-settings-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 26 * scale,
                  ),
                ),
                SizedBox(height: 12 * scale),
                if (entry == null)
                  for (final row in rows)
                    _Row(
                      key: Key('game-settings-row-${row.id}'),
                      label: gameSettingsRowLabel(row, kind),
                      value: _value(row, kind),
                      selected: session.row == row,
                      readOnly:
                          row == GameSettingsRow.args &&
                          kind == GameLaunchKind.store,
                      danger: row == GameSettingsRow.reset,
                      scale: scale,
                      onTap: () => onRow(row),
                    )
                else
                  _keyboard(entry, kind),
                if (entry == null && kind == GameLaunchKind.steam) ...[
                  SizedBox(height: 4 * scale),
                  Text(
                    steamLaunchOptionsHint,
                    key: const Key('game-settings-steam-hint'),
                    style: TextStyle(
                      color: HomeDeckColors.muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 13 * scale,
                    ),
                  ),
                ],
                if (session.message.isNotEmpty) ...[
                  SizedBox(height: 8 * scale),
                  Text(
                    session.message,
                    key: const Key('game-settings-message'),
                    style: TextStyle(
                      color: HomeDeckColors.goldBright,
                      fontWeight: FontWeight.w700,
                      fontSize: 14 * scale,
                    ),
                  ),
                ],
                SizedBox(height: 10 * scale),
                Text(
                  entry == null
                      ? 'A Select  ·  ◀ ▶ Change  ·  B Back'
                      : 'A Key  ·  X Delete  ·  B Cancel  ·  Done saves',
                  style: TextStyle(
                    color: HomeDeckColors.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 14 * scale,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _keyboard(GameTextEntry entry, GameLaunchKind kind) {
    final label = switch (entry.field) {
      GameTextField.name => 'Name (empty resets to "${raw.displayName}")',
      GameTextField.args =>
        '${gameSettingsRowLabel(GameSettingsRow.args, kind)}'
            '${kind == GameLaunchKind.rom ? ' — {rom} is the ROM' : ''}',
      GameTextField.workingDirectory => 'Working folder (empty = default)',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            color: HomeDeckColors.muted,
            fontWeight: FontWeight.w700,
            fontSize: 15 * scale,
          ),
        ),
        SizedBox(height: 6 * scale),
        Container(
          key: const Key('game-settings-text'),
          padding: EdgeInsets.symmetric(
            horizontal: 14 * scale,
            vertical: 10 * scale,
          ),
          decoration: BoxDecoration(
            color: HomeDeckColors.pill,
            borderRadius: BorderRadius.circular(12 * scale),
            border: Border.all(color: HomeDeckColors.glassEdge),
          ),
          child: Text(
            '${entry.text}▏',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 18 * scale,
            ),
          ),
        ),
        SizedBox(height: 10 * scale),
        OnScreenKeyboard(
          keyPrefix: 'game-settings',
          row: entry.keyRow,
          col: entry.keyCol,
          scale: scale * 0.9,
          rows: entry.rows,
          doneLabel: 'Save',
          onTap: onKey,
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.label,
    required this.value,
    required this.selected,
    required this.scale,
    required this.onTap,
    this.readOnly = false,
    this.danger = false,
  });

  final String label;
  final String value;
  final bool selected;
  final bool readOnly;
  final bool danger;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? HomeDeckColors.canvasDeep
        : (danger ? HomeDeckColors.danger : HomeDeckColors.ink);
    return Semantics(
      button: true,
      selected: selected,
      label: value.isEmpty ? label : '$label: $value',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          margin: EdgeInsets.only(bottom: 6 * scale),
          padding: EdgeInsets.symmetric(
            horizontal: 16 * scale,
            vertical: 10 * scale,
          ),
          decoration: BoxDecoration(
            color: selected
                ? (danger ? HomeDeckColors.danger : HomeDeckColors.cyan)
                : HomeDeckColors.pill,
            borderRadius: BorderRadius.circular(14 * scale),
            border: Border.all(
              color: selected ? Colors.white : HomeDeckColors.glassEdge,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Text(
                  label,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 16 * scale,
                  ),
                ),
              ),
              if (value.isNotEmpty)
                Expanded(
                  flex: 5,
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: readOnly && !selected ? HomeDeckColors.muted : ink,
                      fontWeight: FontWeight.w600,
                      fontStyle: readOnly ? FontStyle.italic : null,
                      fontSize: 15 * scale,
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

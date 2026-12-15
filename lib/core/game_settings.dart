import 'package:flutter/widgets.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_overrides.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/windows_paths.dart';

/// What the M82 launch options rows can change for a game.
enum GameLaunchKind {
  /// Local `.exe`: extra arguments, working folder, maximized.
  local,

  /// Start Menu / picked `.lnk`: as [local]; a working folder launches the
  /// shortcut's target directly.
  shortcut,

  /// Emulator + ROM: the emulator argument template, working folder,
  /// maximized.
  rom,

  /// `steam://rungameid/<id>`: one "Steam launch options" text, passed as
  /// `steam://run/<id>//<args>/`.
  steam,

  /// Other store URIs (Epic, GOG, Xbox …): launch options are set in the
  /// store; the row is read-only.
  store,
}

LaunchTarget? _windowsTarget(AppRecord app) =>
    app.targets[AppPlatform.windows] ??
    (app.targets.values.isEmpty ? null : app.targets.values.first);

/// Steam app id when [value] is a plain `steam://rungameid/<id>` or
/// `steam://run/<id>` launch of a real Steam app (32-bit id). Non-Steam
/// shortcuts use 64-bit game ids that `steam://run` cannot take.
String? steamRunAppId(String value) {
  final id = steamAppIdFor(value.trim());
  if (id == null || id.length > 10) {
    return null;
  }
  final n = int.tryParse(id);
  if (n == null || n <= 0 || n > 0xFFFFFFFF) {
    return null;
  }
  return id;
}

GameLaunchKind gameLaunchKind(AppRecord app) {
  final target = _windowsTarget(app);
  if (target == null) {
    return GameLaunchKind.store;
  }
  if (app.kind == TileKind.emulated || target.isEmulated) {
    return GameLaunchKind.rom;
  }
  if (target.isUri || WindowsPaths.isLaunchUri(target.value)) {
    return steamRunAppId(target.value) != null
        ? GameLaunchKind.steam
        : GameLaunchKind.store;
  }
  if (target.kind == LaunchTargetKind.windowsShortcut ||
      target.value.toLowerCase().endsWith('.lnk')) {
    return GameLaunchKind.shortcut;
  }
  return GameLaunchKind.local;
}

/// `steam://run/<id>//<args>/` — Steam's documented form for launching an
/// app with arguments (`rungameid` has no arguments form). Spaces and
/// quotes are percent-encoded; Steam decodes them.
String steamUriWithArgs(String appId, String args) {
  final encoded = args
      .trim()
      .replaceAll('%', '%25')
      .replaceAll(' ', '%20')
      .replaceAll('"', '%22')
      .replaceAll('/', '%2F');
  return 'steam://run/$appId//$encoded/';
}

/// The launch [GameOverrides] produce for [raw]'s Windows target.
LaunchTarget effectiveLaunchTarget(
  AppRecord raw,
  LaunchTarget target,
  GameOverrides overrides,
) {
  if (!overrides.hasLaunchOptions) {
    return target;
  }
  final args = overrides.args?.trim() ?? '';
  final cwd = overrides.workingDirectory?.trim();
  final dir = cwd == null || cwd.isEmpty ? null : cwd;
  switch (gameLaunchKind(raw)) {
    case GameLaunchKind.store:
      return target;
    case GameLaunchKind.steam:
      if (args.isEmpty) {
        return target;
      }
      return target.copyWith(
        value: steamUriWithArgs(steamRunAppId(target.value)!, args),
      );
    case GameLaunchKind.rom:
      return target.copyWith(
        argsTemplate: args.isEmpty ? null : args,
        workingDirectory: dir,
        maximized: overrides.maximized,
      );
    case GameLaunchKind.shortcut:
      final resolved = overrides.shortcutTarget;
      if (dir != null && resolved != null) {
        // The shell runs a .lnk in its own "Start in" folder whatever the
        // caller asks, so launch the shortcut's target instead.
        return LaunchTarget(
          platform: target.platform,
          kind: LaunchTargetKind.windowsExecutable,
          value: resolved,
          arguments: [
            ...tokenizeLaunchArgs(overrides.shortcutArgs ?? ''),
            ...tokenizeLaunchArgs(args),
          ],
          workingDirectory: dir,
          maximized: overrides.maximized,
        );
      }
      return target.copyWith(
        arguments: [...target.arguments, ...tokenizeLaunchArgs(args)],
        workingDirectory: dir,
        maximized: overrides.maximized,
      );
    case GameLaunchKind.local:
      return target.copyWith(
        arguments: [...target.arguments, ...tokenizeLaunchArgs(args)],
        workingDirectory: dir,
        maximized: overrides.maximized,
      );
  }
}

/// [raw] as every screen shows and launches it: renamed, moved to another
/// folder, with its launch options applied. [raw] itself (what the scan
/// found) stays in `library.json` untouched.
AppRecord applyGameOverrides(AppRecord raw, GameOverrides? overrides) {
  if (overrides == null || overrides.isEmpty) {
    return raw;
  }
  var app = raw;
  final name = overrides.name;
  if (name != null && name.trim().isNotEmpty) {
    app = app.copyWith(displayName: name.trim());
  }
  final folder = overrides.folder;
  if (folder != null) {
    if (folder.startsWith('store:') && app.kind == TileKind.native) {
      app = app.copyWith(store: Storefront.fromWire(folder.substring(6)));
    } else if (folder.startsWith('console:') && app.kind == TileKind.emulated) {
      app = app.copyWith(console: ConsoleSystem.fromWire(folder.substring(8)));
    }
  }
  if (overrides.hasLaunchOptions) {
    final targets = {
      for (final entry in raw.targets.entries)
        entry.key: entry.key == AppPlatform.windows
            ? effectiveLaunchTarget(raw, entry.value, overrides)
            : entry.value,
    };
    app = app.copyWith(targets: Map.unmodifiable(targets));
  }
  return app;
}

/// Folder a game is in: `store:<wire>` (native) or `console:<wire>` (ROM).
String gameFolderWire(AppRecord app) {
  if (app.kind == TileKind.emulated) {
    return 'console:${(app.console ?? ConsoleSystem.other).wireName}';
  }
  final store =
      app.store ??
      (app.targets.values.isEmpty
          ? Storefront.other
          : SourceInference.storeFor(app.targets.values.first));
  return 'store:${store.wireName}';
}

/// Every folder [app] can move to, in Library order.
List<String> gameFolderOptions(AppRecord app) => app.kind == TileKind.emulated
    ? [
        for (final console in ConsoleSystem.values)
          'console:${console.wireName}',
      ]
    : [for (final store in Storefront.values) 'store:${store.wireName}'];

/// "Steam", "Game Boy Advance", "PC (Other / Standalone)".
String gameFolderLabel(String wire) {
  if (wire.startsWith('console:')) {
    return ConsoleSystem.fromWire(wire.substring(8)).label;
  }
  final store = Storefront.fromWire(
    wire.startsWith('store:') ? wire.substring(6) : wire,
  );
  return store == Storefront.other ? 'PC (${store.label})' : store.label;
}

/// The folder [delta] steps from [current] among [app]'s options (wraps).
String nextGameFolder(AppRecord app, String current, int delta) {
  final options = gameFolderOptions(app);
  final index = options.indexOf(current);
  final from = index < 0 ? 0 : index;
  // Dart's % is never negative for a positive divisor.
  return options[(from + delta) % options.length];
}

/// Store a read-only launch options row points at ("Set in Epic").
String storeLaunchOptionsHint(AppRecord raw) {
  final target = _windowsTarget(raw);
  final store =
      raw.store ??
      (target == null ? Storefront.other : SourceInference.storeFor(target));
  if (store == Storefront.steam) {
    return 'Set in Steam';
  }
  return store == Storefront.other
      ? 'Set in the launcher'
      : 'Set in ${store.label}';
}

/// Rows of the Game settings panel, in D-pad order.
enum GameSettingsRow {
  name,
  hidden,
  folder,
  args,
  workingDirectory,
  maximized,
  reset,
  back;

  /// Peer / test name.
  String get id => switch (this) {
    GameSettingsRow.name => 'name',
    GameSettingsRow.hidden => 'hidden',
    GameSettingsRow.folder => 'folder',
    GameSettingsRow.args => 'args',
    GameSettingsRow.workingDirectory => 'cwd',
    GameSettingsRow.maximized => 'maximized',
    GameSettingsRow.reset => 'reset',
    GameSettingsRow.back => 'back',
  };
}

/// Rows [raw] shows: Steam and store games have no working folder or
/// maximized hint.
List<GameSettingsRow> gameSettingsRows(AppRecord raw) {
  final kind = gameLaunchKind(raw);
  final local =
      kind == GameLaunchKind.local ||
      kind == GameLaunchKind.shortcut ||
      kind == GameLaunchKind.rom;
  return [
    GameSettingsRow.name,
    GameSettingsRow.hidden,
    GameSettingsRow.folder,
    GameSettingsRow.args,
    if (local) GameSettingsRow.workingDirectory,
    if (local) GameSettingsRow.maximized,
    GameSettingsRow.reset,
    GameSettingsRow.back,
  ];
}

/// Fields the panel edits on its keyboard.
enum GameTextField { name, args, workingDirectory }

/// Symbol row the args / working folder keyboard adds (paths, switches).
const gameSettingsSymbolRow = <String>[
  '-', '_', '.', ':', r'\', '/', '=', '"', '+', ',', '(', ')', //
];

/// Longest text a field keeps.
const gameTextMaxLength = 260;

/// One field open on the panel's on-screen keyboard. The cursor starts on
/// Done, so A right away keeps the text.
class GameTextEntry {
  GameTextEntry({required this.field, String text = ''}) : _text = text {
    _keyRow = SearchKeys.actionRow;
    _keyCol = rows[_keyRow].indexOf(SearchKeys.done);
  }

  final GameTextField field;
  String _text;
  late int _keyRow;
  late int _keyCol;

  /// Every field takes symbols (M82 Ally: names like "Half-Life: Alyx" or
  /// "Ratchet = Clank" need `-`, `:`, `=`).
  bool get symbols => true;

  List<List<String>> get rows =>
      symbols ? [...SearchKeys.rows, gameSettingsSymbolRow] : SearchKeys.rows;

  String get text => _text;
  int get keyRow => _keyRow;
  int get keyCol => _keyCol;
  String get focusedKey => rows[_keyRow][_keyCol];

  /// A key the panel's physical / runner typing accepts.
  bool accepts(String raw) {
    if (raw.length != 1 && raw.runes.length != 1) {
      return false;
    }
    if (isSearchTypeable(raw)) {
      return true;
    }
    if (!symbols) {
      return false;
    }
    final code = raw.codeUnitAt(0);
    // Printable ASCII punctuation.
    return code > 0x20 && code < 0x7F;
  }

  void type(String raw) {
    if (!accepts(raw) || _text.length >= gameTextMaxLength) {
      return;
    }
    if (raw == ' ' && _text.isEmpty) {
      return;
    }
    _text += raw;
  }

  void backspace() {
    if (_text.isNotEmpty) {
      final runes = _text.runes.toList()..removeLast();
      _text = String.fromCharCodes(runes);
    }
  }

  void clear() => _text = '';

  bool moveKey(TraversalDirection direction) {
    var row = _keyRow;
    var col = _keyCol;
    switch (direction) {
      case TraversalDirection.left:
        col--;
      case TraversalDirection.right:
        col++;
      case TraversalDirection.up:
        row--;
      case TraversalDirection.down:
        row++;
    }
    if (row < 0 || row >= rows.length) {
      return false;
    }
    if (row != _keyRow) {
      col = col.clamp(0, rows[row].length - 1);
    } else if (col < 0 || col >= rows[row].length) {
      return false;
    }
    _keyRow = row;
    _keyCol = col;
    return true;
  }

  /// Presses the key under the cursor; true when it was Done (save).
  bool pressKey() {
    switch (focusedKey) {
      case SearchKeys.space:
        type(' ');
      case SearchKeys.backspace:
        backspace();
      case SearchKeys.clear:
        clear();
      case SearchKeys.done:
        return true;
      case final key:
        // Letters type lower case; the first letter of a name upper case.
        type(
          field == GameTextField.name && (_text.isEmpty || _text.endsWith(' '))
              ? key.toUpperCase()
              : key,
        );
    }
    return false;
  }

  /// Pointer tap on a key; true when it was Done.
  bool pressAt(int row, int col) {
    if (row < 0 || row >= rows.length || col < 0 || col >= rows[row].length) {
      return false;
    }
    _keyRow = row;
    _keyCol = col;
    return pressKey();
  }
}

/// The open Game settings panel for one game.
class GameSettingsSession {
  GameSettingsSession({required this.gameId, this.fromDetail = false});

  final String gameId;

  /// Opened from the detail page (B returns there) rather than the tile
  /// menu (B returns to the tile).
  final bool fromDetail;

  GameSettingsRow row = GameSettingsRow.name;

  /// Field on the keyboard, or null for the rows.
  GameTextEntry? entry;

  /// Last error / note shown under the rows ("Folder not found").
  String message = '';
}

/// `"text"` with `\` and `"` escaped, for UIA state names.
String quoteGameSetting(String value) =>
    '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// `game-settings-state` UIA Name, e.g.
/// `game=app-1 ui=open row=name hidden=0 max=0 folder=store:other
/// kind=local field=none text="" cwd="" name="Alpha" args=""`.
String gameSettingsStatus({
  required GameSettingsSession session,
  required AppRecord raw,
  required AppRecord effective,
  required GameOverrides overrides,
}) {
  final entry = session.entry;
  final field = switch (entry?.field) {
    null => 'none',
    GameTextField.name => 'name',
    GameTextField.args => 'args',
    GameTextField.workingDirectory => 'cwd',
  };
  return 'game=${session.gameId} '
      'ui=${entry == null ? 'open' : 'keyboard'} '
      'row=${session.row.id} '
      'hidden=${overrides.hidden ? 1 : 0} '
      'max=${overrides.maximized ? 1 : 0} '
      'folder=${gameFolderWire(effective)} '
      'kind=${gameLaunchKind(raw).name} '
      'field=$field '
      'text=${quoteGameSetting(entry?.text ?? '')} '
      'cwd=${quoteGameSetting(overrides.workingDirectory ?? '')} '
      'name=${quoteGameSetting(effective.displayName)} '
      'args=${quoteGameSetting(overrides.args ?? '')}';
}

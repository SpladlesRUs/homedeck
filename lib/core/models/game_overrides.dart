/// Per-game settings the user chose on the M82 "Game settings" panel.
///
/// Kept apart from the scanned [AppRecord] (in `library.json` under
/// `gameOverrides`, keyed by the game's id) so a rescan, which only adds
/// records, can never wipe them, and "Reset" is just dropping the entry.
/// Every field is null / false when the game uses what the scan found.
class GameOverrides {
  const GameOverrides({
    this.name,
    this.hidden = false,
    this.folder,
    this.args,
    this.workingDirectory,
    this.maximized = false,
    this.shortcutTarget,
    this.shortcutArgs,
    this.homeSlot,
  });

  static const none = GameOverrides();

  /// Display name; null keeps the store / scan name.
  final String? name;

  /// Hidden from Home, Library, Search, Recents, Jump back in and
  /// collections (Settings → "Show hidden games" shows them in Library and
  /// Search again).
  final bool hidden;

  /// Library folder: `store:<Storefront wire>` for a native game,
  /// `console:<ConsoleSystem wire>` for a ROM. Null keeps the scanned one.
  final String? folder;

  /// Extra launch arguments (exe / shortcut: appended to the target's own;
  /// ROM: replaces the emulator argument template, `{rom}` is the ROM;
  /// Steam: passed as `steam://rungameid/<id>//<args>`).
  final String? args;

  /// Working folder for exe / shortcut / ROM launches; null = default.
  final String? workingDirectory;

  /// "Start maximized" hint (ShellExecute `SW_SHOWMAXIMIZED`).
  final bool maximized;

  /// A `.lnk` game with a working folder launches the shortcut's target
  /// directly (the shell ignores a caller's folder for shortcuts). Resolved
  /// once when the launch options are saved.
  final String? shortcutTarget;
  final String? shortcutArgs;

  /// Home slot a hidden game held (M82 Ally fix): hiding takes the tile off
  /// Home so the page closes up; unhiding (or "Show hidden games") puts it
  /// back here, or in the first free slot when that one is taken.
  final int? homeSlot;

  bool get isEmpty =>
      name == null &&
      !hidden &&
      folder == null &&
      args == null &&
      workingDirectory == null &&
      !maximized &&
      homeSlot == null;

  bool get hasLaunchOptions =>
      args != null || workingDirectory != null || maximized;

  GameOverrides copyWith({
    String? name,
    bool clearName = false,
    bool? hidden,
    String? folder,
    bool clearFolder = false,
    String? args,
    bool clearArgs = false,
    String? workingDirectory,
    bool clearWorkingDirectory = false,
    bool? maximized,
    String? shortcutTarget,
    String? shortcutArgs,
    bool clearShortcut = false,
    int? homeSlot,
    bool clearHomeSlot = false,
  }) {
    return GameOverrides(
      name: clearName ? null : (name ?? this.name),
      hidden: hidden ?? this.hidden,
      folder: clearFolder ? null : (folder ?? this.folder),
      args: clearArgs ? null : (args ?? this.args),
      workingDirectory: clearWorkingDirectory
          ? null
          : (workingDirectory ?? this.workingDirectory),
      maximized: maximized ?? this.maximized,
      shortcutTarget: clearShortcut
          ? null
          : (shortcutTarget ?? this.shortcutTarget),
      shortcutArgs: clearShortcut ? null : (shortcutArgs ?? this.shortcutArgs),
      homeSlot: clearHomeSlot ? null : (homeSlot ?? this.homeSlot),
    );
  }

  Map<String, Object?> toJson() => {
    if (name != null) 'name': name,
    if (hidden) 'hidden': true,
    if (folder != null) 'folder': folder,
    if (args != null) 'args': args,
    if (workingDirectory != null) 'workingDirectory': workingDirectory,
    if (maximized) 'maximized': true,
    if (shortcutTarget != null) 'shortcutTarget': shortcutTarget,
    if (shortcutArgs != null) 'shortcutArgs': shortcutArgs,
    if (homeSlot != null) 'homeSlot': homeSlot,
  };

  factory GameOverrides.fromJson(Map<String, Object?> json) {
    String? text(String key) {
      final value = json[key];
      return value is String && value.trim().isNotEmpty ? value : null;
    }

    return GameOverrides(
      name: text('name')?.trim(),
      hidden: json['hidden'] == true,
      folder: text('folder'),
      args: text('args'),
      workingDirectory: text('workingDirectory'),
      maximized: json['maximized'] == true,
      shortcutTarget: text('shortcutTarget'),
      shortcutArgs: json['shortcutArgs'] is String
          ? json['shortcutArgs'] as String
          : null,
      homeSlot: json['homeSlot'] is int && (json['homeSlot'] as int) >= 0
          ? json['homeSlot'] as int
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GameOverrides &&
      other.name == name &&
      other.hidden == hidden &&
      other.folder == folder &&
      other.args == args &&
      other.workingDirectory == workingDirectory &&
      other.maximized == maximized &&
      other.shortcutTarget == shortcutTarget &&
      other.shortcutArgs == shortcutArgs &&
      other.homeSlot == homeSlot;

  @override
  int get hashCode => Object.hash(
    name,
    hidden,
    folder,
    args,
    workingDirectory,
    maximized,
    shortcutTarget,
    shortcutArgs,
    homeSlot,
  );
}

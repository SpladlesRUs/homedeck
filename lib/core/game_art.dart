import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:path/path.dart' as p;

/// Where a game's cover / hero art came from. [placeholder] means HomeDeck
/// draws its generated tile and gradient hero.
enum ArtSource {
  /// `<support>/art/<slug>/cover.*` / `hero.*` dropped in by the user.
  custom,

  /// Steam `userdata/*/config/grid` or `appcache/librarycache`.
  steam,

  /// GOG Galaxy `webcache/<user>/gog/<productId>/`.
  gog,

  /// The exe / `.lnk` icon HomeDeck already extracted for the tile.
  icon,
  placeholder,

  /// M98 automatic artwork: downloaded (opt-in) into `<support>/art-auto`
  /// for a slot no store, user or reset choice filled.
  online;

  /// Real box / hero art (not an icon, not the generated tile).
  bool get isArt =>
      this == custom || this == steam || this == gog || this == online;
}

/// Resolved art for one game. Paths are absolute local files.
enum ArtSlot { cover, hero, logo, icon }

class GameArt {
  const GameArt({
    required this.source,
    this.cover,
    this.hero,
    this.logo,
    this.icon,
    this.overrides = const {},
    this.defaultSource,
    this.autoSlots = const {},
  });

  static const placeholder = GameArt(source: ArtSource.placeholder);

  final ArtSource source;

  /// Portrait / box art (or the icon for [ArtSource.icon]).
  final String? cover;

  /// Wide hero / background image.
  final String? hero;
  final String? logo;
  final String? icon;
  final Set<ArtSlot> overrides;
  final ArtSource? defaultSource;

  /// M98: slots filled from the automatic-artwork cache (never a slot with
  /// a user override, a reset marker or store art).
  final Set<ArtSlot> autoSlots;

  String? pathFor(ArtSlot slot) => switch (slot) {
    ArtSlot.cover => cover,
    ArtSlot.hero => hero,
    ArtSlot.logo => logo,
    ArtSlot.icon => icon,
  };

  ArtSource sourceFor(ArtSlot slot) => overrides.contains(slot)
      ? ArtSource.custom
      : autoSlots.contains(slot)
      ? ArtSource.online
      : pathFor(slot) == null
      ? ArtSource.placeholder
      : slot == ArtSlot.icon
      ? ArtSource.icon
      : defaultSource ?? source;

  /// Cover to draw on tiles instead of the icon / generated face.
  File? get artCover =>
      sourceFor(ArtSlot.cover).isArt && cover != null ? File(cover!) : null;

  File? get heroFile => hero == null ? null : File(hero!);

  Map<String, Object?> toJson() => {
    'source': source.name,
    if (cover != null) 'cover': cover,
    if (hero != null) 'hero': hero,
    if (logo != null) 'logo': logo,
    if (icon != null) 'icon': icon,
    if (defaultSource != null) 'defaultSource': defaultSource!.name,
    'overrides': overrides.map((slot) => slot.name).toList(),
    if (autoSlots.isNotEmpty)
      'auto': autoSlots.map((slot) => slot.name).toList(),
  };

  static GameArt fromJson(Map<String, Object?> json) {
    final name = json['source'];
    var source = ArtSource.placeholder;
    for (final value in ArtSource.values) {
      if (value.name == name) {
        source = value;
      }
    }
    return GameArt(
      source: source,
      cover: json['cover'] as String?,
      hero: json['hero'] as String?,
      logo: json['logo'] as String?,
      icon: json['icon'] as String?,
      defaultSource: ArtSource.values
          .where((s) => s.name == json['defaultSource'])
          .firstOrNull,
      overrides: {
        for (final slot in ArtSlot.values)
          if ((json['overrides'] as List?)?.contains(slot.name) ?? false) slot,
      },
      autoSlots: {
        for (final slot in ArtSlot.values)
          if ((json['auto'] as List?)?.contains(slot.name) ?? false) slot,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GameArt &&
      other.source == source &&
      other.cover == cover &&
      other.hero == hero &&
      other.logo == logo &&
      other.icon == icon &&
      other.defaultSource == defaultSource &&
      other.overrides.length == overrides.length &&
      other.overrides.containsAll(overrides) &&
      other.autoSlots.length == autoSlots.length &&
      other.autoSlots.containsAll(autoSlots);

  @override
  int get hashCode => Object.hash(
    source,
    cover,
    hero,
    logo,
    icon,
    defaultSource,
    Object.hashAll(ArtSlot.values.where(overrides.contains)),
    Object.hashAll(ArtSlot.values.where(autoSlots.contains)),
  );

  @override
  String toString() => 'GameArt(${source.name}, cover=$cover, hero=$hero)';
}

/// UIA Name of the `game-art-state` peer for the focused game, e.g.
/// `art=steam hero=yes game=Portal 2`. [art] null means still resolving.
String gameArtStatus(String displayName, GameArt? art) {
  if (art == null) {
    return 'art=pending hero=no game=$displayName';
  }
  final hero = art.hero != null ? 'yes' : 'no';
  return 'art=${art.source.name} hero=$hero${art.overrides.isEmpty ? '' : ' source=override'} game=$displayName';
}

/// Local folders the resolver looks in. Built once per session by
/// [discoverArtRootsSync]; sendable to an isolate (strings only).
class ArtRoots {
  const ArtRoots({
    this.steamLibraryCaches = const [],
    this.steamGridDirs = const [],
    this.gogWebcacheDirs = const [],
    this.customRoot,
    this.autoRoot,
  });

  /// `<steam>/appcache/librarycache` folders that exist.
  final List<String> steamLibraryCaches;

  /// `<steam>/userdata/<user>/config/grid` folders that exist.
  final List<String> steamGridDirs;

  /// `%ProgramData%/GOG.com/Galaxy/webcache/<user>/gog` folders that exist.
  final List<String> gogWebcacheDirs;

  /// `<support>/art` (user overrides, any store).
  final String? customRoot;

  /// M98 `<support>/art-auto` while "Automatic artwork" is on; null (the
  /// default) means the cache is never read and resolution is unchanged.
  final String? autoRoot;

  /// These roots with [autoRoot] replaced (null turns automatic art off).
  ArtRoots withAutoRoot(String? root) => ArtRoots(
    steamLibraryCaches: steamLibraryCaches,
    steamGridDirs: steamGridDirs,
    gogWebcacheDirs: gogWebcacheDirs,
    customRoot: customRoot,
    autoRoot: root,
  );
}

/// Lists the art folders under each Steam root and GOG webcache root.
/// Blocking IO — run via an [OffThreadRunner].
ArtRoots discoverArtRootsSync({
  required List<String> steamRoots,
  required List<String> gogWebcacheRoots,
  String? customRoot,
}) {
  final caches = <String>[];
  final grids = <String>[];
  final seen = <String>{};
  for (final root in steamRoots) {
    if (root.trim().isEmpty || !seen.add(root.toLowerCase())) {
      continue;
    }
    final cache = p.join(root, 'appcache', 'librarycache');
    if (_isDir(cache)) {
      caches.add(cache);
    }
    for (final user in _listDirs(p.join(root, 'userdata'))) {
      final grid = p.join(user, 'config', 'grid');
      if (_isDir(grid)) {
        grids.add(grid);
      }
    }
  }
  final gog = <String>[];
  for (final root in gogWebcacheRoots) {
    for (final user in _listDirs(root)) {
      final dir = p.join(user, 'gog');
      if (_isDir(dir)) {
        gog.add(dir);
      }
    }
  }
  return ArtRoots(
    steamLibraryCaches: caches,
    steamGridDirs: grids,
    gogWebcacheDirs: gog,
    customRoot: customRoot,
  );
}

/// What the resolver needs to know about one game. Sendable to an isolate.
class ArtQuery {
  const ArtQuery({
    required this.id,
    required this.displayName,
    this.targetKind,
    this.targetValue,
    this.iconPath,
    this.romPath,
  });

  factory ArtQuery.forApp(AppRecord app, {String? iconPath}) {
    final target = app.targets.values.isEmpty ? null : app.targets.values.first;
    return ArtQuery(
      id: app.id,
      displayName: app.displayName,
      targetKind: target?.kind,
      targetValue: target?.value,
      iconPath: iconPath,
      romPath: target?.romPath,
    );
  }

  final String id;
  final String displayName;
  final LaunchTargetKind? targetKind;
  final String? targetValue;

  /// Absolute path of the tile PNG HomeDeck keeps for this game.
  final String? iconPath;

  /// ROM / disc image of an emulated tile. Read only by M98 automatic
  /// artwork (its exact-name match), so it is part of [autoFingerprint]
  /// and not of [fingerprint]: with the feature off nothing changes.
  final String? romPath;

  /// Changes when anything the resolver reads from the record changes.
  String get fingerprint =>
      'art-v2|$displayName|${targetKind?.name}|$targetValue|$iconPath';

  /// [fingerprint] while M98 automatic artwork is on.
  String get autoFingerprint => '$fingerprint|auto-v1|$romPath';
}

/// Steam app id from `steam://rungameid/<id>` / `steam://run/<id>`.
String? steamAppIdFor(String? targetValue) {
  if (targetValue == null) {
    return null;
  }
  final match = RegExp(
    r'^steam://(?:rungameid|run|launch)/(\d+)',
    caseSensitive: false,
  ).firstMatch(targetValue.trim());
  return match?.group(1);
}

/// GOG product id from `goggalaxy://openGameView/<id>`, or from a
/// `goggame-<id>.info` beside / above a GOG exe.
String? gogProductIdFor(String? targetValue) {
  if (targetValue == null) {
    return null;
  }
  final value = targetValue.trim();
  final uri = RegExp(
    r'^goggalaxy://openGameView/(\d+)',
    caseSensitive: false,
  ).firstMatch(value);
  if (uri != null) {
    return uri.group(1);
  }
  if (value.contains('://')) {
    return null;
  }
  var dir = p.dirname(value);
  for (var depth = 0; depth < 3 && dir.isNotEmpty; depth++) {
    for (final name in _listNames(dir)) {
      final info = RegExp(
        r'^goggame-(\d+)\.info$',
        caseSensitive: false,
      ).firstMatch(name);
      if (info != null) {
        return info.group(1);
      }
    }
    final parent = p.dirname(dir);
    if (parent == dir) {
      break;
    }
    dir = parent;
  }
  return null;
}

/// Folder-safe slug of a game title for `<support>/art/<slug>/`.
String artSlugFor(String displayName) {
  final slug = displayName
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? 'game' : slug;
}

/// Owned media is keyed by the stable HomeDeck record ID, never by a title
/// or launch path. Fixed lowercase hex avoids separators, reserved names,
/// Windows case folding and unbounded filenames, including imported IDs.
String gameArtDirectory(String root, String gameId) {
  final units = gameId.codeUnits;
  var malformed = false;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xdc00 &&
          units[i + 1] <= 0xdfff) {
        i++;
      } else {
        malformed = true;
        break;
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      malformed = true;
      break;
    }
  }
  if (malformed) {
    // UTF-8 replaces lone surrogates with U+FFFD. Preserve every original
    // UTF-16 code unit instead, in a namespace disjoint from all valid IDs.
    final bytes = [
      for (final unit in units) ...[unit >> 8, unit & 0xff],
    ];
    return p.join(root, 'games', 'utf16', sha256.convert(bytes).toString());
  }
  // Keep every existing valid UTF-8 path exactly, including U+FFFD and pairs.
  return p.join(root, 'games', sha256.convert(utf8.encode(gameId)).toString());
}

/// A per-slot reset suppresses legacy title overrides without deleting or
/// migrating files that may also belong to other games.
String gameArtResetPath(String directory, ArtSlot slot) =>
    p.join(directory, '${slot.name}.default');

/// Resolves art for [query] from local files only (no network). Order:
/// custom override, Steam grid / librarycache, GOG Galaxy webcache, the
/// extracted exe / `.lnk` icon, placeholder. Blocking IO — run via an
/// [OffThreadRunner]; never throws.
GameArt resolveGameArtSync(ArtQuery query, ArtRoots roots) {
  try {
    return _resolve(query, roots);
  } catch (_) {
    return GameArt.placeholder;
  }
}

/// Batch form of [resolveGameArtSync] for one off-thread hop.
Map<String, GameArt> resolveGameArtBatchSync(
  List<ArtQuery> queries,
  ArtRoots roots,
) => {for (final query in queries) query.id: resolveGameArtSync(query, roots)};

GameArt _resolve(ArtQuery query, ArtRoots roots) {
  final art = _resolveLocal(query, roots);
  final autoRoot = roots.autoRoot;
  if (autoRoot == null) {
    return art;
  }
  return withAutoArtSync(art, query, roots);
}

/// Slots of [query] whose user chose "Reset" in Manage Media (a durable
/// `<slot>.default` marker). M98 treats them as a manual choice.
Set<ArtSlot> resetSlotsSync(ArtQuery query, ArtRoots roots) {
  final custom = roots.customRoot;
  if (custom == null) {
    return const {};
  }
  final dir = gameArtDirectory(custom, query.id);
  return {
    for (final slot in ArtSlot.values)
      if (_exists(gameArtResetPath(dir, slot))) slot,
  };
}

/// Resolution without automatic art (exactly the pre-M98 order).
GameArt resolveLocalGameArtSync(ArtQuery query, ArtRoots roots) {
  try {
    return _resolveLocal(query, roots);
  } catch (_) {
    return GameArt.placeholder;
  }
}

/// M98: fill the slots of [art] that nothing local filled from the
/// automatic-artwork cache under [ArtRoots.autoRoot]. A slot is filled only
/// when it has no user override, no reset marker and no store art (the
/// extracted exe icon standing in for a cover counts as empty). Never
/// throws; a missing cache returns [art] unchanged.
GameArt withAutoArtSync(GameArt art, ArtQuery query, ArtRoots roots) {
  final autoRoot = roots.autoRoot;
  if (autoRoot == null) {
    return art;
  }
  final cached = autoArtCachedSlots(autoRoot, query);
  if (cached.isEmpty) {
    return art;
  }
  final reset = resetSlotsSync(query, roots);
  bool open(ArtSlot slot) {
    if (art.overrides.contains(slot) || reset.contains(slot)) {
      return false;
    }
    final path = art.pathFor(slot);
    if (path == null) {
      return true;
    }
    return slot == ArtSlot.cover && art.sourceFor(slot) == ArtSource.icon;
  }

  final filled = <ArtSlot>{
    for (final entry in cached.entries)
      if (open(entry.key)) entry.key,
  };
  if (filled.isEmpty) {
    return art;
  }
  final coverFilled = filled.contains(ArtSlot.cover);
  final plain =
      art.source == ArtSource.placeholder || art.source == ArtSource.icon;
  return GameArt(
    source: plain && coverFilled ? ArtSource.online : art.source,
    cover: coverFilled ? cached[ArtSlot.cover] : art.cover,
    hero: filled.contains(ArtSlot.hero) ? cached[ArtSlot.hero] : art.hero,
    logo: filled.contains(ArtSlot.logo) ? cached[ArtSlot.logo] : art.logo,
    icon: art.icon,
    overrides: art.overrides,
    defaultSource: art.defaultSource,
    autoSlots: filled,
  );
}

GameArt _resolveLocal(ArtQuery query, ArtRoots roots) {
  final defaults = _resolveDefaults(query, roots);
  final custom = roots.customRoot;
  if (custom != null) {
    final dir = gameArtDirectory(custom, query.id);
    final names = _listNames(dir);
    final legacy = p.join(custom, artSlugFor(query.displayName));
    final legacyNames = _listNames(legacy);
    String? slotPath(ArtSlot slot, List<String> stems) {
      final owned = _pick(dir, names, stems);
      if (owned != null) return owned;
      if (File(gameArtResetPath(dir, slot)).existsSync()) return null;
      return _pick(legacy, legacyNames, stems);
    }

    final cover = slotPath(ArtSlot.cover, const ['cover', 'box', 'grid']);
    final hero = slotPath(ArtSlot.hero, const ['hero', 'background']);
    final logo = slotPath(ArtSlot.logo, const ['logo']);
    final icon = slotPath(ArtSlot.icon, const ['icon']);
    if (cover != null || hero != null || logo != null || icon != null) {
      return GameArt(
        source: ArtSource.custom,
        cover: cover ?? defaults.cover,
        hero: hero ?? defaults.hero,
        logo: logo ?? defaults.logo,
        icon: icon ?? defaults.icon ?? query.iconPath,
        defaultSource: defaults.source,
        overrides: {
          if (cover != null) ArtSlot.cover,
          if (hero != null) ArtSlot.hero,
          if (logo != null) ArtSlot.logo,
          if (icon != null) ArtSlot.icon,
        },
      );
    }
  }
  return defaults;
}

GameArt _resolveDefaults(ArtQuery query, ArtRoots roots) {
  final appId = steamAppIdFor(query.targetValue);
  if (appId != null) {
    final steam = _resolveSteam(appId, roots);
    if (steam != null) {
      return steam;
    }
  }

  if (roots.gogWebcacheDirs.isNotEmpty) {
    final productId = gogProductIdFor(query.targetValue);
    if (productId != null) {
      final gog = _resolveGog(productId, roots);
      if (gog != null) {
        return gog;
      }
    }
  }

  final icon = query.iconPath;
  final kind = query.targetKind;
  final target = query.targetValue;
  if (icon != null &&
      target != null &&
      (kind == LaunchTargetKind.windowsExecutable ||
          kind == LaunchTargetKind.windowsShortcut ||
          kind == LaunchTargetKind.windowsEmulated) &&
      File(target).existsSync() &&
      _pngLargerThanOnePixel(icon)) {
    return GameArt(source: ArtSource.icon, cover: icon, icon: icon);
  }
  return GameArt.placeholder;
}

GameArt? _resolveSteam(String appId, ArtRoots roots) {
  String? cover;
  String? hero;
  String? logo;
  for (final grid in roots.steamGridDirs) {
    logo ??= _firstFile(grid, ['${appId}_logo.png', '${appId}_logo.webp']);
    cover ??= _firstFile(grid, [
      '${appId}p.png',
      '${appId}p.jpg',
      '${appId}p.webp',
    ]);
    hero ??= _firstFile(grid, [
      '${appId}_hero.png',
      '${appId}_hero.jpg',
      '${appId}_hero.webp',
    ]);
  }
  for (final cache in roots.steamLibraryCaches) {
    if (cover != null && hero != null && logo != null) {
      break;
    }
    logo ??= _firstFile(cache, [
      '${appId}_logo.png',
      '${appId}_library_logo.png',
    ]);
    // Pre-2024 flat layout: <appid>_library_600x900.jpg etc.
    cover ??= _firstFile(cache, [
      '${appId}_library_600x900_2x.jpg',
      '${appId}_library_600x900.jpg',
      '${appId}_library_600x900.png',
    ]);
    hero ??= _firstFile(cache, [
      '${appId}_library_hero.jpg',
      '${appId}_library_hero.png',
    ]);
    // Newer layout: <appid>/library_600x900.jpg, sometimes one hashed
    // subfolder deeper.
    final dir = p.join(cache, appId);
    if (_isDir(dir)) {
      final files = _filesDepth2(dir);
      cover ??= _byStem(files, const [
        'library_600x900_2x',
        'library_600x900',
        'library_capsule',
      ]);
      hero ??= _byStem(files, const ['library_hero']);
      logo ??= _byStem(files, const ['logo', 'library_logo']);
      cover ??= _byStem(files, const ['header']);
    }
    cover ??= _firstFile(cache, ['${appId}_header.jpg', '${appId}_header.png']);
  }
  if (cover == null && hero == null && logo == null) {
    return null;
  }
  return GameArt(source: ArtSource.steam, cover: cover, hero: hero, logo: logo);
}

GameArt? _resolveGog(String productId, ArtRoots roots) {
  for (final root in roots.gogWebcacheDirs) {
    final dir = p.join(root, productId);
    final files = _filesDepth2(dir).where(_isImage).toList()..sort();
    if (files.isEmpty) {
      continue;
    }
    String? match(String needle) {
      for (final file in files) {
        if (p.basename(file).toLowerCase().contains(needle)) {
          return file;
        }
      }
      return null;
    }

    final cover = match('vertical_cover') ?? match('cover') ?? match('boxart');
    final hero = match('background') ?? match('hero');
    if (cover != null || hero != null) {
      return GameArt(source: ArtSource.gog, cover: cover, hero: hero);
    }
  }
  return null;
}

const _imageExtensions = {'.jpg', '.jpeg', '.png', '.webp'};

bool _isImage(String path) =>
    _imageExtensions.contains(p.extension(path).toLowerCase());

String? _pick(String dir, List<String> names, List<String> stems) {
  for (final stem in stems) {
    for (final name in names) {
      if (p.basenameWithoutExtension(name).toLowerCase() == stem &&
          _isImage(name) &&
          _nonEmpty(p.join(dir, name))) {
        return p.join(dir, name);
      }
    }
  }
  return null;
}

String? _byStem(List<String> files, List<String> stems) {
  for (final stem in stems) {
    for (final file in files) {
      if (p.basenameWithoutExtension(file).toLowerCase() == stem &&
          _isImage(file) &&
          _nonEmpty(file)) {
        return file;
      }
    }
  }
  return null;
}

String? _firstFile(String dir, List<String> names) {
  for (final name in names) {
    final path = p.join(dir, name);
    if (_nonEmpty(path)) {
      return path;
    }
  }
  return null;
}

bool _nonEmpty(String path) {
  try {
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  } on FileSystemException {
    return false;
  }
}

bool _exists(String path) {
  try {
    return File(path).existsSync();
  } on FileSystemException {
    return false;
  }
}

bool _isDir(String path) {
  try {
    return Directory(path).existsSync();
  } on FileSystemException {
    return false;
  }
}

List<String> _listDirs(String path) {
  try {
    final dir = Directory(path);
    if (!dir.existsSync()) {
      return const [];
    }
    return [
      for (final entry in dir.listSync(followLinks: false))
        if (entry is Directory) entry.path,
    ]..sort();
  } on FileSystemException {
    return const [];
  }
}

List<String> _listNames(String path) {
  try {
    final dir = Directory(path);
    if (!dir.existsSync()) {
      return const [];
    }
    return [
      for (final entry in dir.listSync(followLinks: false))
        p.basename(entry.path),
    ]..sort();
  } on FileSystemException {
    return const [];
  }
}

/// Files in [dir] and its immediate subfolders (Steam hashed subfolders).
List<String> _filesDepth2(String dir) {
  final out = <String>[];
  try {
    final root = Directory(dir);
    if (!root.existsSync()) {
      return out;
    }
    for (final entry in root.listSync(followLinks: false)) {
      if (entry is File) {
        out.add(entry.path);
      } else if (entry is Directory) {
        for (final child in entry.listSync(followLinks: false)) {
          if (child is File) {
            out.add(child.path);
          }
        }
      }
    }
  } on FileSystemException {
    // Unreadable folder: whatever was listed so far.
  }
  return out;
}

/// The scan placeholder is a 1x1 PNG; generated and extracted tiles are
/// larger.
bool _pngLargerThanOnePixel(String path) {
  RandomAccessFile? raf;
  try {
    raf = File(path).openSync();
    final header = raf.readSync(24);
    if (header.length < 24 || header[1] != 0x50 || header[2] != 0x4E) {
      return false;
    }
    int be(int o) =>
        (header[o] << 24) |
        (header[o + 1] << 16) |
        (header[o + 2] << 8) |
        header[o + 3];
    return be(16) > 1 || be(20) > 1;
  } on FileSystemException {
    return false;
  } finally {
    raf?.closeSync();
  }
}

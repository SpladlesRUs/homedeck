/// M97 RetroAchievements game matching: the ROM hash RetroAchievements
/// links to a game ("Supported Game Files"), computed locally.
///
/// RetroAchievements identifies a game by an MD5 of the ROM contents, using
/// the per-console rules of its emulator library rcheevos
/// (`src/hash/rc_hash.c`, `rc_hash_rom.c`). HomeDeck implements only the
/// cartridge consoles whose rule is the whole file or the file minus a
/// fixed header; disc images, archives and consoles with other rules are
/// "not supported" (no request is made for them). Titles are never used to
/// match: RetroAchievements titles, No-Intro names and HomeDeck display
/// names differ too often, and a wrong match would show another game's
/// progress.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// rcheevos `MAX_BUFFER_SIZE`: files are hashed up to 64 MiB. Larger files
/// are not matched (rcheevos would hash a truncated buffer whose size also
/// drives the SNES / PCE header rule; skipping them avoids a wrong hash).
const int kRetroMaxRomBytes = 64 * 1024 * 1024;

/// RetroAchievements console IDs (rcheevos `rc_consoles.h`).
abstract final class RetroConsole {
  static const megaDrive = 1;
  static const nintendo64 = 2;
  static const superNintendo = 3;
  static const gameBoy = 4;
  static const gameBoyAdvance = 5;
  static const gameBoyColor = 6;
  static const nintendo = 7;
  static const pcEngine = 8;
  static const masterSystem = 11;
  static const atariLynx = 13;
  static const neoGeoPocket = 14;
  static const gameGear = 15;
  static const atari2600 = 25;
  static const wonderSwan = 53;
}

/// File extension (lowercase, no dot) → RetroAchievements console for the
/// ROM types HomeDeck scans and can hash. `smd` (interleaved Mega Drive
/// dumps) is left out: rcheevos does not de-interleave it either.
const Map<String, int> kRetroConsoleByExtension = {
  'nes': RetroConsole.nintendo,
  'sfc': RetroConsole.superNintendo,
  'smc': RetroConsole.superNintendo,
  'snes': RetroConsole.superNintendo,
  'gb': RetroConsole.gameBoy,
  'gbc': RetroConsole.gameBoyColor,
  'gba': RetroConsole.gameBoyAdvance,
  'n64': RetroConsole.nintendo64,
  'z64': RetroConsole.nintendo64,
  'v64': RetroConsole.nintendo64,
  'md': RetroConsole.megaDrive,
  'gen': RetroConsole.megaDrive,
  'sms': RetroConsole.masterSystem,
  'gg': RetroConsole.gameGear,
  'pce': RetroConsole.pcEngine,
  'a26': RetroConsole.atari2600,
  'lnx': RetroConsole.atariLynx,
  'ngp': RetroConsole.neoGeoPocket,
  'ws': RetroConsole.wonderSwan,
};

/// Console of the ROM at [path] by its extension, or null when HomeDeck
/// cannot hash that type.
int? retroConsoleForPath(String path) {
  final lower = path.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final slash = lower.lastIndexOf(RegExp(r'[\\/]'));
  if (dot < 0 || dot < slash || dot == lower.length - 1) {
    return null;
  }
  return kRetroConsoleByExtension[lower.substring(dot + 1)];
}

bool _startsWith(Uint8List bytes, List<int> magic) {
  if (bytes.length < magic.length) {
    return false;
  }
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) {
      return false;
    }
  }
  return true;
}

String _md5(List<int> bytes) => md5.convert(bytes).toString();

/// RetroAchievements hash of ROM [bytes] for [console] (lowercase hex MD5),
/// or null when the bytes are not a ROM of that console (N64 without a
/// known first byte) or the console is not supported.
String? retroHashBytes(int console, Uint8List bytes) {
  if (bytes.length > kRetroMaxRomBytes) {
    return null;
  }
  switch (console) {
    case RetroConsole.nintendo:
      // iNES / FDS header (16 bytes) is not part of the hash.
      if (bytes.length > 16 &&
          (_startsWith(bytes, const [0x4E, 0x45, 0x53, 0x1A]) ||
              _startsWith(bytes, const [0x46, 0x44, 0x53, 0x1A]))) {
        return _md5(Uint8List.sublistView(bytes, 16));
      }
      return _md5(bytes);
    case RetroConsole.superNintendo:
      // A 512-byte copier header: the size is 512 more than a multiple of
      // 8 KiB.
      if (bytes.length - (bytes.length ~/ 0x2000) * 0x2000 == 512) {
        return _md5(Uint8List.sublistView(bytes, 512));
      }
      return _md5(bytes);
    case RetroConsole.pcEngine:
      // rcheevos: `buffer_size & 512`.
      if (bytes.length & 512 != 0) {
        return _md5(Uint8List.sublistView(bytes, 512));
      }
      return _md5(bytes);
    case RetroConsole.atariLynx:
      // "LYNX\0" header (64 bytes).
      if (bytes.length > 64 &&
          _startsWith(bytes, const [0x4C, 0x59, 0x4E, 0x58, 0x00])) {
        return _md5(Uint8List.sublistView(bytes, 64));
      }
      return _md5(bytes);
    case RetroConsole.nintendo64:
      return _n64(bytes);
    case RetroConsole.megaDrive ||
        RetroConsole.gameBoy ||
        RetroConsole.gameBoyColor ||
        RetroConsole.gameBoyAdvance ||
        RetroConsole.masterSystem ||
        RetroConsole.gameGear ||
        RetroConsole.atari2600 ||
        RetroConsole.neoGeoPocket ||
        RetroConsole.wonderSwan:
      return _md5(bytes);
    default:
      return null;
  }
}

/// N64 dumps come in three byte orders; the hash is of the big-endian
/// (z64) form. 64DD images (first byte 0xE8 / 0x22) hash as they are.
String? _n64(Uint8List bytes) {
  if (bytes.isEmpty) {
    return null;
  }
  final first = bytes[0];
  if (first == 0x80 || first == 0xE8 || first == 0x22) {
    return _md5(bytes);
  }
  if (first != 0x37 && first != 0x40) {
    return null;
  }
  final out = Uint8List.fromList(bytes);
  if (first == 0x37) {
    // v64: swap each 16-bit pair.
    for (var i = 0; i + 1 < out.length; i += 2) {
      final a = out[i];
      out[i] = out[i + 1];
      out[i + 1] = a;
    }
  } else {
    // n64: reverse each 32-bit word.
    for (var i = 0; i + 3 < out.length; i += 4) {
      final a = out[i];
      final b = out[i + 1];
      out[i] = out[i + 3];
      out[i + 1] = out[i + 2];
      out[i + 2] = b;
      out[i + 3] = a;
    }
  }
  return _md5(out);
}

/// One ROM to hash: its path, console, and the size / modified time the
/// cached hash is keyed on.
typedef RetroRomFile = ({String path, int console});

/// A computed hash (null when the file is unreadable, too large or not a
/// ROM of its console) with the file stamp it was computed for.
typedef RetroRomHash = ({String? md5, int size, int modifiedMs});

/// Hashes [files] (blocking IO: run off the UI isolate). [known] holds
/// earlier results; a file whose size and modified time match is not read
/// again.
Map<String, RetroRomHash> retroHashFilesSync(
  List<RetroRomFile> files, {
  Map<String, RetroRomHash> known = const {},
}) {
  final out = <String, RetroRomHash>{};
  for (final file in files) {
    try {
      final stat = File(file.path).statSync();
      if (stat.type != FileSystemEntityType.file) {
        continue;
      }
      final size = stat.size;
      final modifiedMs = stat.modified.millisecondsSinceEpoch;
      final previous = known[file.path];
      if (previous != null &&
          previous.size == size &&
          previous.modifiedMs == modifiedMs) {
        out[file.path] = previous;
        continue;
      }
      final hash = size > kRetroMaxRomBytes
          ? null
          : retroHashBytes(file.console, File(file.path).readAsBytesSync());
      out[file.path] = (md5: hash, size: size, modifiedMs: modifiedMs);
    } on FileSystemException {
      // Unreadable: no match.
    }
  }
  return out;
}

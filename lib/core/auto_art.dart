import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

// M98 automatic artwork (opt-in, off by default). See docs/DECISIONS.md
// "M98 Automatic artwork". Two keyless sources, exact matches only:
//
// * Steam's public CDN for a game whose target is `steam://…/<appid>`:
//   cover (`library_600x900.jpg`), hero (`library_hero.jpg`), logo
//   (`logo.png`).
// * libretro-thumbnails (raw GitHub) for a ROM whose file name is an exact
//   No-Intro name and whose extension names exactly one system: cover
//   (`Named_Boxarts/<name>.png`).
//
// Downloads fill only empty slots and live in their own cache
// (`<support>/art-auto`), apart from the user's own art
// (`<support>/art/games/<id>/`), which they can never replace. No API key,
// credential, cookie or query string is ever sent; nothing here logs a URL.

/// Which keyless source an exact match comes from.
enum AutoArtProvider { steam, libretro }

/// Slots each provider can fill.
const Map<AutoArtProvider, List<ArtSlot>> kAutoArtSlots = {
  AutoArtProvider.steam: [ArtSlot.cover, ArtSlot.hero, ArtSlot.logo],
  AutoArtProvider.libretro: [ArtSlot.cover],
};

/// ROM extension → libretro-thumbnails system repository, only for
/// extensions that name exactly one system. Disc images (`iso`, `bin`,
/// `cue`, `chd`, `cso`, `pbp`, …) and archives (`zip`, `7z`) are absent:
/// their system is uncertain, so they download nothing.
const Map<String, String> kLibretroSystems = {
  'nes': 'Nintendo_-_Nintendo_Entertainment_System',
  'sfc': 'Nintendo_-_Super_Nintendo_Entertainment_System',
  'smc': 'Nintendo_-_Super_Nintendo_Entertainment_System',
  'n64': 'Nintendo_-_Nintendo_64',
  'z64': 'Nintendo_-_Nintendo_64',
  'v64': 'Nintendo_-_Nintendo_64',
  'gb': 'Nintendo_-_Game_Boy',
  'gbc': 'Nintendo_-_Game_Boy_Color',
  'gba': 'Nintendo_-_Game_Boy_Advance',
  'nds': 'Nintendo_-_Nintendo_DS',
  'md': 'Sega_-_Mega_Drive_-_Genesis',
  'gen': 'Sega_-_Mega_Drive_-_Genesis',
  'smd': 'Sega_-_Mega_Drive_-_Genesis',
  'sms': 'Sega_-_Master_System_-_Mark_III',
  'gg': 'Sega_-_Game_Gear',
  'pce': 'NEC_-_PC_Engine_-_TurboGrafx_16',
  'a26': 'Atari_-_2600',
  'lnx': 'Atari_-_Lynx',
  'ws': 'Bandai_-_WonderSwan',
  'ngp': 'SNK_-_Neo_Geo_Pocket',
};

/// One exact match: [provider] plus its key (a Steam appid, or a
/// libretro system repository and No-Intro name).
class AutoArtIdentity {
  const AutoArtIdentity.steam(String appId)
    : provider = AutoArtProvider.steam,
      key = appId,
      system = null;

  const AutoArtIdentity.libretro(String this.system, String name)
    : provider = AutoArtProvider.libretro,
      key = name;

  final AutoArtProvider provider;

  /// Steam appid, or the libretro thumbnail name (already `_`-escaped).
  final String key;

  /// libretro system repository, e.g. `Nintendo_-_Game_Boy`.
  final String? system;

  List<ArtSlot> get slots => kAutoArtSlots[provider]!;

  /// Folder under `<support>/art-auto` (fixed alphabet, bounded length).
  String directory(String root) => switch (provider) {
    AutoArtProvider.steam => p.join(root, 'steam', key),
    AutoArtProvider.libretro => p.join(
      root,
      'libretro',
      sha256.convert(utf8.encode('$system/$key')).toString(),
    ),
  };

  /// Remote asset for [slot] (a fixed file name per slot).
  String asset(ArtSlot slot) => switch ((provider, slot)) {
    (AutoArtProvider.steam, ArtSlot.cover) => 'library_600x900.jpg',
    (AutoArtProvider.steam, ArtSlot.hero) => 'library_hero.jpg',
    (AutoArtProvider.steam, ArtSlot.logo) => 'logo.png',
    (AutoArtProvider.libretro, ArtSlot.cover) => 'Named_Boxarts/$key.png',
    _ => throw ArgumentError.value(slot, 'slot'),
  };

  /// The request URL for [slot]: the provider's fixed public origin, or
  /// `<loopback>/<provider>/…` when [loopback] is set (CI / device fake).
  Uri url(ArtSlot slot, {Uri? loopback}) {
    final segments = switch (provider) {
      AutoArtProvider.steam => [
        'store_item_assets',
        'steam',
        'apps',
        key,
        asset(slot),
      ],
      AutoArtProvider.libretro => [
        'libretro-thumbnails',
        system!,
        'master',
        'Named_Boxarts',
        '$key.png',
      ],
    };
    if (loopback != null) {
      return loopback.replace(pathSegments: [provider.name, ...segments]);
    }
    return Uri(
      scheme: 'https',
      host: switch (provider) {
        AutoArtProvider.steam => kSteamArtHost,
        AutoArtProvider.libretro => kLibretroArtHost,
      },
      pathSegments: segments,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AutoArtIdentity &&
      other.provider == provider &&
      other.key == key &&
      other.system == system;

  @override
  int get hashCode => Object.hash(provider, key, system);
}

const String kSteamArtHost = 'shared.steamstatic.com';
const String kLibretroArtHost = 'raw.githubusercontent.com';

/// Why a game was not matched: [identity] set, or [reason] (a fixed code,
/// never a title or path) for an uncertain match. Both null: no provider
/// covers this kind of game (not counted).
class AutoArtMatch {
  const AutoArtMatch.exact(AutoArtIdentity this.identity) : reason = null;
  const AutoArtMatch.uncertain(String this.reason) : identity = null;
  const AutoArtMatch.none() : identity = null, reason = null;

  final AutoArtIdentity? identity;
  final String? reason;
}

/// No-Intro style: a title, then one or more `(…)` / `[…]` groups (region,
/// revision). A bare title ("tetris") may be a user rename: uncertain.
final RegExp _noIntroName = RegExp(
  r'^[^()\[\]]*[^\s()\[\]][^()\[\]]* \([^()]+\)( ?[(\[][^()\[\]]+[)\]])*$',
);

/// libretro's thumbnail file-name rule: these characters become `_`.
String libretroThumbnailName(String name) =>
    name.replaceAll(RegExp(r'[&*/:`<>?\\|"]'), '_');

/// The exact match for [query], or why it is uncertain. Pure; no IO.
AutoArtMatch autoArtMatchFor(ArtQuery query) {
  final appId = steamAppIdFor(query.targetValue);
  if (appId != null) {
    if (appId.length > 10 || appId == '0') {
      return const AutoArtMatch.uncertain('bad_appid');
    }
    return AutoArtMatch.exact(AutoArtIdentity.steam(appId));
  }
  final rom = query.romPath;
  if (query.targetKind != LaunchTargetKind.windowsEmulated ||
      rom == null ||
      rom.trim().isEmpty) {
    return const AutoArtMatch.none();
  }
  final base = rom.split(RegExp(r'[\\/]')).last;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) {
    return const AutoArtMatch.uncertain('no_extension');
  }
  final ext = base.substring(dot + 1).toLowerCase();
  final system = kLibretroSystems[ext];
  if (system == null) {
    return const AutoArtMatch.uncertain('ambiguous_system');
  }
  final stem = base.substring(0, dot).trim();
  if (stem.isEmpty || stem.length > 200 || !_noIntroName.hasMatch(stem)) {
    return const AutoArtMatch.uncertain('not_exact_name');
  }
  return AutoArtMatch.exact(
    AutoArtIdentity.libretro(system, libretroThumbnailName(stem)),
  );
}

/// Cached file of [slot] for [identity] (`<slot>.png`).
String autoArtFilePath(String root, AutoArtIdentity identity, ArtSlot slot) =>
    p.join(identity.directory(root), '${slot.name}.png');

/// "Not on the server" marker for [slot] (`<slot>.miss`): the background
/// pass does not ask again; "Download missing artwork now" does.
String autoArtMissPath(String root, AutoArtIdentity identity, ArtSlot slot) =>
    p.join(identity.directory(root), '${slot.name}.miss');

/// Per-slot provenance (`<slot>.source`): `provider=steam asset=logo.png`.
String autoArtSourcePath(String root, AutoArtIdentity identity, ArtSlot slot) =>
    p.join(identity.directory(root), '${slot.name}.source');

/// Cached automatic art for [query] (slot → file). Blocking IO; never
/// throws.
Map<ArtSlot, String> autoArtCachedSlots(String root, ArtQuery query) {
  final identity = autoArtMatchFor(query).identity;
  if (identity == null) {
    return const {};
  }
  final out = <ArtSlot, String>{};
  for (final slot in identity.slots) {
    final path = autoArtFilePath(root, identity, slot);
    try {
      final file = File(path);
      if (file.existsSync() && file.lengthSync() > 0) {
        out[slot] = path;
      }
    } on FileSystemException {
      // Unreadable: treat as not cached.
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Planning (off-thread).

/// One download: [slot] of [identity], for the games in [gameIds].
class AutoArtJob {
  const AutoArtJob(this.identity, this.slot, this.gameIds);

  final AutoArtIdentity identity;
  final ArtSlot slot;
  final List<String> gameIds;
}

class AutoArtPlan {
  const AutoArtPlan({
    this.jobs = const [],
    this.skippedUncertain = 0,
    this.skippedManual = 0,
    this.cached = 0,
    this.knownMissing = 0,
    this.reasons = const {},
  });

  final List<AutoArtJob> jobs;

  /// Games with no exact match (see [reasons]).
  final int skippedUncertain;

  /// Empty-by-store slots the user filled or reset by hand.
  final int skippedManual;

  /// Slots already in the cache (no request).
  final int cached;

  /// Slots the server did not have last time (no request unless retried).
  final int knownMissing;

  /// Uncertain reason → games.
  final Map<String, int> reasons;
}

/// Decide which slots to download for [queries]. [roots] is read without
/// automatic art. A slot is wanted only when no store art, user override
/// or reset marker fills it (the exe icon standing in for a cover counts as
/// empty) and nothing is cached. [retryMisses]: also ask again for slots
/// the server lacked last time. Blocking IO; never throws.
AutoArtPlan planAutoArtSync(
  List<ArtQuery> queries,
  ArtRoots roots,
  String autoRoot, {
  bool retryMisses = false,
}) {
  final local = roots.withAutoRoot(null);
  final jobs = <(AutoArtIdentity, ArtSlot), List<String>>{};
  final reasons = <String, int>{};
  var uncertain = 0;
  var manual = 0;
  var cached = 0;
  var missing = 0;
  for (final query in queries) {
    try {
      final match = autoArtMatchFor(query);
      final reason = match.reason;
      if (reason != null) {
        uncertain++;
        reasons[reason] = (reasons[reason] ?? 0) + 1;
        continue;
      }
      final identity = match.identity;
      if (identity == null) {
        continue;
      }
      final art = resolveLocalGameArtSync(query, local);
      final reset = resetSlotsSync(query, local);
      for (final slot in identity.slots) {
        if (art.overrides.contains(slot) || reset.contains(slot)) {
          manual++;
          continue;
        }
        final source = art.sourceFor(slot);
        if (art.pathFor(slot) != null && source.isArt) {
          continue;
        }
        if (_nonEmptyFile(autoArtFilePath(autoRoot, identity, slot))) {
          cached++;
          continue;
        }
        if (!retryMisses &&
            File(autoArtMissPath(autoRoot, identity, slot)).existsSync()) {
          missing++;
          continue;
        }
        (jobs[(identity, slot)] ??= []).add(query.id);
      }
    } catch (_) {
      // One unreadable game never stops the plan.
    }
  }
  return AutoArtPlan(
    jobs: [
      for (final entry in jobs.entries)
        AutoArtJob(entry.key.$1, entry.key.$2, entry.value),
    ],
    skippedUncertain: uncertain,
    skippedManual: manual,
    cached: cached,
    knownMissing: missing,
    reasons: reasons,
  );
}

bool _nonEmptyFile(String path) {
  try {
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  } on FileSystemException {
    return false;
  }
}

// ---------------------------------------------------------------------------
// Transport.

/// A finished response (body already bounded by [AutoArtClient.maxBytes]).
class AutoArtResponse {
  const AutoArtResponse({
    required this.statusCode,
    this.contentType,
    this.bytes,
    this.retryAfter,
  });

  final int statusCode;

  /// `type/subtype`, lowercase, parameters stripped.
  final String? contentType;
  final Uint8List? bytes;
  final Duration? retryAfter;
}

/// Why a request produced no response.
enum AutoArtFailureKind { offline, timeout, oversize, refused }

class AutoArtFailure implements Exception {
  const AutoArtFailure(this.kind);
  final AutoArtFailureKind kind;
  @override
  String toString() => 'AutoArtFailure(${kind.name})';
}

/// One GET. Implementations must not follow redirects, send credentials or
/// cookies, or read more than [AutoArtClient.maxBytes].
abstract class AutoArtClient {
  /// Largest accepted image (declared and streamed).
  static const int maxBytes = 12 * 1024 * 1024;

  /// Connect limit and whole-request limit.
  static const Duration connectTimeout = Duration(seconds: 10);
  static const Duration requestTimeout = Duration(seconds: 25);

  Future<AutoArtResponse> get(Uri url);
}

/// Under `flutter test` and on hosts without a runner: refuses every
/// request before any socket is opened.
class NoNetworkAutoArtClient implements AutoArtClient {
  const NoNetworkAutoArtClient();
  @override
  Future<AutoArtResponse> get(Uri url) async =>
      throw const AutoArtFailure(AutoArtFailureKind.refused);
}

/// `http://127.0.0.1:<port>` (or `[::1]`) from `HOMEDECK_AUTOART_BASE_URL`,
/// else null. Anything else is ignored: the override can only point at a
/// local fake, never at another remote host.
Uri? autoArtLoopbackBase(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.scheme != 'http' ||
      (uri.host != '127.0.0.1' && uri.host != '::1') ||
      !uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.query.isNotEmpty ||
      uri.fragment.isNotEmpty) {
    return null;
  }
  return Uri(scheme: 'http', host: uri.host, port: uri.port);
}

/// Whether [url] is one HomeDeck may request: the two public origins over
/// HTTPS (port 443, no query, no user info), or the loopback fake.
bool autoArtUrlAllowed(Uri url, {Uri? loopback}) {
  if (url.userInfo.isNotEmpty ||
      url.query.isNotEmpty ||
      url.fragment.isNotEmpty) {
    return false;
  }
  if (loopback != null) {
    return url.scheme == loopback.scheme &&
        url.host == loopback.host &&
        url.port == loopback.port;
  }
  return url.scheme == 'https' &&
      url.port == 443 &&
      ((url.host == kSteamArtHost &&
              url.path.startsWith('/store_item_assets/steam/apps/')) ||
          (url.host == kLibretroArtHost &&
              url.path.startsWith('/libretro-thumbnails/')));
}

/// dart:io transport: no redirects, identity encoding, bounded body.
class IoAutoArtClient implements AutoArtClient {
  IoAutoArtClient({this.loopback, HttpClient Function()? client})
    : _client = client ?? HttpClient.new;

  final Uri? loopback;
  final HttpClient Function() _client;

  @override
  Future<AutoArtResponse> get(Uri url) async {
    if (!autoArtUrlAllowed(url, loopback: loopback)) {
      throw const AutoArtFailure(AutoArtFailureKind.refused);
    }
    final client = _client()
      ..connectionTimeout = AutoArtClient.connectTimeout
      ..autoUncompress = false
      ..findProxy = loopback != null
          ? ((_) => 'DIRECT')
          : HttpClient.findProxyFromEnvironment;
    try {
      return await (() async {
        final request = await client.getUrl(url);
        request.followRedirects = false;
        request.persistentConnection = false;
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        request.headers.set(HttpHeaders.acceptHeader, 'image/png, image/jpeg');
        request.headers.set(HttpHeaders.userAgentHeader, 'HomeDeck');
        final response = await request.close();
        final type = response.headers.contentType?.mimeType.toLowerCase();
        Duration? retryAfter;
        final retry = int.tryParse(
          response.headers.value(HttpHeaders.retryAfterHeader)?.trim() ?? '',
        );
        if (retry != null && retry >= 0) {
          retryAfter = Duration(seconds: retry);
        }
        if (response.statusCode != 200) {
          await response.drain<void>().catchError((_) {});
          return AutoArtResponse(
            statusCode: response.statusCode,
            contentType: type,
            retryAfter: retryAfter,
          );
        }
        if (response.headers.value(HttpHeaders.contentEncodingHeader) != null &&
            response.headers.value(HttpHeaders.contentEncodingHeader) !=
                'identity') {
          throw const AutoArtFailure(AutoArtFailureKind.refused);
        }
        if (response.contentLength > AutoArtClient.maxBytes) {
          throw const AutoArtFailure(AutoArtFailureKind.oversize);
        }
        if (type != 'image/png' && type != 'image/jpeg') {
          // Do not read a body we will not use.
          return AutoArtResponse(statusCode: 200, contentType: type);
        }
        final out = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (out.length + chunk.length > AutoArtClient.maxBytes) {
            throw const AutoArtFailure(AutoArtFailureKind.oversize);
          }
          out.add(chunk);
        }
        return AutoArtResponse(
          statusCode: 200,
          contentType: type,
          bytes: out.takeBytes(),
        );
      })().timeout(AutoArtClient.requestTimeout);
    } on AutoArtFailure {
      rethrow;
    } on TimeoutException {
      throw const AutoArtFailure(AutoArtFailureKind.timeout);
    } on SocketException catch (e) {
      throw AutoArtFailure(
        e.message.toLowerCase().contains('timed out')
            ? AutoArtFailureKind.timeout
            : AutoArtFailureKind.offline,
      );
    } on HandshakeException {
      throw const AutoArtFailure(AutoArtFailureKind.offline);
    } on HttpException {
      throw const AutoArtFailure(AutoArtFailureKind.offline);
    } catch (_) {
      throw const AutoArtFailure(AutoArtFailureKind.offline);
    } finally {
      client.close(force: true);
    }
  }
}

// ---------------------------------------------------------------------------
// Validation and cache writes (worker isolate).

/// Total size the cache may reach before the oldest files are removed.
const int kAutoArtCacheBytes = 256 * 1024 * 1024;

/// Decode [bytes] as one static PNG or JPEG (dimensions checked before
/// pixels), bound it to [maxSide] and re-encode as PNG, so whatever the
/// server sent, only plain pixels are stored. Throws [FormatException].
Uint8List normalizeAutoArt(Uint8List bytes, {int maxSide = 1920}) {
  if (bytes.isEmpty || bytes.length > AutoArtClient.maxBytes) {
    throw const FormatException('size');
  }
  final decoders = <img.Decoder>[
    img.PngDecoder(maxPixels: 8000000),
    img.JpegDecoder(maxPixels: 8000000),
  ];
  final decoder = decoders.where((d) => d.isValidFile(bytes)).firstOrNull;
  final info = decoder?.startDecode(bytes);
  if (info == null ||
      info.width <= 1 ||
      info.height <= 1 ||
      info.width > 4096 ||
      info.height > 4096 ||
      info.width * info.height > 8000000 ||
      info.numFrames != 1) {
    throw const FormatException('image');
  }
  final image = decoder!.decodeFrame(0);
  if (image == null) {
    throw const FormatException('image');
  }
  final oriented = img.bakeOrientation(image);
  final small = oriented.width > maxSide || oriented.height > maxSide
      ? img.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? maxSide : null,
          height: oriented.height > oriented.width ? maxSide : null,
        )
      : oriented;
  return Uint8List.fromList(img.encodePng(small));
}

/// Validate, then write [bytes] atomically as [slot] of [identity]
/// (temp file, flush, rename), record its source, drop any miss marker,
/// and keep the cache under [capBytes]. Returns false (writing nothing)
/// for an invalid image. Blocking IO.
bool storeAutoArtSync({
  required String root,
  required AutoArtIdentity identity,
  required ArtSlot slot,
  required Uint8List bytes,
  int capBytes = kAutoArtCacheBytes,
}) {
  final Uint8List png;
  try {
    png = normalizeAutoArt(bytes, maxSide: slot == ArtSlot.hero ? 1920 : 1200);
  } on FormatException {
    return false;
  } catch (_) {
    return false;
  }
  final target = autoArtFilePath(root, identity, slot);
  final dir = Directory(p.dirname(target));
  dir.createSync(recursive: true);
  final temp = File('$target.part');
  temp.writeAsBytesSync(png, flush: true);
  final file = File(target);
  if (file.existsSync()) {
    file.deleteSync();
  }
  temp.renameSync(target);
  File(autoArtSourcePath(root, identity, slot)).writeAsStringSync(
    'provider=${identity.provider.name} asset=${identity.asset(slot)}\n',
    flush: true,
  );
  final miss = File(autoArtMissPath(root, identity, slot));
  if (miss.existsSync()) {
    miss.deleteSync();
  }
  trimAutoArtCacheSync(root, capBytes: capBytes, keep: target);
  return true;
}

/// Record that the server has no [slot] for [identity]. Blocking IO.
void markAutoArtMissingSync(
  String root,
  AutoArtIdentity identity,
  ArtSlot slot,
) {
  final miss = File(autoArtMissPath(root, identity, slot));
  miss.parent.createSync(recursive: true);
  miss.writeAsStringSync('', flush: true);
}

/// Remove the oldest cached images under [root] until the total is at most
/// [capBytes]. Only `<slot>.png` files inside `art-auto` are ever removed
/// ([keep] never); the user's art lives elsewhere. Blocking IO.
void trimAutoArtCacheSync(String root, {required int capBytes, String? keep}) {
  final dir = Directory(root);
  if (!dir.existsSync()) {
    return;
  }
  final files = <(File, int, DateTime)>[];
  var total = 0;
  for (final entry in dir.listSync(recursive: true, followLinks: false)) {
    if (entry is! File || p.extension(entry.path) != '.png') {
      continue;
    }
    try {
      final stat = entry.statSync();
      files.add((entry, stat.size, stat.modified));
      total += stat.size;
    } on FileSystemException {
      // Skip.
    }
  }
  if (total <= capBytes) {
    return;
  }
  files.sort((a, b) => a.$3.compareTo(b.$3));
  for (final (file, size, _) in files) {
    if (total <= capBytes) {
      break;
    }
    if (file.path == keep) {
      continue;
    }
    try {
      file.deleteSync();
      total -= size;
    } on FileSystemException {
      // Skip.
    }
  }
}

// ---------------------------------------------------------------------------
// The background pass.

/// Counters of the current session (shown in `autoart-state` and the
/// Settings summary line). No titles, paths, URLs or keys.
class AutoArtCounts {
  const AutoArtCounts({
    this.queued = 0,
    this.fetched = 0,
    this.skippedUncertain = 0,
    this.skippedManual = 0,
    this.requests = 0,
    this.notFound = 0,
    this.failed = 0,
  });

  final int queued;
  final int fetched;
  final int skippedUncertain;
  final int skippedManual;
  final int requests;
  final int notFound;
  final int failed;
}

/// Opt-in downloader. Does nothing (no client, no IO) until [enabled] and
/// [gate] are both true; then runs one background pass per session (and
/// on [runNow]). Network IO is asynchronous on the UI isolate (sockets
/// never block it); decoding and file writes run via [offThread]. At most
/// [concurrency] requests are in flight; failures only change counters and
/// the summary line.
class AutoArtService extends ChangeNotifier {
  AutoArtService({
    required this.root,
    AutoArtClient Function()? client,
    this.loopback,
    OffThreadRunner offThread = runInline,
    Future<void> Function(Duration)? sleep,
    this.concurrency = 2,
  }) : _clientFactory = client,
       _offThread = offThread,
       _sleep = sleep ?? Future<void>.delayed;

  /// No root: [enabled] can be set but nothing is ever fetched or read.
  AutoArtService.disabled()
    : root = null,
      loopback = null,
      _clientFactory = null,
      _offThread = runInline,
      _sleep = Future<void>.delayed,
      concurrency = 2;

  /// Production: real HTTP only on Windows outside `flutter test`;
  /// `HOMEDECK_AUTOART_BASE_URL` may point it at a loopback fake.
  factory AutoArtService.forApp(String root) {
    final testing = Platform.environment.containsKey('FLUTTER_TEST');
    final loopback = autoArtLoopbackBase(
      Platform.environment['HOMEDECK_AUTOART_BASE_URL'],
    );
    return AutoArtService(
      root: root,
      loopback: loopback,
      client: Platform.isWindows && !testing
          ? () => IoAutoArtClient(loopback: loopback)
          : () => const NoNetworkAutoArtClient(),
      offThread: runInIsolate,
    );
  }

  /// `<support>/art-auto`.
  final String? root;
  final Uri? loopback;
  final AutoArtClient Function()? _clientFactory;
  final OffThreadRunner _offThread;
  final Future<void> Function(Duration) _sleep;
  final int concurrency;

  AutoArtClient? _client;
  bool _enabled = false;
  bool _gate = false;
  bool _ranThisSession = false;
  bool _running = false;
  bool _pendingRun = false;
  bool _pendingRetry = false;
  int _generation = 0;
  Completer<void>? _gateOpen;

  int _queued = 0;
  int _fetched = 0;
  int _uncertain = 0;
  int _manual = 0;
  int _requests = 0;
  int _notFound = 0;
  int _failed = 0;

  /// `idle`, `running`, `done`, `offline`, `rate_limited`.
  String _last = 'idle';

  /// Planning input: the library's art queries and local roots (null until
  /// the art cache knows its roots).
  List<ArtQuery> Function()? queries;
  ArtRoots Function()? roots;

  /// Called with the game ids whose art changed.
  void Function(Set<String> ids)? onArtChanged;

  bool get enabled => _enabled;
  bool get running => _running;

  Completer<void>? _idle;

  /// Completes when no pass is running (tests / proof).
  Future<void> get idle async {
    while (_running || _idle != null) {
      await (_idle?.future ?? Future<void>.value());
    }
  }

  String get last => _last;

  AutoArtCounts get counts => AutoArtCounts(
    queued: _queued,
    fetched: _fetched,
    skippedUncertain: _uncertain,
    skippedManual: _manual,
    requests: _requests,
    notFound: _notFound,
    failed: _failed,
  );

  /// The art cache's root while on; null keeps resolution unchanged.
  String? get readRoot => _enabled ? root : null;

  set enabled(bool value) {
    if (_enabled == value) {
      return;
    }
    _enabled = value;
    _generation++;
    if (!value) {
      _pendingRun = false;
      _pendingRetry = false;
      if (_running) {
        _last = 'idle';
      }
    }
    ScanTrace.write('autoart_enabled ${value ? 'yes' : 'no'}');
    notifyListeners();
    _maybeStart();
  }

  /// The scan / busy gate (true once scans have committed and the library
  /// is not empty). While false no request starts; a running pass waits.
  set gate(bool value) {
    if (_gate == value) {
      return;
    }
    _gate = value;
    if (value) {
      final open = _gateOpen;
      _gateOpen = null;
      open?.complete();
    }
    _maybeStart();
  }

  /// "Download missing artwork now": a pass that also retries slots the
  /// server lacked before. Ignored while off.
  void runNow() {
    if (!_enabled || root == null) {
      return;
    }
    _pendingRun = true;
    _pendingRetry = true;
    ScanTrace.write('autoart_run_now');
    if (!_running) {
      _maybeStart();
    }
  }

  void _maybeStart() {
    if (!_enabled || !_gate || _running || root == null) {
      return;
    }
    if (!_ranThisSession || _pendingRun) {
      final retry = _pendingRetry;
      _ranThisSession = true;
      _pendingRun = false;
      _pendingRetry = false;
      unawaited(_pass(retry));
    }
  }

  Future<void> _waitForGate() async {
    while (!_gate) {
      await (_gateOpen ??= Completer<void>()).future;
    }
  }

  Future<void> _pass(bool retryMisses) async {
    final autoRoot = root!;
    final generation = _generation;
    final queryFn = queries;
    final rootsFn = roots;
    if (queryFn == null || rootsFn == null) {
      return;
    }
    _running = true;
    _idle ??= Completer<void>();
    _last = 'running';
    _queued = 0;
    _fetched = 0;
    _uncertain = 0;
    _manual = 0;
    _notFound = 0;
    _failed = 0;
    notifyListeners();
    final changed = <String>{};
    var outcome = 'done';
    try {
      final list = queryFn();
      final local = rootsFn().withAutoRoot(null);
      final plan = await _offThread(
        _planTask(list, local, autoRoot, retryMisses),
      );
      if (generation != _generation) {
        return;
      }
      _queued = plan.jobs.length;
      _uncertain = plan.skippedUncertain;
      _manual = plan.skippedManual;
      final reasons = plan.reasons.entries
          .map((e) => '${e.key}=${e.value}')
          .join(',');
      ScanTrace.write(
        'autoart_plan jobs=${plan.jobs.length} cached=${plan.cached} '
        'missing=${plan.knownMissing} uncertain=${plan.skippedUncertain}'
        '${reasons.isEmpty ? '' : ' reasons=$reasons'} '
        'manual=${plan.skippedManual}',
      );
      notifyListeners();
      if (plan.jobs.isEmpty) {
        return;
      }
      _client ??= _clientFactory?.call() ?? const NoNetworkAutoArtClient();
      final pending = List<AutoArtJob>.of(plan.jobs);
      final stopped = <AutoArtProvider>{};
      var stopAll = false;
      var timeouts = 0;
      Future<void> worker() async {
        while (pending.isNotEmpty && !stopAll) {
          await _waitForGate();
          if (generation != _generation || !_enabled) {
            stopAll = true;
            return;
          }
          // Another worker may have taken the last job while this one
          // waited for the gate.
          if (pending.isEmpty || stopAll) {
            return;
          }
          final job = pending.removeAt(0);
          if (stopped.contains(job.identity.provider)) {
            continue;
          }
          final result = await _fetch(job, autoRoot);
          if (generation != _generation) {
            stopAll = true;
            return;
          }
          switch (result) {
            case _Result.fetched:
              _fetched++;
              changed.addAll(job.gameIds);
              timeouts = 0;
            case _Result.notFound:
              _notFound++;
              timeouts = 0;
            case _Result.failed:
              _failed++;
            case _Result.timeout:
              _failed++;
              if (++timeouts >= 2) {
                outcome = 'offline';
                stopAll = true;
              }
            case _Result.rateLimited:
              _failed++;
              stopped.add(job.identity.provider);
              outcome = 'rate_limited';
            case _Result.offline:
              _failed++;
              outcome = 'offline';
              stopAll = true;
          }
          notifyListeners();
        }
      }

      await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
    } catch (_) {
      outcome = 'offline';
    } finally {
      if (generation == _generation) {
        _last = outcome;
        ScanTrace.write(
          'autoart_done last=$outcome queued=$_queued fetched=$_fetched '
          'notfound=$_notFound failed=$_failed requests=$_requests',
        );
      }
      _running = false;
      if (changed.isNotEmpty) {
        onArtChanged?.call(changed);
      }
      notifyListeners();
      _maybeStart();
      if (!_running) {
        final idle = _idle;
        _idle = null;
        idle?.complete();
      }
    }
  }

  static AutoArtPlan Function() _planTask(
    List<ArtQuery> queries,
    ArtRoots roots,
    String autoRoot,
    bool retryMisses,
  ) =>
      () => planAutoArtSync(queries, roots, autoRoot, retryMisses: retryMisses);

  static bool Function() _storeTask(
    String root,
    AutoArtIdentity identity,
    ArtSlot slot,
    Uint8List bytes,
  ) =>
      () => storeAutoArtSync(
        root: root,
        identity: identity,
        slot: slot,
        bytes: bytes,
      );

  static void Function() _missTask(
    String root,
    AutoArtIdentity identity,
    ArtSlot slot,
  ) =>
      () => markAutoArtMissingSync(root, identity, slot);

  /// One slot, with up to three tries on 429 / 503 (Retry-After, capped at
  /// 60 s, else 2 s, 4 s, 8 s).
  Future<_Result> _fetch(AutoArtJob job, String autoRoot) async {
    final url = job.identity.url(job.slot, loopback: loopback);
    for (var attempt = 0; ; attempt++) {
      AutoArtResponse response;
      try {
        _requests++;
        response = await _client!.get(url);
      } on AutoArtFailure catch (e) {
        return switch (e.kind) {
          AutoArtFailureKind.timeout => _Result.timeout,
          AutoArtFailureKind.oversize => _Result.failed,
          AutoArtFailureKind.refused => _Result.offline,
          AutoArtFailureKind.offline => _Result.offline,
        };
      } catch (_) {
        return _Result.offline;
      }
      final status = response.statusCode;
      if (status == 429 || status == 503) {
        if (attempt >= 2) {
          return _Result.rateLimited;
        }
        final wait = response.retryAfter;
        final delay = wait != null && wait <= const Duration(seconds: 60)
            ? wait
            : Duration(seconds: 2 << attempt);
        if (wait != null && wait > const Duration(seconds: 60)) {
          return _Result.rateLimited;
        }
        await _sleep(delay);
        continue;
      }
      if (status == 404 || status == 410) {
        try {
          await _offThread(_missTask(autoRoot, job.identity, job.slot));
        } catch (_) {
          // Asked again next pass.
        }
        return _Result.notFound;
      }
      if (status != 200) {
        return _Result.failed;
      }
      final type = response.contentType;
      final bytes = response.bytes;
      if ((type != 'image/png' && type != 'image/jpeg') ||
          bytes == null ||
          bytes.isEmpty ||
          bytes.length > AutoArtClient.maxBytes) {
        return _Result.failed;
      }
      try {
        final ok = await _offThread(
          _storeTask(autoRoot, job.identity, job.slot, bytes),
        );
        return ok ? _Result.fetched : _Result.failed;
      } catch (_) {
        return _Result.failed;
      }
    }
  }
}

enum _Result { fetched, notFound, failed, timeout, rateLimited, offline }

/// UIA Name of the `autoart-state` peer, e.g. `enabled=yes queued=4
/// fetched=3 skipped_uncertain=1 skipped_manual=2 requests=4 last=done`.
/// Counts and fixed words only: never a title, path, URL or key.
String autoArtStatus({
  required bool enabled,
  required AutoArtCounts counts,
  required String last,
}) =>
    'enabled=${enabled ? 'yes' : 'no'} queued=${counts.queued} '
    'fetched=${counts.fetched} skipped_uncertain=${counts.skippedUncertain} '
    'skipped_manual=${counts.skippedManual} requests=${counts.requests} '
    'last=$last';

/// The Settings summary line under "Download missing artwork now"
/// (one line; failures are summarized, never itemized).
String autoArtSummary({
  required bool enabled,
  required AutoArtCounts counts,
  required String last,
}) {
  if (!enabled) {
    return 'Turn on Automatic artwork first.';
  }
  return switch (last) {
    'idle' => 'Fills only empty covers, heroes and logos.',
    'running' => 'Downloading… ${counts.fetched} of ${counts.queued} so far.',
    'offline' => 'Stopped: no connection. ${counts.fetched} downloaded.',
    'rate_limited' => 'Paused by the server. ${counts.fetched} downloaded.',
    _ =>
      counts.queued == 0
          ? 'Nothing missing. Your own artwork is never replaced.'
          : '${counts.fetched} downloaded, ${counts.notFound} not found, '
                '${counts.skippedUncertain} uncertain skipped.',
  };
}

// ---------------------------------------------------------------------------
// Settings rows (M98).

/// Key, Semantics identifier and native UIA AutomationId of the
/// "Automatic artwork" switch.
const String kSettingsAutoArtToggleId = 'settings-autoart-toggle';

/// Key, Semantics identifier and native UIA AutomationId of the
/// "Download missing artwork now" row.
const String kSettingsAutoArtRunId = 'settings-autoart-run';

/// Description under "Automatic artwork": the same for both values, so a
/// toggle never changes the row's height.
const String kAutoArtHint =
    'Optional. Uses the internet to fill missing covers for Steam games '
    'and ROMs. Your own artwork is never replaced';

/// Name of the `settings-autoart-toggle` peer.
String autoArtToggleName(bool on) => 'Automatic artwork: ${on ? 'On' : 'Off'}';

/// Name of the `settings-autoart-run` peer.
String autoArtRunName({required bool enabled, required bool running}) =>
    'Download missing artwork now: '
    '${!enabled
        ? 'Off'
        : running
        ? 'Running'
        : 'Ready'}';

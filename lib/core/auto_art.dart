import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/steamgriddb_credentials.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

// M98 automatic artwork (opt-in, off by default). See docs/DECISIONS.md
// "M98 Step A" and "M98 Step B". One source: the official SteamGridDB API
// v2 (https://www.steamgriddb.com/api/v2), called with the user's own API
// key (the one #97 already keeps in Windows Credential Manager), and only
// for exact matches by Steam appid:
//
//   GET /api/v2/grids/steam/<appid>   (cover, 600x900)
//   GET /api/v2/heroes/steam/<appid>  (hero)
//   GET /api/v2/logos/steam/<appid>   (logo)
//
// each with `limit=1` and static / non-NSFW / non-humor / non-epilepsy
// filters, then one download of the returned image from
// https://cdn2.steamgriddb.com (no key). No key: no request. No title
// search. Downloads fill only empty slots and live in their own cache
// (`<support>/art-auto`), apart from the user's own art. The key goes only
// in the Authorization header to the API origin; nothing here logs a URL,
// key or title. The Steam CDN and libretro-thumbnails sources of the first
// draft are removed (their hosts are refused by [autoArtUrlAllowed]).

/// The one source.
enum AutoArtProvider { steamgriddb }

/// Slots the source fills.
const Map<AutoArtProvider, List<ArtSlot>> kAutoArtSlots = {
  AutoArtProvider.steamgriddb: [ArtSlot.cover, ArtSlot.hero, ArtSlot.logo],
};

const String kSgdbApiHost = 'www.steamgriddb.com';
const String kSgdbCdnHost = 'cdn2.steamgriddb.com';

/// Query filters per slot: one static, safe image of the right shape.
const Map<ArtSlot, Map<String, String>> _sgdbFilters = {
  ArtSlot.cover: {
    'dimensions': '600x900',
    'mimes': 'image/png,image/jpeg',
    'types': 'static',
    'nsfw': 'false',
    'humor': 'false',
    'epilepsy': 'false',
    'limit': '1',
  },
  ArtSlot.hero: {
    'dimensions': '1920x620,3840x1240',
    'mimes': 'image/png,image/jpeg',
    'types': 'static',
    'nsfw': 'false',
    'humor': 'false',
    'epilepsy': 'false',
    'limit': '1',
  },
  ArtSlot.logo: {
    'mimes': 'image/png',
    'types': 'static',
    'nsfw': 'false',
    'humor': 'false',
    'epilepsy': 'false',
    'limit': '1',
  },
};

/// One exact match: a Steam appid (a platform id SteamGridDB documents).
class AutoArtIdentity {
  const AutoArtIdentity.steam(this.key)
    : provider = AutoArtProvider.steamgriddb;

  final AutoArtProvider provider;

  /// Steam appid (digits).
  final String key;

  List<ArtSlot> get slots => kAutoArtSlots[provider]!;

  /// Folder under `<support>/art-auto` (fixed alphabet, bounded length).
  String directory(String root) => p.join(root, 'steamgriddb', 'steam', key);

  /// The API endpoint for [slot] (`grids` / `heroes` / `logos`).
  String endpoint(ArtSlot slot) => switch (slot) {
    ArtSlot.cover => 'grids',
    ArtSlot.hero => 'heroes',
    ArtSlot.logo => 'logos',
    _ => throw ArgumentError.value(slot, 'slot'),
  };

  /// The API request for [slot] on the official origin, or on the
  /// [loopback] fake (CI / device), same path and query.
  Uri apiUrl(ArtSlot slot, {Uri? loopback}) => Uri(
    scheme: loopback?.scheme ?? 'https',
    host: loopback?.host ?? kSgdbApiHost,
    port: loopback?.port,
    pathSegments: ['api', 'v2', endpoint(slot), 'steam', key],
    queryParameters: _sgdbFilters[slot],
  );

  @override
  bool operator ==(Object other) =>
      other is AutoArtIdentity &&
      other.provider == provider &&
      other.key == key;

  @override
  int get hashCode => Object.hash(provider, key);
}

/// Why a game was not matched: [identity] set, or [reason] (a fixed code,
/// never a title or path) for an uncertain match. Both null: no exact id
/// exists for this kind of game (ROMs, other stores): not counted.
class AutoArtMatch {
  const AutoArtMatch.exact(AutoArtIdentity this.identity) : reason = null;
  const AutoArtMatch.uncertain(String this.reason) : identity = null;
  const AutoArtMatch.none() : identity = null, reason = null;

  final AutoArtIdentity? identity;
  final String? reason;
}

/// The exact match for [query], or why it is uncertain. Pure; no IO. Only
/// Steam appids match; there is no title search.
AutoArtMatch autoArtMatchFor(ArtQuery query) {
  final appId = steamAppIdFor(query.targetValue);
  if (appId == null) {
    return const AutoArtMatch.none();
  }
  if (appId.length > 10 || appId == '0') {
    return const AutoArtMatch.uncertain('bad_appid');
  }
  return AutoArtMatch.exact(AutoArtIdentity.steam(appId));
}

/// Cached file of [slot] for [identity] (`<slot>.png`).
String autoArtFilePath(String root, AutoArtIdentity identity, ArtSlot slot) =>
    p.join(identity.directory(root), '${slot.name}.png');

/// "Not on the server" marker for [slot] (`<slot>.miss`): the background
/// pass does not ask again; "Download missing artwork now" does.
String autoArtMissPath(String root, AutoArtIdentity identity, ArtSlot slot) =>
    p.join(identity.directory(root), '${slot.name}.miss');

/// Per-slot provenance (`<slot>.source`): `provider=steamgriddb id=… author=…`.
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

/// A finished response (body already bounded by the client's limits).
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

/// One GET. Implementations must not follow redirects or send cookies,
/// must send [bearer] only to the API origin, and must not read more than
/// [AutoArtClient.maxBytes] (images) or [AutoArtClient.maxJsonBytes] (API).
abstract class AutoArtClient {
  /// Largest accepted image (declared and streamed).
  static const int maxBytes = 12 * 1024 * 1024;

  /// Largest accepted API response.
  static const int maxJsonBytes = 1024 * 1024;

  /// Connect limit and whole-request limit.
  static const Duration connectTimeout = Duration(seconds: 10);
  static const Duration requestTimeout = Duration(seconds: 25);

  Future<AutoArtResponse> get(Uri url, {String? bearer});
}

/// Under `flutter test` and on hosts without a runner: refuses every
/// request before any socket is opened.
class NoNetworkAutoArtClient implements AutoArtClient {
  const NoNetworkAutoArtClient();
  @override
  Future<AutoArtResponse> get(Uri url, {String? bearer}) async =>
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

bool _onOrigin(Uri url, Uri origin) =>
    url.scheme == origin.scheme &&
    url.host == origin.host &&
    url.port == origin.port;

/// The SteamGridDB API: `https://www.steamgriddb.com:443/api/v2/…` (or the
/// loopback fake's `/api/v2/…`). The only place a key may be sent.
bool autoArtIsApiUrl(Uri url, {Uri? loopback}) {
  if (url.userInfo.isNotEmpty || url.fragment.isNotEmpty) {
    return false;
  }
  final origin =
      loopback ?? Uri(scheme: 'https', host: kSgdbApiHost, port: 443);
  return _onOrigin(url, origin) && url.path.startsWith('/api/v2/');
}

/// A SteamGridDB image: `https://cdn2.steamgriddb.com:443/{grid,hero,logo}/…`
/// with no query (or, with [loopback], any path on the fake but `/api/`).
bool autoArtIsImageUrl(Uri url, {Uri? loopback}) {
  if (url.userInfo.isNotEmpty ||
      url.query.isNotEmpty ||
      url.fragment.isNotEmpty) {
    return false;
  }
  if (loopback != null) {
    return _onOrigin(url, loopback) && !url.path.startsWith('/api/');
  }
  return url.scheme == 'https' &&
      url.host == kSgdbCdnHost &&
      url.port == 443 &&
      (url.path.startsWith('/grid/') ||
          url.path.startsWith('/hero/') ||
          url.path.startsWith('/logo/'));
}

/// Whether [url] is one HomeDeck may request at all: the SteamGridDB API or
/// its image CDN (or the loopback fake). Every other host, including the
/// Steam CDN and GitHub of the first draft, is refused before any socket.
bool autoArtUrlAllowed(Uri url, {Uri? loopback}) =>
    autoArtIsApiUrl(url, loopback: loopback) ||
    autoArtIsImageUrl(url, loopback: loopback);

/// dart:io transport: no redirects, identity encoding, bounded body.
class IoAutoArtClient implements AutoArtClient {
  IoAutoArtClient({this.loopback, HttpClient Function()? client})
    : _client = client ?? HttpClient.new;

  final Uri? loopback;
  final HttpClient Function() _client;

  @override
  Future<AutoArtResponse> get(Uri url, {String? bearer}) async {
    final api = autoArtIsApiUrl(url, loopback: loopback);
    if (!api && !autoArtIsImageUrl(url, loopback: loopback)) {
      throw const AutoArtFailure(AutoArtFailureKind.refused);
    }
    if (bearer != null && !api) {
      // The key never leaves for the CDN or anywhere else.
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
        request.headers.set(
          HttpHeaders.acceptHeader,
          api ? 'application/json' : 'image/png, image/jpeg',
        );
        request.headers.set(HttpHeaders.userAgentHeader, 'HomeDeck');
        if (bearer != null) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $bearer',
          );
        }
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
        final encoding = response.headers.value(
          HttpHeaders.contentEncodingHeader,
        );
        if (encoding != null && encoding != 'identity') {
          throw const AutoArtFailure(AutoArtFailureKind.refused);
        }
        final wanted = api
            ? type == 'application/json'
            : (type == 'image/png' || type == 'image/jpeg');
        final limit = api ? AutoArtClient.maxJsonBytes : AutoArtClient.maxBytes;
        if (response.contentLength > limit) {
          throw const AutoArtFailure(AutoArtFailureKind.oversize);
        }
        if (!wanted) {
          // Do not read a body we will not use.
          return AutoArtResponse(statusCode: 200, contentType: type);
        }
        final out = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (out.length + chunk.length > limit) {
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
    } catch (_) {
      throw const AutoArtFailure(AutoArtFailureKind.offline);
    } finally {
      client.close(force: true);
    }
  }
}

/// The first usable image of a SteamGridDB list response: its URL (checked
/// against [autoArtIsImageUrl]), id and author name (single line, ≤ 80
/// characters). Null when the list is empty or malformed.
({Uri url, int id, String author})? parseSgdbFirstImage(
  Uint8List body, {
  Uri? loopback,
}) {
  try {
    final json = jsonDecode(utf8.decode(body));
    if (json is! Map || json['success'] != true || json['data'] is! List) {
      return null;
    }
    for (final row in (json['data'] as List).take(5)) {
      if (row is! Map || row['url'] is! String || row['id'] is! int) {
        continue;
      }
      final url = Uri.tryParse(row['url'] as String);
      if (url == null || !autoArtIsImageUrl(url, loopback: loopback)) {
        continue;
      }
      final author = row['author'];
      var name = author is Map && author['name'] is String
          ? author['name'] as String
          : '';
      name = name.replaceAll(RegExp(r'[\r\n\t]'), ' ').trim();
      if (name.length > 80) {
        name = name.substring(0, 80);
      }
      return (url: url, id: row['id'] as int, author: name);
    }
  } catch (_) {
    // Malformed: treated as nothing usable.
  }
  return null;
}

/// Whether [body] is a well-formed SteamGridDB response with an empty
/// `data` list (the game has no such asset: a miss, not a failure).
bool sgdbEmptyList(Uint8List body) {
  try {
    final json = jsonDecode(utf8.decode(body));
    return json is Map &&
        json['success'] == true &&
        json['data'] is List &&
        (json['data'] as List).isEmpty;
  } catch (_) {
    return false;
  }
}

/// A SteamGridDB API key as #97 accepts it (32 hex characters).
bool isSgdbKey(String? key) =>
    key != null && RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(key);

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
  String source = '',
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
    'provider=${identity.provider.name} slot=${slot.name}'
    '${source.isEmpty ? '' : ' $source'}\n',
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
    CoverCredentials? credentials,
    this.loopback,
    OffThreadRunner offThread = runInline,
    Future<void> Function(Duration)? sleep,
    this.concurrency = 2,
  }) : _clientFactory = client,
       _credentials = credentials,
       _offThread = offThread,
       _sleep = sleep ?? Future<void>.delayed;

  /// No root: [enabled] can be set but nothing is ever fetched or read.
  AutoArtService.disabled()
    : root = null,
      loopback = null,
      _clientFactory = null,
      _credentials = null,
      _offThread = runInline,
      _sleep = Future<void>.delayed,
      concurrency = 2;

  /// Production: real HTTP and the #97 key (Windows Credential Manager,
  /// target `HortonPress/HomeDeck/SteamGridDB`) only on Windows outside
  /// `flutter test`; `HOMEDECK_AUTOART_BASE_URL` may point it at a loopback
  /// fake.
  factory AutoArtService.forApp(String root) {
    final testing = Platform.environment.containsKey('FLUTTER_TEST');
    final live = Platform.isWindows && !testing;
    final loopback = autoArtLoopbackBase(
      Platform.environment['HOMEDECK_AUTOART_BASE_URL'],
    );
    return AutoArtService(
      root: root,
      loopback: loopback,
      client: live
          ? () => IoAutoArtClient(loopback: loopback)
          : () => const NoNetworkAutoArtClient(),
      credentials: live ? WindowsCoverCredentials() : null,
      offThread: runInIsolate,
    );
  }

  /// `<support>/art-auto`.
  final String? root;
  final Uri? loopback;
  final AutoArtClient Function()? _clientFactory;

  /// The user's SteamGridDB key (#97 storage). Read once per pass, kept
  /// only in a local, never logged or traced.
  final CoverCredentials? _credentials;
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

  /// `idle`, `running`, `done`, `offline`, `rate_limited`, `no_key`,
  /// `key_rejected`.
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
      // No key, no request. The key stays in this local.
      String? key;
      try {
        key = await _credentials?.read();
      } catch (_) {
        key = null;
      }
      if (generation != _generation) {
        return;
      }
      if (!isSgdbKey(key)) {
        outcome = 'no_key';
        return;
      }
      final bearer = key!;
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
          final result = await _fetch(job, autoRoot, bearer);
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
            case _Result.keyRejected:
              _failed++;
              outcome = 'key_rejected';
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
    String source,
  ) =>
      () => storeAutoArtSync(
        root: root,
        identity: identity,
        slot: slot,
        bytes: bytes,
        source: source,
      );

  static void Function() _missTask(
    String root,
    AutoArtIdentity identity,
    ArtSlot slot,
  ) =>
      () => markAutoArtMissingSync(root, identity, slot);

  /// One GET with up to three tries on 429 / 503 (Retry-After, capped at
  /// 60 s, else 2 s, 4 s). Returns the response, or the failing result.
  Future<(AutoArtResponse?, _Result?)> _get(Uri url, {String? bearer}) async {
    for (var attempt = 0; ; attempt++) {
      AutoArtResponse response;
      try {
        _requests++;
        response = await _client!.get(url, bearer: bearer);
      } on AutoArtFailure catch (e) {
        return (
          null,
          switch (e.kind) {
            AutoArtFailureKind.timeout => _Result.timeout,
            AutoArtFailureKind.oversize => _Result.failed,
            AutoArtFailureKind.refused => _Result.offline,
            AutoArtFailureKind.offline => _Result.offline,
          },
        );
      } catch (_) {
        return (null, _Result.offline);
      }
      final status = response.statusCode;
      if (status == 429 || status == 503) {
        final wait = response.retryAfter;
        if (attempt >= 2 ||
            (wait != null && wait > const Duration(seconds: 60))) {
          return (null, _Result.rateLimited);
        }
        await _sleep(wait ?? Duration(seconds: 2 << attempt));
        continue;
      }
      return (response, null);
    }
  }

  /// One slot: the exact-id API lookup (with the key), then the image
  /// download from the CDN (without it).
  Future<_Result> _fetch(AutoArtJob job, String autoRoot, String key) async {
    final (api, apiFail) = await _get(
      job.identity.apiUrl(job.slot, loopback: loopback),
      bearer: key,
    );
    if (apiFail != null) {
      return apiFail;
    }
    final status = api!.statusCode;
    if (status == 401 || status == 403) {
      return _Result.keyRejected;
    }
    Future<_Result> missing() async {
      try {
        await _offThread(_missTask(autoRoot, job.identity, job.slot));
      } catch (_) {
        // Asked again next pass.
      }
      return _Result.notFound;
    }

    if (status == 404 || status == 410) {
      return missing();
    }
    final body = api.bytes;
    if (status != 200 ||
        api.contentType != 'application/json' ||
        body == null) {
      return _Result.failed;
    }
    final hit = parseSgdbFirstImage(body, loopback: loopback);
    if (hit == null) {
      // Nothing there: remember it. Malformed, or only images outside the
      // allowlist: a failure (asked again next pass), never a request.
      return sgdbEmptyList(body) ? missing() : _Result.failed;
    }
    final (image, imageFail) = await _get(hit.url);
    if (imageFail != null) {
      return imageFail;
    }
    final type = image!.contentType;
    final bytes = image.bytes;
    if (image.statusCode != 200 ||
        (type != 'image/png' && type != 'image/jpeg') ||
        bytes == null ||
        bytes.isEmpty ||
        bytes.length > AutoArtClient.maxBytes) {
      return _Result.failed;
    }
    try {
      final ok = await _offThread(
        _storeTask(
          autoRoot,
          job.identity,
          job.slot,
          bytes,
          'id=${hit.id}${hit.author.isEmpty ? '' : ' author=${hit.author}'}',
        ),
      );
      return ok ? _Result.fetched : _Result.failed;
    } catch (_) {
      return _Result.failed;
    }
  }
}

enum _Result {
  fetched,
  notFound,
  failed,
  timeout,
  rateLimited,
  offline,
  keyRejected,
}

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
    'no_key' => 'Add your SteamGridDB API key in Manage Media first.',
    'key_rejected' =>
      'SteamGridDB rejected the key. Replace it in Manage Media.',
    _ =>
      counts.queued == 0
          ? 'Nothing missing. Your own artwork is never replaced.'
          : '${counts.fetched} downloaded, ${counts.notFound} not found.',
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
    'Optional. Uses your SteamGridDB API key over the internet to fill '
    'missing Steam game art. Your own artwork is never replaced';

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

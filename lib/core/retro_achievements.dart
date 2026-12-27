/// M97 optional RetroAchievements sign-in: the read-only Web API client.
///
/// RetroAchievements' documented integration for third-party read-only
/// clients is its Web API (`https://retroachievements.org/API/API_*.php`),
/// authenticated with the user's own Web API key (`y`) from their
/// RetroAchievements control panel. See docs/DECISIONS.md "M97".
///
/// Every request goes through an injectable [RetroTransport] with a
/// timeout and a byte cap. Failures become a [RetroFailure] whose kind and
/// message never contain the request URL (it carries the key), the user
/// name or a response body. After a rate limit, timeout, network or server
/// failure the client backs off (30 s doubling to 15 min, or the server's
/// Retry-After when longer) and answers from that state without touching
/// the network until the wait is over.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:homedeck/platform/retro_credentials.dart';

/// Production Web API origin.
final Uri kRetroApiOrigin = Uri.parse('https://retroachievements.org');

/// `User-Agent` sent on every request (RetroAchievements asks integrations
/// to identify themselves).
const String kRetroUserAgent = 'HomeDeck/1.0.0 (Windows)';

/// Why a RetroAchievements read failed.
enum RetroFailureKind {
  /// The user name / Web API key was refused (401 / 403 / unknown user).
  badKey,

  /// HTTP 429.
  rateLimited,

  /// No connection (DNS, refused, reset, TLS).
  offline,

  /// No complete answer in time.
  timeout,

  /// 5xx, a redirect, or an answer HomeDeck cannot read.
  server,
}

class RetroFailure implements Exception {
  const RetroFailure(this.kind, {this.backoff = false});

  final RetroFailureKind kind;

  /// Answered from the client's backoff without a network request.
  final bool backoff;

  /// Short, user-facing, and free of URLs, keys and user names.
  String get message => switch (kind) {
    RetroFailureKind.badKey =>
      'RetroAchievements did not accept that user name and Web API key.',
    RetroFailureKind.rateLimited =>
      'RetroAchievements asked HomeDeck to slow down. Try again in a few '
          'minutes.',
    RetroFailureKind.offline =>
      'Offline: RetroAchievements could not be reached.',
    RetroFailureKind.timeout =>
      'RetroAchievements did not answer in time. Try again later.',
    RetroFailureKind.server =>
      'RetroAchievements sent an answer HomeDeck could not read. Try again '
          'later.',
  };

  /// `retro-state` / trace word.
  String get code => switch (kind) {
    RetroFailureKind.badKey => 'bad_key',
    RetroFailureKind.rateLimited => 'rate_limited',
    RetroFailureKind.offline => 'offline',
    RetroFailureKind.timeout => 'timeout',
    RetroFailureKind.server => 'server',
  };

  @override
  String toString() => 'RetroFailure($code)';
}

/// A transport answer: status, body bytes and the server's Retry-After.
class RetroResponse {
  const RetroResponse(this.status, this.body, {this.retryAfter});

  final int status;
  final Uint8List body;
  final Duration? retryAfter;
}

/// One HTTPS GET. Implementations must not follow redirects, must stop
/// reading past [maxBytes], and must not log [uri] (it carries the key).
abstract interface class RetroTransport {
  Future<RetroResponse> get(Uri uri, {required int maxBytes});
}

/// Transport that refuses every request (the default until something opts
/// in; also what a signed-out HomeDeck would hit if it ever asked).
class NoNetworkRetroTransport implements RetroTransport {
  const NoNetworkRetroTransport();

  @override
  Future<RetroResponse> get(Uri uri, {required int maxBytes}) async =>
      throw const SocketException('network disabled');
}

/// dart:io transport.
class IoRetroTransport implements RetroTransport {
  IoRetroTransport({HttpClient Function()? client})
    : _client = client ?? HttpClient.new;

  final HttpClient Function() _client;

  @override
  Future<RetroResponse> get(Uri uri, {required int maxBytes}) async {
    final client = _client()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = kRetroUserAgent;
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      final retryAfter = int.tryParse(
        response.headers.value(HttpHeaders.retryAfterHeader) ?? '',
      );
      if (response.contentLength > maxBytes) {
        throw const RetroFailure(RetroFailureKind.server);
      }
      final out = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (out.length + chunk.length > maxBytes) {
          throw const RetroFailure(RetroFailureKind.server);
        }
        out.add(chunk);
      }
      return RetroResponse(
        response.statusCode,
        out.takeBytes(),
        retryAfter: retryAfter == null || retryAfter < 0
            ? null
            : Duration(seconds: retryAfter),
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// `HOMEDECK_RA_BASE_URL` (CI / device smoke: a local fake server). Only
/// a loopback `http` / `https` origin is accepted, so the key can never be
/// sent to another host; anything else means the production origin.
Uri? retroLoopbackOrigin(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isNotEmpty ||
      uri.query.isNotEmpty ||
      uri.fragment.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  if (host != '127.0.0.1' && host != 'localhost' && host != '::1') {
    return null;
  }
  return Uri(scheme: uri.scheme, host: uri.host, port: uri.port);
}

/// The signed-in profile.
class RetroProfile {
  const RetroProfile({required this.user, this.ulid, this.points = 0});

  /// Canonical user name (the site's casing).
  final String user;
  final String? ulid;
  final int points;
}

/// A game RetroAchievements has achievements for, from the console's
/// game list.
class RetroGame {
  const RetroGame({
    required this.id,
    required this.title,
    required this.console,
    required this.achievements,
  });

  final int id;
  final String title;
  final int console;
  final int achievements;
}

/// The user's progress on one game.
class RetroCompletion {
  const RetroCompletion({
    required this.gameId,
    required this.title,
    required this.awarded,
    required this.total,
    this.lastUnlock,
  });

  final int gameId;
  final String title;
  final int awarded;
  final int total;
  final DateTime? lastUnlock;
}

/// One recent unlock.
class RetroUnlock {
  const RetroUnlock({
    required this.achievementId,
    required this.gameId,
    required this.title,
    required this.description,
    required this.points,
    required this.at,
    this.hardcore = false,
  });

  final int achievementId;
  final int gameId;
  final String title;
  final String description;
  final int points;
  final DateTime at;
  final bool hardcore;
}

/// Read-only Web API client. One instance per HomeDeck run.
class RetroClient {
  RetroClient({
    RetroTransport? transport,
    Uri? origin,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 20),
  }) : _transport = transport ?? const NoNetworkRetroTransport(),
       origin = origin ?? kRetroApiOrigin,
       _clock = clock ?? DateTime.now;

  final RetroTransport _transport;
  final Uri origin;
  final DateTime Function() _clock;

  /// Whole-request limit (connect, headers and body).
  final Duration timeout;

  static const _firstBackoff = Duration(seconds: 30);
  static const _maxBackoff = Duration(minutes: 15);
  static const _maxRetryAfter = Duration(hours: 1);

  /// Requests handed to the transport this run (the `retro-state`
  /// `requests=` count; 0 while signed out).
  int requestCount = 0;

  DateTime? _blockedUntil;
  RetroFailureKind? _blockedKind;
  Duration _nextBackoff = _firstBackoff;

  /// The backoff in force, if any.
  DateTime? get blockedUntil {
    final until = _blockedUntil;
    return until != null && _clock().isBefore(until) ? until : null;
  }

  /// Forget the backoff (sign-out, or a new sign-in).
  void resetBackoff() {
    _blockedUntil = null;
    _blockedKind = null;
    _nextBackoff = _firstBackoff;
  }

  Uri _uri(String endpoint, Map<String, String> query) =>
      origin.replace(path: '/API/$endpoint.php', queryParameters: query);

  Future<Object?> _get(
    String endpoint,
    RetroCredentials credentials,
    Map<String, String> query, {
    int maxBytes = 2 * 1024 * 1024,
  }) async {
    final blocked = blockedUntil;
    if (blocked != null) {
      throw RetroFailure(
        _blockedKind ?? RetroFailureKind.offline,
        backoff: true,
      );
    }
    final uri = _uri(endpoint, {...query, 'y': credentials.apiKey});
    requestCount++;
    RetroResponse response;
    try {
      response = await _transport.get(uri, maxBytes: maxBytes).timeout(timeout);
    } on TimeoutException {
      throw _backOff(RetroFailureKind.timeout, null);
    } on RetroFailure catch (failure) {
      throw _backOff(failure.kind, null);
    } catch (_) {
      // SocketException / HandshakeException / HttpException: their text
      // can carry the URL, so only the kind survives.
      throw _backOff(RetroFailureKind.offline, null);
    }
    final status = response.status;
    if (status == 401 || status == 403) {
      throw const RetroFailure(RetroFailureKind.badKey);
    }
    if (status == 429) {
      throw _backOff(RetroFailureKind.rateLimited, response.retryAfter);
    }
    if (status == 404) {
      // Unknown user (profile) or endpoint.
      throw const RetroFailure(RetroFailureKind.badKey);
    }
    if (status != 200) {
      throw _backOff(RetroFailureKind.server, response.retryAfter);
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.body));
    } on FormatException {
      throw _backOff(RetroFailureKind.server, null);
    }
    if (json is Map && _isAuthError(json)) {
      throw const RetroFailure(RetroFailureKind.badKey);
    }
    _nextBackoff = _firstBackoff;
    _blockedUntil = null;
    _blockedKind = null;
    return json;
  }

  static bool _isAuthError(Map<Object?, Object?> json) {
    for (final key in const ['message', 'Error', 'error']) {
      final value = json[key];
      if (value is String &&
          RegExp(
            r'unauthenticated|unauthori[sz]ed|invalid api key|api key',
            caseSensitive: false,
          ).hasMatch(value)) {
        return true;
      }
    }
    return false;
  }

  RetroFailure _backOff(RetroFailureKind kind, Duration? retryAfter) {
    var wait = _nextBackoff;
    if (retryAfter != null && retryAfter > wait) {
      wait = retryAfter > _maxRetryAfter ? _maxRetryAfter : retryAfter;
    }
    _blockedUntil = _clock().add(wait);
    _blockedKind = kind;
    final doubled = _nextBackoff * 2;
    _nextBackoff = doubled > _maxBackoff ? _maxBackoff : doubled;
    return RetroFailure(kind);
  }

  /// `API_GetUserProfile`: checks the sign-in and returns the canonical
  /// user name and ULID.
  Future<RetroProfile> profile(RetroCredentials credentials) async {
    final json = await _get('API_GetUserProfile', credentials, {
      'u': credentials.target,
    });
    if (json is! Map) {
      throw const RetroFailure(RetroFailureKind.server);
    }
    final user = json['User'];
    if (user is! String || !isRetroUserName(user)) {
      // An empty object is RetroAchievements' answer for an unknown user.
      throw RetroFailure(
        json.isEmpty ? RetroFailureKind.badKey : RetroFailureKind.server,
      );
    }
    final ulid = json['ULID'];
    return RetroProfile(
      user: user,
      ulid: ulid is String && isRetroUlid(ulid) ? ulid : null,
      points: _int(json['TotalPoints']) ?? 0,
    );
  }

  /// `API_GetGameList` with hashes, games with achievements only: every
  /// supported ROM hash of [console] → its game. Large and static; callers
  /// cache it for days.
  Future<Map<String, RetroGame>> hashIndex(
    RetroCredentials credentials,
    int console,
  ) async {
    final json = await _get('API_GetGameList', credentials, {
      'i': '$console',
      'h': '1',
      'f': '1',
    }, maxBytes: 24 * 1024 * 1024);
    if (json is! List) {
      throw const RetroFailure(RetroFailureKind.server);
    }
    final out = <String, RetroGame>{};
    for (final row in json) {
      if (row is! Map) {
        continue;
      }
      final id = _int(row['ID']);
      final title = row['Title'];
      final hashes = row['Hashes'];
      if (id == null || title is! String || hashes is! List) {
        continue;
      }
      final game = RetroGame(
        id: id,
        title: _clip(title, 160),
        console: _int(row['ConsoleID']) ?? console,
        achievements: _int(row['NumAchievements']) ?? 0,
      );
      for (final hash in hashes) {
        if (hash is String && RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(hash)) {
          out[hash.toLowerCase()] = game;
        }
      }
    }
    return out;
  }

  /// `API_GetUserCompletionProgress` (up to 500 games, most recent first):
  /// unlocked / total per game the user has played.
  Future<Map<int, RetroCompletion>> completion(
    RetroCredentials credentials,
  ) async {
    final json = await _get('API_GetUserCompletionProgress', credentials, {
      'u': credentials.target,
      'c': '500',
    });
    final results = json is Map ? json['Results'] : null;
    if (results is! List) {
      throw const RetroFailure(RetroFailureKind.server);
    }
    final out = <int, RetroCompletion>{};
    for (final row in results) {
      if (row is! Map) {
        continue;
      }
      final id = _int(row['GameID']);
      final title = row['Title'];
      if (id == null || title is! String) {
        continue;
      }
      final soft = _int(row['NumAwarded']) ?? 0;
      final hard = _int(row['NumAwardedHardcore']) ?? 0;
      out[id] = RetroCompletion(
        gameId: id,
        title: _clip(title, 160),
        awarded: soft > hard ? soft : hard,
        total: _int(row['MaxPossible']) ?? 0,
        lastUnlock: _date(row['MostRecentAwardedDate']),
      );
    }
    return out;
  }

  /// `API_GetUserRecentAchievements` over the last [minutes] (30 days).
  Future<List<RetroUnlock>> recent(
    RetroCredentials credentials, {
    int minutes = 30 * 24 * 60,
  }) async {
    final json = await _get('API_GetUserRecentAchievements', credentials, {
      'u': credentials.target,
      'm': '$minutes',
    });
    if (json is! List) {
      throw const RetroFailure(RetroFailureKind.server);
    }
    final out = <RetroUnlock>[];
    for (final row in json) {
      if (row is! Map) {
        continue;
      }
      final id = _int(row['AchievementID']);
      final game = _int(row['GameID']);
      final title = row['Title'];
      final at = _date(row['Date']);
      if (id == null || game == null || title is! String || at == null) {
        continue;
      }
      final description = row['Description'];
      out.add(
        RetroUnlock(
          achievementId: id,
          gameId: game,
          title: _clip(title, 120),
          description: description is String ? _clip(description, 240) : '',
          points: _int(row['Points']) ?? 0,
          at: at,
          hardcore: _int(row['HardcoreMode']) == 1,
        ),
      );
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }
}

int? _int(Object? value) => switch (value) {
  final int v => v,
  final double v => v.toInt(),
  final String v => int.tryParse(v.trim()),
  final bool v => v ? 1 : 0,
  _ => null,
};

String _clip(String value, int max) =>
    value.length <= max ? value : value.substring(0, max);

/// RetroAchievements dates: ISO 8601 with an offset, or
/// `yyyy-MM-dd HH:mm:ss` in UTC.
DateTime? _date(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    return null;
  }
  final text = value.trim();
  final iso = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(text)
      ? text
      : '${text.replaceFirst(' ', 'T')}Z';
  return DateTime.tryParse(iso)?.toUtc();
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:homedeck/platform/steamgriddb_credentials.dart';
import 'package:image/image.dart' as img;

class CoverChoice {
  const CoverChoice(this.id, this.label, [this.url]);
  final int id;
  final String label;
  final Uri? url;
}

/// Constructed only when Manage Media is opened. No automatic scraping,
/// credential reads, remote previews or startup requests.
class SteamGridDb {
  SteamGridDb({CoverCredentials? credentials, HttpClient Function()? client})
    : credentials = credentials ?? WindowsCoverCredentials(),
      _client = client ?? HttpClient.new;
  final CoverCredentials credentials;
  final HttpClient Function() _client;
  static const maxDownload = 12 * 1024 * 1024;
  static bool apiOrigin(Uri u) =>
      u.scheme == 'https' &&
      u.host == 'www.steamgriddb.com' &&
      u.port == 443 &&
      u.userInfo.isEmpty &&
      u.fragment.isEmpty;
  static bool imageOrigin(Uri u) =>
      u.scheme == 'https' &&
      u.host == 'cdn2.steamgriddb.com' &&
      u.port == 443 &&
      u.userInfo.isEmpty &&
      u.query.isEmpty &&
      u.fragment.isEmpty &&
      u.path.startsWith('/grid/');

  Future<List<CoverChoice>> search(String title) async {
    final term = title.trim();
    if (term.isEmpty || term.length > 200) {
      throw const FormatException('Search too long');
    }
    final rows = await _api(
      Uri(
        scheme: 'https',
        host: 'www.steamgriddb.com',
        pathSegments: ['api', 'v2', 'search', 'autocomplete', term],
      ),
    );
    return [
      for (final r in rows.take(30))
        if (r is Map && r['id'] is int && r['name'] is String)
          CoverChoice(
            r['id'] as int,
            (r['name'] as String).substring(
              0,
              (r['name'] as String).length.clamp(0, 160),
            ),
          ),
    ];
  }

  Future<List<CoverChoice>> covers(int id) async {
    if (id <= 0) throw const FormatException('Invalid game');
    final rows = await _api(
      Uri.https('www.steamgriddb.com', '/api/v2/grids/game/$id', {
        'dimensions': '600x900',
        'mimes': 'image/png,image/jpeg',
        'types': 'static',
        'nsfw': 'false',
        'humor': 'false',
        'epilepsy': 'false',
      }),
    );
    final result = <CoverChoice>[];
    for (final r in rows.take(30)) {
      if (r is! Map || r['id'] is! int || r['url'] is! String) continue;
      final uri = Uri.tryParse(r['url'] as String);
      if (uri == null || !imageOrigin(uri)) continue;
      final author = r['author'];
      final name = author is Map && author['name'] is String
          ? author['name'] as String
          : 'Community';
      result.add(
        CoverChoice(
          r['id'] as int,
          'Cover #${r['id']} · ${name.substring(0, name.length.clamp(0, 80))}',
          uri,
        ),
      );
    }
    return result;
  }

  Future<List<dynamic>> _api(Uri uri) async {
    if (!apiOrigin(uri) || !uri.path.startsWith('/api/v2/')) {
      throw const FormatException('Invalid API origin');
    }
    final key = await credentials.read();
    if (key == null) {
      throw const CoverFailure('Add your SteamGridDB API key first.');
    }
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(key)) {
      throw const CoverFailure('Replace the saved API key.');
    }
    final bytes = await _get(uri, 1024 * 1024, key: key);
    dynamic json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const CoverFailure('SteamGridDB returned an invalid response.');
    }
    if (json is! Map || json['success'] != true || json['data'] is! List) {
      throw const CoverFailure('SteamGridDB returned an invalid response.');
    }
    return json['data'] as List;
  }

  Future<Uint8List> download(CoverChoice cover) {
    final uri = cover.url;
    if (uri == null || !imageOrigin(uri)) {
      throw const FormatException('Invalid image origin');
    }
    return _get(uri, maxDownload);
  }

  Future<Uint8List> _get(Uri uri, int limit, {String? key}) async {
    final client = _client()
      ..connectionTimeout = const Duration(seconds: 10)
      ..autoUncompress = false;
    try {
      return await (() async {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (key != null) {
          if (!apiOrigin(uri)) {
            throw const FormatException('Invalid API origin');
          }
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
        }
        final response = await request.close();
        if (response.statusCode != 200) {
          throw CoverFailure(switch (response.statusCode) {
            401 ||
            403 => 'SteamGridDB rejected the API key. Replace it and retry.',
            429 => 'SteamGridDB rate limit reached. Try again later.',
            _ => 'SteamGridDB request failed. Try again later.',
          });
        }
        if (response.headers.value(HttpHeaders.contentEncodingHeader) != null ||
            response.contentLength > limit) {
          throw const CoverFailure('Response exceeds download limits.');
        }
        final out = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (out.length + chunk.length > limit) {
            throw const CoverFailure('Response exceeds download limits.');
          }
          out.add(chunk);
        }
        return out.takeBytes();
      })().timeout(const Duration(seconds: 25));
    } on CoverFailure {
      rethrow;
    } catch (_) {
      throw const CoverFailure(
        'SteamGridDB unavailable. Check your connection and retry.',
      );
    } finally {
      client.close(force: true);
    }
  }
}

class CoverFailure implements Exception {
  const CoverFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Called on a worker isolate, before any pixels are allocated. Only static
/// PNG/JPEG are accepted. Bound dimensions and pixel allocation independently.
Uint8List normalizeOnlineCover(Uint8List bytes) {
  if (bytes.length > SteamGridDb.maxDownload) {
    throw const FormatException('Image too large');
  }
  final decoders = <img.Decoder>[
    img.PngDecoder(maxPixels: 8000000),
    img.JpegDecoder(maxPixels: 8000000),
  ];
  final decoder = decoders.where((d) => d.isValidFile(bytes)).firstOrNull;
  final info = decoder?.startDecode(bytes);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width > 4096 ||
      info.height > 4096 ||
      info.width * info.height > 8000000 ||
      info.numFrames != 1) {
    throw const FormatException('Unsupported image');
  }
  final image = decoder!.decodeFrame(0);
  if (image == null) throw const FormatException('Invalid image');
  final oriented = img.bakeOrientation(image);
  final small = oriented.width > 1200 || oriented.height > 1200
      ? img.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 1200 : null,
          height: oriented.height > oriented.width ? 1200 : null,
        )
      : oriented;
  return Uint8List.fromList(img.encodePng(small));
}

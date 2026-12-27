import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:image/image.dart' as img;

// Synthetic SteamGridDB key for tests only; never a live credential.
export 'steamgriddb.dart' show MemoryCredentials, synthetic;

/// A small valid PNG ([w]×[h]) to serve as artwork.
Uint8List fakePng({int w = 6, int h = 9}) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

/// A small valid JPEG.
Uint8List fakeJpeg({int w = 8, int h = 4}) =>
    Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)));

/// One recorded request: the URL and whether a key was attached.
class FakeRequest {
  const FakeRequest(this.url, this.bearer);
  final Uri url;
  final String? bearer;
}

/// Scripted [AutoArtClient]: every URL path maps to a response or a
/// failure; anything unscripted is 404. Records every request (and the key
/// sent with it). Never opens a socket.
class FakeAutoArtClient implements AutoArtClient {
  FakeAutoArtClient([Map<String, Object>? routes]) : routes = routes ?? {};

  /// URL path (substring match) → [AutoArtResponse], [AutoArtFailure], or a
  /// `List` of those served in order (the last repeats).
  final Map<String, Object> routes;
  final List<FakeRequest> calls = [];

  List<Uri> get requests => [for (final c in calls) c.url];

  /// Throw on any request (a "must stay offline" session).
  bool forbidden = false;

  @override
  Future<AutoArtResponse> get(Uri url, {String? bearer}) async {
    if (forbidden) {
      throw StateError('no request expected');
    }
    calls.add(FakeRequest(url, bearer));
    for (final entry in routes.entries) {
      if (Uri.decodeComponent(url.path).contains(entry.key)) {
        var value = entry.value;
        if (value is List) {
          value = value.length > 1 ? value.removeAt(0) : value.first;
        }
        if (value is AutoArtFailure) {
          throw value;
        }
        return value as AutoArtResponse;
      }
    }
    return const AutoArtResponse(
      statusCode: 404,
      contentType: 'application/json',
    );
  }
}

AutoArtResponse okPng([Uint8List? bytes]) => AutoArtResponse(
  statusCode: 200,
  contentType: 'image/png',
  bytes: bytes ?? fakePng(),
);

AutoArtResponse okJpeg() => AutoArtResponse(
  statusCode: 200,
  contentType: 'image/jpeg',
  bytes: fakeJpeg(),
);

/// A SteamGridDB list response with one image at [url].
AutoArtResponse sgdbList(String url, {int id = 7, String author = 'Artist'}) =>
    AutoArtResponse(
      statusCode: 200,
      contentType: 'application/json',
      bytes: Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'success': true,
            'page': 0,
            'total': 1,
            'limit': 1,
            'data': [
              {
                'id': id,
                'score': 1,
                'url': url,
                'thumb': url,
                'author': {'name': author},
              },
            ],
          }),
        ),
      ),
    );

/// A well-formed SteamGridDB list response with no images.
AutoArtResponse sgdbEmpty() => AutoArtResponse(
  statusCode: 200,
  contentType: 'application/json',
  bytes: Uint8List.fromList(
    utf8.encode(jsonEncode({'success': true, 'data': <Object>[]})),
  ),
);

/// Routes for one appid with all three assets on the (fake) CDN.
Map<String, Object> sgdbRoutesFor(String appId) => {
  '/api/v2/grids/steam/$appId': sgdbList(
    'https://cdn2.steamgriddb.com/grid/$appId.png',
  ),
  '/api/v2/heroes/steam/$appId': sgdbList(
    'https://cdn2.steamgriddb.com/hero/$appId.png',
  ),
  '/api/v2/logos/steam/$appId': sgdbList(
    'https://cdn2.steamgriddb.com/logo/$appId.png',
  ),
  '/grid/$appId.png': okJpeg(),
  '/hero/$appId.png': okJpeg(),
  '/logo/$appId.png': okPng(),
};

ArtQuery steamQuery(String id, String appId, {String name = 'Game'}) =>
    ArtQuery(
      id: id,
      displayName: name,
      targetKind: LaunchTargetKind.windowsUri,
      targetValue: 'steam://rungameid/$appId',
    );

ArtQuery romQuery(String id, String romPath, {String name = 'Rom'}) => ArtQuery(
  id: id,
  displayName: name,
  targetKind: LaunchTargetKind.windowsEmulated,
  targetValue: r'C:\Emu\retroarch.exe',
  romPath: romPath,
);

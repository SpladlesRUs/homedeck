import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:homedeck/core/retro_achievements.dart';
import 'package:homedeck/core/retro_hash.dart';
import 'package:homedeck/platform/retro_credentials.dart';

// Synthetic test values; never a live account or key. No request in any
// test leaves the process: every client here uses [FakeRetroTransport].
const kFakeRetroUser = 'FakeUser01';
const kFakeRetroKey = 'SynthKey0SynthKey0SynthKey0Synth';
const kFakeRetroUlid = 'ZYNTHETCZYNTHETCZYNTHETCZZ';
const kFakeRetroGameId = 9001;

/// Bytes of a synthetic Game Boy "ROM" (no real game).
Uint8List fakeRomBytes([int seed = 1]) =>
    Uint8List.fromList(List<int>.generate(4096, (i) => (i * 31 + seed) & 0xFF));

String fakeRomHash([int seed = 1]) =>
    retroHashBytes(RetroConsole.gameBoy, fakeRomBytes(seed))!;

/// What one endpoint answers.
class FakeAnswer {
  const FakeAnswer.json(this.body, {this.status = 200, this.retryAfter})
    : error = null,
      hang = false;
  const FakeAnswer.status(this.status, {this.retryAfter})
    : body = const {'message': 'nope'},
      error = null,
      hang = false;
  const FakeAnswer.offline()
    : status = 0,
      body = null,
      retryAfter = null,
      error = const SocketException('fake offline'),
      hang = false;
  const FakeAnswer.hang()
    : status = 0,
      body = null,
      retryAfter = null,
      error = null,
      hang = true;

  final int status;
  final Object? body;
  final Duration? retryAfter;
  final Object? error;
  final bool hang;
}

/// Scripted Web API: answers by endpoint (`API_GetUserProfile`, ...) and
/// records every URI asked for.
class FakeRetroTransport implements RetroTransport {
  FakeRetroTransport({Map<String, FakeAnswer>? answers, String? romHash})
    : answers = answers ?? successAnswers(romHash: romHash ?? fakeRomHash());

  final Map<String, FakeAnswer> answers;
  final List<Uri> requests = [];

  int count(String endpoint) =>
      requests.where((u) => u.path == '/API/$endpoint.php').length;

  static Map<String, FakeAnswer> successAnswers({required String romHash}) => {
    'API_GetUserProfile': const FakeAnswer.json({
      'User': kFakeRetroUser,
      'ULID': kFakeRetroUlid,
      'TotalPoints': 120,
    }),
    'API_GetGameList': FakeAnswer.json([
      {
        'ID': kFakeRetroGameId,
        'Title': 'Synthetic Quest',
        'ConsoleID': RetroConsole.gameBoy,
        'NumAchievements': 40,
        'Hashes': [romHash],
      },
      {
        'ID': 9002,
        'Title': 'Other Synthetic Game',
        'ConsoleID': RetroConsole.gameBoy,
        'NumAchievements': 10,
        'Hashes': ['00000000000000000000000000000000'],
      },
    ]),
    'API_GetUserCompletionProgress': const FakeAnswer.json({
      'Count': 1,
      'Total': 1,
      'Results': [
        {
          'GameID': kFakeRetroGameId,
          'Title': 'Synthetic Quest',
          'ConsoleID': RetroConsole.gameBoy,
          'MaxPossible': 40,
          'NumAwarded': 12,
          'NumAwardedHardcore': 10,
          'MostRecentAwardedDate': '2026-12-20T10:00:00+00:00',
        },
      ],
    }),
    'API_GetUserRecentAchievements': const FakeAnswer.json([
      {
        'Date': '2026-12-20 10:00:00',
        'HardcoreMode': 1,
        'AchievementID': 77,
        'Title': 'First Synthetic Step',
        'Description': 'Clear the first synthetic stage',
        'Points': 5,
        'GameID': kFakeRetroGameId,
        'GameTitle': 'Synthetic Quest',
      },
    ]),
  };

  @override
  Future<RetroResponse> get(Uri uri, {required int maxBytes}) async {
    requests.add(uri);
    final endpoint = uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last.replaceAll('.php', '');
    final answer = answers[endpoint] ?? const FakeAnswer.status(404);
    if (answer.hang) {
      return Completer<RetroResponse>().future;
    }
    final error = answer.error;
    if (error != null) {
      throw error;
    }
    return RetroResponse(
      answer.status,
      Uint8List.fromList(utf8.encode(jsonEncode(answer.body))),
      retryAfter: answer.retryAfter,
    );
  }
}

/// A store whose remove / write can be made to fail.
class FlakyRetroStore extends MemoryRetroCredentialStore {
  FlakyRetroStore([super.value]);

  bool failRemove = false;
  bool failWrite = false;

  @override
  Future<void> write(RetroCredentials value) async {
    if (failWrite) {
      throw StateError('Credential storage unavailable');
    }
    await super.write(value);
  }

  @override
  Future<void> remove() async {
    if (failRemove) {
      removes++;
      throw StateError('Credential storage unavailable');
    }
    await super.remove();
  }
}

const fakeCredentials = RetroCredentials(
  user: kFakeRetroUser,
  apiKey: kFakeRetroKey,
  ulid: kFakeRetroUlid,
);

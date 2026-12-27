import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// M97 RetroAchievements sign-in: the user's RetroAchievements user name
/// and Web API key (from their RetroAchievements control panel), plus the
/// account's stable ULID once the profile check returned it.
///
/// Never printed: [toString] is redacted, and nothing in HomeDeck traces,
/// logs, UIA Names or library.json carries either value.
class RetroCredentials {
  const RetroCredentials({required this.user, required this.apiKey, this.ulid});

  final String user;
  final String apiKey;

  /// RetroAchievements' stable account id (user names can change); used as
  /// the `u` query value once known.
  final String? ulid;

  /// The `u` value for user queries.
  String get target => ulid ?? user;

  String encode() => jsonEncode({
    'v': 1,
    'user': user,
    'key': apiKey,
    if (ulid != null) 'ulid': ulid,
  });

  /// Null for anything that is not a version-1 record with a plausible
  /// user name and key.
  static RetroCredentials? decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['v'] != 1) {
        return null;
      }
      final user = json['user'];
      final key = json['key'];
      final ulid = json['ulid'];
      if (user is! String ||
          key is! String ||
          !isRetroUserName(user) ||
          !isRetroApiKey(key)) {
        return null;
      }
      return RetroCredentials(
        user: user,
        apiKey: key,
        ulid: ulid is String && isRetroUlid(ulid) ? ulid : null,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() => 'RetroCredentials(<redacted>)';
}

/// RetroAchievements user names are letters and digits (2-32 here: the
/// site allows 4-20; a little slack keeps older accounts working).
bool isRetroUserName(String value) =>
    RegExp(r'^[A-Za-z0-9]{2,32}$').hasMatch(value);

/// Web API keys are 32 letters and digits (16-64 accepted).
bool isRetroApiKey(String value) =>
    RegExp(r'^[A-Za-z0-9]{16,64}$').hasMatch(value);

/// Crockford base32 ULID (26 characters).
bool isRetroUlid(String value) =>
    RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$').hasMatch(value);

/// Where the sign-in is kept. Production: Windows Credential Manager
/// ([WindowsRetroCredentialStore]), scoped to the signed-in Windows user.
abstract interface class RetroCredentialStore {
  /// The saved sign-in, or null when there is none (or it is unreadable).
  Future<RetroCredentials?> read();
  Future<void> write(RetroCredentials value);

  /// Deletes the saved sign-in; succeeds when there was none.
  Future<void> remove();
}

/// In-memory store (tests, and hosts without Credential Manager: nothing
/// is kept across runs).
class MemoryRetroCredentialStore implements RetroCredentialStore {
  MemoryRetroCredentialStore([this.value]);

  RetroCredentials? value;
  int writes = 0;
  int removes = 0;

  @override
  Future<RetroCredentials?> read() async => value;

  @override
  Future<void> write(RetroCredentials value) async {
    writes++;
    this.value = value;
  }

  @override
  Future<void> remove() async {
    removes++;
    value = null;
  }
}

/// Windows Credential Manager generic credential (CredReadW / CredWriteW /
/// CredDeleteW in advapi32), persisted for the local machine and visible
/// only to the signed-in Windows user. [target] is the only credential this
/// feature reads, writes or deletes. The credential's UserName field is the
/// fixed `HomeDeck` (Credential Manager shows it); the RetroAchievements
/// user name and key live only in the encrypted blob.
class WindowsRetroCredentialStore implements RetroCredentialStore {
  static const target = 'HortonPress/HomeDeck/RetroAchievements';
  static const _maxBlob = 512;
  static const _errorNotFound = 1168;
  static const _typeGeneric = 1;
  static const _persistLocalMachine = 2;

  DynamicLibrary get _dll {
    if (!Platform.isWindows) {
      throw StateError('Windows required');
    }
    return DynamicLibrary.open('advapi32.dll');
  }

  @override
  Future<RetroCredentials?> read() async {
    final dll = _dll;
    final getLastError = _bindLastError();
    final name = target.toNativeUtf16();
    final out = calloc<Pointer<_Credential>>();
    try {
      final read = dll
          .lookupFunction<
            Int32 Function(
              Pointer<Utf16>,
              Uint32,
              Uint32,
              Pointer<Pointer<_Credential>>,
            ),
            int Function(
              Pointer<Utf16>,
              int,
              int,
              Pointer<Pointer<_Credential>>,
            )
          >('CredReadW');
      if (read(name, _typeGeneric, 0, out) == 0) {
        if (getLastError() == _errorNotFound) {
          return null;
        }
        throw StateError('Credential storage unavailable');
      }
      try {
        final c = out.value.ref;
        if (c.size <= 0 || c.size > _maxBlob) {
          return null;
        }
        final bytes = c.blob.asTypedList(c.size);
        try {
          return RetroCredentials.decode(utf8.decode(bytes));
        } on FormatException {
          return null;
        }
      } finally {
        dll.lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('CredFree')(out.value.cast());
      }
    } finally {
      calloc.free(name);
      calloc.free(out);
    }
  }

  @override
  Future<void> write(RetroCredentials value) async {
    final bytes = utf8.encode(value.encode());
    if (bytes.length > _maxBlob) {
      throw const FormatException('Sign-in too long');
    }
    final dll = _dll;
    final name = target.toNativeUtf16();
    final user = 'HomeDeck'.toNativeUtf16();
    final blob = calloc<Uint8>(bytes.length);
    final c = calloc<_Credential>();
    try {
      blob.asTypedList(bytes.length).setAll(0, bytes);
      c.ref
        ..type = _typeGeneric
        ..targetName = name
        ..size = bytes.length
        ..blob = blob
        ..persist = _persistLocalMachine
        ..userName = user;
      final write = dll
          .lookupFunction<
            Int32 Function(Pointer<_Credential>, Uint32),
            int Function(Pointer<_Credential>, int)
          >('CredWriteW');
      if (write(c, 0) == 0) {
        throw StateError('Credential storage unavailable');
      }
    } finally {
      blob.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
      bytes.fillRange(0, bytes.length, 0);
      calloc.free(blob);
      calloc.free(c);
      calloc.free(name);
      calloc.free(user);
    }
  }

  @override
  Future<void> remove() async {
    final dll = _dll;
    final getLastError = _bindLastError();
    final name = target.toNativeUtf16();
    try {
      final remove = dll
          .lookupFunction<
            Int32 Function(Pointer<Utf16>, Uint32, Uint32),
            int Function(Pointer<Utf16>, int, int)
          >('CredDeleteW');
      if (remove(name, _typeGeneric, 0) == 0 &&
          getLastError() != _errorNotFound) {
        throw StateError('Credential storage unavailable');
      }
    } finally {
      calloc.free(name);
    }
  }

  // Resolve before the credential call so loader APIs cannot clobber its
  // error.
  int Function() _bindLastError() =>
      DynamicLibrary.open('kernel32.dll')
          .lookupFunction<Uint32 Function(), int Function()>('GetLastError');
}

final class _Credential extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> targetName;
  external Pointer<Utf16> comment;
  @Uint32()
  external int timeLow;
  @Uint32()
  external int timeHigh;
  @Uint32()
  external int size;
  external Pointer<Uint8> blob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> alias;
  external Pointer<Utf16> userName;
}

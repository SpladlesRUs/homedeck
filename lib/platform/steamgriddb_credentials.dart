import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

abstract interface class CoverCredentials {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> remove();
}

// Credential Manager's generic credential is scoped to the signed-in Windows
// user. This target is the only credential this feature ever reads or removes.
class WindowsCoverCredentials implements CoverCredentials {
  static const target = 'HortonPress/HomeDeck/SteamGridDB';
  DynamicLibrary get _dll {
    if (!Platform.isWindows) throw StateError('Windows required');
    return DynamicLibrary.open('advapi32.dll');
  }

  @override
  Future<String?> read() async {
    final dll = _dll;
    final getLastError = _bindLastError();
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
      if (read(name, 1, 0, out) == 0) {
        if (getLastError() == 1168) return null;
        throw StateError('Credential storage unavailable');
      }
      try {
        final c = out.value.ref;
        if (c.size > 256) throw StateError('Invalid credential');
        return utf8.decode(c.blob.asTypedList(c.size));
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
  Future<void> write(String value) async {
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(value)) {
      throw const FormatException('Expected 32 hexadecimal characters');
    }
    final dll = _dll;
    final name = target.toNativeUtf16();
    final user = 'HomeDeck'.toNativeUtf16();
    final bytes = utf8.encode(value);
    final blob = calloc<Uint8>(bytes.length);
    final c = calloc<_Credential>();
    try {
      blob.asTypedList(bytes.length).setAll(0, bytes);
      c.ref
        ..type = 1
        ..targetName = name
        ..size = bytes.length
        ..blob = blob
        ..persist = 2
        ..userName = user;
      final write = dll
          .lookupFunction<
            Int32 Function(Pointer<_Credential>, Uint32),
            int Function(Pointer<_Credential>, int)
          >('CredWriteW');
      if (write(c, 0) == 0) throw StateError('Credential storage unavailable');
    } finally {
      blob.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
      calloc.free(blob);
      calloc.free(c);
      calloc.free(name);
      calloc.free(user);
    }
  }

  @override
  Future<void> remove() async {
    final dll = _dll;
    final name = target.toNativeUtf16();
    try {
      final remove = dll
          .lookupFunction<
            Int32 Function(Pointer<Utf16>, Uint32, Uint32),
            int Function(Pointer<Utf16>, int, int)
          >('CredDeleteW');
      if (remove(name, 1, 0) == 0 && getLastError() != 1168) {
        throw StateError('Credential storage unavailable');
      }
    } finally {
      calloc.free(name);
    }
  }

  // Resolve before the credential call so loader APIs cannot clobber its error.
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

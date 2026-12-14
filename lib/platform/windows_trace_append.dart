import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// One kernel append, shared safely with the runner's FILE_APPEND_DATA
/// writer. Call off the UI isolate: even unflushed WriteFile can block.
void appendWindowsTrace(String path, String line) {
  final kernel = DynamicLibrary.open('kernel32.dll');
  final open = kernel
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Pointer<Void>,
          Uint32,
          Uint32,
          Pointer<Void>,
        ),
        Pointer<Void> Function(
          Pointer<Utf16>,
          int,
          int,
          Pointer<Void>,
          int,
          int,
          Pointer<Void>,
        )
      >('CreateFileW');
  final write = kernel
      .lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Pointer<Uint8>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Void>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Uint8>,
          int,
          Pointer<Uint32>,
          Pointer<Void>,
        )
      >('WriteFile');
  final close = kernel
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('CloseHandle');
  final error = kernel.lookupFunction<Uint32 Function(), int Function()>(
    'GetLastError',
  );
  final name = path.toNativeUtf16();
  // APPEND_DATA only: the kernel selects EOF at the write, not at open.
  final handle = open(name, 4, 7, nullptr, 4, 0x80, nullptr);
  calloc.free(name);
  if (handle.address == -1 || handle.address == 0) {
    throw FileSystemException(
      'CreateFile trace append',
      path,
      OSError('', error()),
    );
  }
  final bytes = utf8.encode(line);
  final data = calloc<Uint8>(bytes.length);
  final written = calloc<Uint32>();
  try {
    data.asTypedList(bytes.length).setAll(0, bytes);
    if (write(handle, data, bytes.length, written, nullptr) == 0 ||
        written.value != bytes.length) {
      throw FileSystemException(
        'WriteFile trace append',
        path,
        OSError('', error()),
      );
    }
  } finally {
    calloc.free(data);
    calloc.free(written);
    close(handle);
  }
}

import 'package:file_selector/file_selector.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';

/// The Windows folder dialog with the runner told it is modal for its whole
/// life (see [WindowsNativeBridge.setModalDialog]). Null when cancelled.
Future<String?> pickFolderModal({String? confirmButtonText}) async {
  await WindowsNativeBridge.setModalDialog(true);
  try {
    return await getDirectoryPath(confirmButtonText: confirmButtonText);
  } finally {
    await WindowsNativeBridge.setModalDialog(false);
  }
}

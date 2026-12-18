"""Bounded Windows-path regression for the fixture's actual clear statement.

Extract the unchanged bridge method, resolve Platform.isWindows to true only
inside the isolated generated class, and use Flutter's real channel codec with
a controlled async reply. No Windows API, native app or product launch occurs.
"""
from pathlib import Path
import argparse
import os
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--fixture-source", type=Path, default=root / "test/ui/library_paging_test.dart")
args = parser.parse_args()
bridge = (root / "lib/platform/windows_native_bridge.dart").read_text()
start = bridge.index("static Future<void> setFocusedLaunch(")
body = bridge.index("}) async {", start) + len("}) async ")
depth, end = 1, body + 1
while depth:
    depth += (bridge[end] == "{") - (bridge[end] == "}")
    end += 1
method = bridge[start:end]
fixture = args.fixture_source.read_text()
marker = fixture.index("// The native hook clears its mirror")
match = re.search(r"(?m)^[ \t]*await ", fixture[marker:])
assert match is not None
start = marker + match.start()
end = fixture.index("await WindowsNativeBridge.onNudge!", start)
statement = fixture[start:end].replace("WindowsNativeBridge", "ExtractedBridge")
prefix = """
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// Only this extracted method resolves Platform to Windows. No host override.
class Platform { static const bool isWindows = true; }
class ExtractedBridge {
  static const _channel = MethodChannel('homedeck/win32');
  static void _ensureListening() {}
  static void Function(String?)? focusedLaunchObserver;
"""
test = """
void main() {
  testWidgets('actual fixture initiates Windows channel outside FakeAsync', (tester) async {
    final fakeZone = Zone.current;
    const channel = MethodChannel('homedeck/win32');
    final calls = <MethodCall>[];
    var invokedOutsideFakeZone = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      invokedOutsideFakeZone = !identical(Zone.current, fakeZone);
      // A reply made in FakeAsync cannot progress until its clock is pumped.
      // A real-I/O-zone reply completes normally, as the Windows call requires.
      if (identical(Zone.current, fakeZone)) {
        return Future<Object?>.delayed(const Duration(milliseconds: 1), () => null);
      }
      return Future<Object?>.value(null);
    });
    var observed = 0;
    ExtractedBridge.focusedLaunchObserver = (path) {
      expect(path, isNull);
      observed++;
    };
    Future<void> actualFixtureClear() async {
STATEMENT
    }
    final future = actualFixtureClear();
    final outside = invokedOutsideFakeZone; // handler runs before its reply await
    if (!outside) {
      // Release the deliberately blocked legacy reply before asserting failure.
      // This proves the deadlock without waiting for the ten-minute timeout.
      await tester.pump(const Duration(milliseconds: 1));
    }
    await future; // corrected source needs no fake-clock advance
    expect(outside, isTrue,
      reason: 'The fixture must await the Windows channel outside FakeAsync');
    expect(observed, 1);
    expect(calls, hasLength(1));
    expect(calls.single.method, 'setFocusedLaunch');
    expect((calls.single.arguments as Map)['path'], '');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });
}
""".replace("STATEMENT", statement)
with tempfile.TemporaryDirectory(prefix="hd-windows-channel-") as temp:
    path = Path(temp) / "windows_channel_test.dart"
    path.write_text(prefix + method + "\n}\n" + test)
    flutter = os.environ.get("FLUTTER_BIN") or shutil.which("flutter") or str(Path.home() / "flutter/bin/flutter")
    result = subprocess.run([flutter, "test", str(path)], cwd=root)
    raise SystemExit(result.returncode)

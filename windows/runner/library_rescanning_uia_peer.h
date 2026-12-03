#ifndef RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_
#define RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

#include <windows.h>

class LibraryRescanningUiaProvider;

// Ally M59 FIX4/FIX5: Flutter Semantics for busy chrome (library-rescanning)
// is invisible to Ally's post-Invoke poll when Empty Rescan is Invoked via
// the native library-empty-rescan peer — UIA Invoke returns before Dart
// paints, and CreateWindow on the UIA COM Invoke thread leaves an HWND Ally
// never finds under the UI-thread HomeDeck root. Create this peer only via
// the UI thread (WM_HOMEDECK_SHOW_RESCANNING / MethodChannel). Publishes
// AutomationId=library-rescanning and Name="Rescanning libraries...".
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // Show or hide the peer under |parent| (HomeDeck top-level HWND).
  void SetVisible(HWND parent, bool visible);

  bool IsVisible() const { return hwnd_ != nullptr && IsWindowVisible(hwnd_); }

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  static ATOM RegisterClassIfNeeded();

  void Destroy();

  HWND hwnd_ = nullptr;
  LibraryRescanningUiaProvider* provider_ = nullptr;
};

#endif  // RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

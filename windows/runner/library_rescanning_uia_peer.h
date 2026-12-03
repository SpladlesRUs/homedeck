#ifndef RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_
#define RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

#include <windows.h>

class LibraryRescanningUiaProvider;

// Ally M59 FIX4–FIX6: Flutter Semantics for busy chrome (library-rescanning)
// is invisible to Ally's post-Invoke poll when Empty Rescan is Invoked via
// the native library-empty-rescan peer — UIA Invoke returns before Dart
// paints, and CreateWindow during Invoke (even UI-thread SendMessage, FIX5)
// never yields a Descendants-visible AutomationId under HomeDeck.
//
// FIX6: pre-create the HWND on the MethodChannel UI path (same affinity as
// the working empty-rescan peer) while Empty Library is up, but keep it
// dormant (not a Control/Content element, no AID/Name). Reveal() during
// Invoke only flips live_ + ShowWindow + EVENT_OBJECT_SHOW — no CreateWindow
// reentrancy inside IInvokeProvider::Invoke. A native min-hold keeps the
// HWND alive past Dart chrome dispose so Ally's poll can match.
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // Create a dormant peer under |parent| if needed (Empty Library mount).
  // Does not publish AutomationId/Name until Reveal().
  void EnsureCreated(HWND parent);

  // Publish AutomationId=library-rescanning + Name and arm native min-hold.
  // Safe during Invoke (no CreateWindow). No-op if already live.
  void Reveal(HWND parent);

  // Show (Reveal) or request-hide. Hide is deferred until the native min-hold
  // elapses so Dart LibraryRescanningChrome dispose cannot race Ally's poll.
  void SetVisible(HWND parent, bool visible);

  // Drop a pre-created HWND that was never Revealed (Empty Library unmount).
  void DestroyIfDormant();

  bool IsVisible() const {
    return hwnd_ != nullptr && IsWindowVisible(hwnd_) && live_;
  }

 private:
  friend class LibraryRescanningUiaProvider;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  static ATOM RegisterClassIfNeeded();
  static void CALLBACK HoldTimerProc(HWND hwnd, UINT message, UINT_PTR id,
                                     DWORD time);

  void Destroy();
  void ArmHoldTimer();
  void ClearHoldTimer();
  void HideIfHoldExpired();

  HWND hwnd_ = nullptr;
  LibraryRescanningUiaProvider* provider_ = nullptr;
  bool live_ = false;
  bool hide_after_hold_ = false;
  UINT_PTR hold_timer_ = 0;
  DWORD hold_until_tick_ = 0;
};

#endif  // RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

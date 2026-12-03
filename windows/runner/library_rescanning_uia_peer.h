#ifndef RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_
#define RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

#include <windows.h>

#include <atomic>

class LibraryRescanningUiaProvider;

// Ally M59 FIX4–FIX7: Flutter Semantics for busy chrome (library-rescanning)
// is invisible to Ally's post-Invoke poll when Empty Rescan is Invoked via
// the native library-empty-rescan peer — UIA Invoke returns before Dart
// paints, and CreateWindow during Invoke (FIX4/FIX5) never yields a
// HomeDeck Descendants AutomationId Ally can Find.
//
// FIX6 (Ally poll facts): Test-LibraryRescanning is an immediate + 50ms/12s
// Descendants walk under HomeDeck for AutomationId exact library-rescanning
// / library-rescanning-copy or Name head "Rescanning libraries..." — same
// path that finds HomeDeckEmptyRescanUiaPeer. Pre-create the busy HWND on
// the MethodChannel UI path with WS_VISIBLE + AID/Name + IsControlElement
// while Empty Library is up (identical affinity to empty-rescan). Invoke
// only arms the native min-hold — no CreateWindow / property birth mid-
// Invoke. HWND stays past Dart chrome dispose for the poll window.
//
// FIX7: after Invoke + hide/hold complete, suppress EnsureCreated on Empty
// remount so library-rescanning does not linger at empty rest / post-FAIL
// dump. Suppress clears when Empty fully unmounts with no hold armed.
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // Create/show a ControlView peer under |parent| (Empty Library mount).
  // Publishes AutomationId=library-rescanning + Name immediately so Ally's
  // post-Invoke Descendants Find hits without mid-Invoke CreateWindow.
  // No-op when ShouldSuppressPrecreate() (empty rest after Invoke cycle).
  void EnsureCreated(HWND parent);

  // Arm native min-hold at empty-rescan Invoke (peer must already exist).
  void Reveal(HWND parent);

  // Show (EnsureCreated) or request-hide. Hide after Invoke is deferred
  // until the native min-hold elapses; then Destroy + suppress precreate.
  void SetVisible(HWND parent, bool visible);

  // Drop peer when Empty Library unmounts and no Invoke hold is active.
  void DestroyIfDormant();

  bool IsVisible() const {
    return hwnd_ != nullptr && IsWindowVisible(hwnd_);
  }

  bool HoldArmed() const {
    return hold_armed_.load(std::memory_order_acquire);
  }

  bool ShouldSuppressPrecreate() const { return suppress_precreate_; }

  void ClearSuppressPrecreate() { suppress_precreate_ = false; }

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
  std::atomic<bool> hold_armed_{false};
  bool hide_after_hold_ = false;
  bool suppress_precreate_ = false;
  UINT_PTR hold_timer_ = 0;
  DWORD hold_until_tick_ = 0;
};

#endif  // RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

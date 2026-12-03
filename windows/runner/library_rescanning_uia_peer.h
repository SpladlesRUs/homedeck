#ifndef RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_
#define RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

#include <windows.h>

#include <atomic>

class LibraryRescanningUiaProvider;

// Ally M59 FIX4–FIX7 / M60: Flutter Semantics for busy chrome
// (library-rescanning) is invisible to Ally's post-Invoke poll when Empty
// Rescan is Invoked via the native library-empty-rescan peer — UIA Invoke
// returns before Dart paints, and CreateWindow during Invoke (FIX4/FIX5)
// never yields a HomeDeck Descendants AutomationId Ally can Find.
//
// FIX6 (Ally poll facts): Test-LibraryRescanning is an immediate + 50ms/12s
// Descendants walk under HomeDeck for AutomationId exact library-rescanning
// / library-rescanning-copy or Name head "Rescanning libraries..." — same
// path that finds HomeDeckEmptyRescanUiaPeer. Pre-create the busy HWND on
// the MethodChannel UI path while Empty Library is up so Invoke only
// ShowWindow + arms min-hold (no CreateWindow mid-Invoke).
//
// M60: dormant pre-create is WS_CHILD without WS_VISIBLE (IsControlElement
// false / IsOffscreen true) so empty rest is not findable as busy. Reveal
// shows the HWND for the Invoke busy window. FIX7 suppress still blocks
// remount EnsureCreated after hide; do not ClearSuppress on Empty peer
// hide (rebuild dispose/remount race).
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // Dormant CreateWindow under |parent| (Empty Library mount): WS_CHILD,
  // AutomationId/Name provider ready, not WS_VISIBLE. Reveal shows it.
  // No-op when ShouldSuppressPrecreate() (empty rest after Invoke cycle).
  void EnsureCreated(HWND parent);

  // ShowWindow + arm native min-hold at empty-rescan Invoke.
  void Reveal(HWND parent);

  // Dart chrome: EnsureCreated + Show, or request-hide. Hide after Invoke
  // is deferred until the native min-hold elapses; then Destroy + suppress.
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

#ifndef RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_
#define RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

#include <windows.h>

#include <atomic>

class LibraryRescanningUiaProvider;

// Ally M59 FIX4–FIX7 / M60 FIX: Flutter Semantics for busy chrome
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
// arms min-hold (no CreateWindow mid-Invoke).
//
// M60 FAIL @ fb5e87f: WS_CHILD-only dormant pre-create + ShowWindow on
// Reveal never entered Ally ControlView Descendants (sawBusy=False for
// the full 12s). Restore FIX6b WS_CHILD|WS_VISIBLE + IsControlElement
// true so the peer is already findable before Invoke. M60 FIX2 @ fa3b8de:
// HoldTimer always Destroy+suppress after min-hold (do not wait for Dart
// hide — populate miss left hide_after_hold_ false and peer stuck at empty
// rest). Do not ClearSuppress on Empty peer hide (rebuild dispose/remount).
//
// M60 FIX3 @ 99173e1: Ally's post-Invoke UIA SendMessage (WM_GETOBJECT)
// flood starves the UI thread PostMessage/WM_TIMER queue — HoldTimer never
// fires while Ally polls, so the peer stayed findable at empty rest. Also
// clear on WM_GETOBJECT once min-hold elapses (piggyback Ally's own traffic).
// M60 FIX4 @ d6f52aa: ClearAfterHoldIfDue worked during busy poll, but late
// EMPTY_RESCAN → Reveal recreated the peer at empty rest; HandleEmptyRescan
// no longer Reveals. Drain FlutterTaskRunnerWindow on GETOBJECT so discovery
// continues under the same flood that starved MethodChannel.
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // CreateWindow under |parent| (Empty Library mount): WS_CHILD|WS_VISIBLE,
  // AutomationId/Name provider already in HomeDeck Descendants ControlView.
  // No-op when ShouldSuppressPrecreate() (empty rest after Invoke cycle).
  void EnsureCreated(HWND parent);

  // Arm native min-hold at empty-rescan Invoke (peer already WS_VISIBLE).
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
  // Destroy+suppress when min-hold elapsed (HoldTimer or Ally WM_GETOBJECT).
  void ClearAfterHoldIfDue();
  bool HoldElapsed() const;

  HWND hwnd_ = nullptr;
  LibraryRescanningUiaProvider* provider_ = nullptr;
  std::atomic<bool> hold_armed_{false};
  bool hide_after_hold_ = false;
  bool suppress_precreate_ = false;
  // Reveal arms this so empty rest clears even when Dart never hid chrome
  // and HoldTimer is starved by Ally SendMessage traffic.
  bool clear_after_hold_ = false;
  UINT_PTR hold_timer_ = 0;
  DWORD hold_until_tick_ = 0;
};

#endif  // RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

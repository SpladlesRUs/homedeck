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
// publishes + arms min-hold (no CreateWindow mid-Invoke).
//
// M60 FAIL @ fb5e87f: WS_CHILD-only dormant + IsControlElement gated on
// IsWindowVisible left sawBusy=False after Reveal ShowWindow. M60 FIX
// restored always-true IsControlElement + WS_VISIBLE — sawBusy PASS but
// Ally @ d6f52aa proved post-smoke empty-rest find is a **fresh-pid cold
// Empty EnsureCreated** peer (busy_gone PASS in-session; gone then
// reappear), not Invoke leftover. FIX4b: keep WS_VISIBLE HWND pre-create
// for Reveal-without-CreateWindow, but IsControlElement/Content false
// until PublishToDescendants (Reveal / Dart chrome) so cold Empty has zero
// Descendants matches.
//
// M60 FIX3 @ 99173e1: clear on WM_GETOBJECT once min-hold elapses when
// HoldTimer is starved. FIX4: DrainFlutterTaskRunner on GETOBJECT so
// Epic-first continues under Ally SendMessage flood; HandleEmptyRescan
// Invoke no longer Reveals (avoid needless re-publish after clear).
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // CreateWindow under |parent| (Empty Library mount): WS_CHILD|WS_VISIBLE
  // HWND ready for Reveal, but NOT ControlView until PublishToDescendants.
  // No-op when ShouldSuppressPrecreate() (after Invoke clear cycle).
  void EnsureCreated(HWND parent);

  // Publish into Ally Descendants + arm native min-hold (Invoke path).
  void Reveal(HWND parent);

  // Dart chrome: EnsureCreated + Publish, or request-hide. Hide after
  // Invoke is deferred until the native min-hold elapses; then Destroy +
  // suppress.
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

  // True only after Reveal / Dart chrome Publish — cold EnsureCreated is false.
  bool IsDescendantsPublished() const {
    return descendants_published_.load(std::memory_order_acquire);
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
  // Destroy+suppress when min-hold elapsed (HoldTimer or Ally WM_GETOBJECT).
  void ClearAfterHoldIfDue();
  bool HoldElapsed() const;
  // Flip IsControlElement into ControlView + EVENT_OBJECT_SHOW (sawBusy).
  void PublishToDescendants();

  HWND hwnd_ = nullptr;
  LibraryRescanningUiaProvider* provider_ = nullptr;
  std::atomic<bool> hold_armed_{false};
  std::atomic<bool> descendants_published_{false};
  bool hide_after_hold_ = false;
  bool suppress_precreate_ = false;
  // Reveal arms this so empty rest clears even when Dart never hid chrome
  // and HoldTimer is starved by Ally SendMessage traffic.
  bool clear_after_hold_ = false;
  UINT_PTR hold_timer_ = 0;
  DWORD hold_until_tick_ = 0;
};

#endif  // RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

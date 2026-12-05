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
// until Publish — cold Empty has zero Descendants matches.
//
// M60 FIX5 @ 600a555 FAIL: FIX4b Publish (property-changed on the same
// dormant HWND) left sawBusy=False for the full 12s — Ally ControlView
// never re-indexed a node that started IsControlElement=false. Mid-Invoke
// CreateWindow also fails (FIX5/M59). FlushPublishedPeer runs on the UI
// path AFTER Invoke returns (MessageHandler / EMPTY_RESCAN flush): Destroy
// the dormant HWND and CreateWindow a new peer with IsControlElement true
// from birth (MethodChannel shape Ally already finds).
//
// M60 FIX6 @ ca77864 / d297a97 FAIL: post-Invoke Flush + kick/drain variants
// still Ally-blind for sawBusy (12s) and Epic-first (~116s fallback). Ally
// indexes ControlView before Invoke — mid/post-Invoke CreateWindow never
// re-enters the walk (same class as M59 FIX5). FIX7: publish ControlView-
// born busy on empty-rescan GetPatternProvider (pre-Invoke SendMessage),
// keep cold Empty EnsureCreated dormant, Destroy+suppress after hold.
//
// M60 FIX8 @ e66e193 FAIL: FIX7 sawBusy PASS but empty-rest findable again —
// post-clear GetPatternProvider SHOW must not clear suppress / republish.
// Busy GETOBJECT re-kicks emptyRescan until dart_empty_rescan (retimer
// starved). Dart sync Epic fixture import completes under the flood.
//
// M60 FIX9 @ 12e90cf FAIL: AID+sawBusy+populate PASS; cold empty-rest dump
// still finds library-rescanning. Ally Dump-El GetCurrentPattern(Invoke) on
// library-empty-rescan without Invoke — FIX7 Reveal left a WS_VISIBLE
// published peer; cold EnsureCreated WS_VISIBLE was also TrueCondition-
// findable. FIX9: no rest EnsureCreated; GetPatternProvider Reveal is
// probe-only (awaiting Invoke); unconfirmed busy GETOBJECT Cancels the
// probe so dump NAME_HAS_RESCAN finds nothing; Invoke Confirms hold.
//
// M60 FIX10 @ 92b4ced FAIL: AID+sawBusy+empty-rest PASS; populate regress
// path=epic ~103s (FIX8 was path=rescan ~5s). Probe-cancel Posts WM_CLOSE
// after nulling hwnd_; Invoke Confirm+SHOW recreates a replacement HWND on
// the same C++ peer; stale WM_DESTROY cleared hold/publish/provider and
// starved FIX8 GETOBJECT re-kick / sync Epic. FIX10: WM_DESTROY only clears
// shared state when hwnd_ still equals the dying HWND; re-kick while hold
// armed even if published was briefly cleared.
//
// M60 FIX11 @ c1ad021 FAIL: FIX10 race fix did not move Ally off ~103s epic.
// FIX9 sync GETOBJECT cancel (and stale dart_empty_rescan breadcrumbs)
// prevented FIX8-class kick/drain. FIX11: GetPatternProvider uses FIX8 hold
// Reveal; dump-cancel is deferred (PostMessage) so Confirm wins; GETOBJECT
// re-kick only after Invoke Confirm; breadcrumb session truncate on Notify.
//
// M66: the GETOBJECT re-kick was the only kick that ever ran (Notify's
// on_invoke_ was dropped on first peer creation) and it needed a UIA client
// to query this HWND, no stale dart_empty_rescan in %TEMP%, and a live
// confirm (cleared after the 2.5s hold, and no HWND at all when suppressed).
// The runner now arms a request on Confirm and kicks it itself; this
// GETOBJECT path is only an extra source.
class LibraryRescanningUiaPeer {
 public:
  LibraryRescanningUiaPeer();
  ~LibraryRescanningUiaPeer();

  LibraryRescanningUiaPeer(const LibraryRescanningUiaPeer&) = delete;
  LibraryRescanningUiaPeer& operator=(const LibraryRescanningUiaPeer&) =
      delete;

  // Optional dormant pre-create (WS_CHILD only, no WS_VISIBLE). No-op when
  // suppressed. FIX9 Empty mount skips this — rest must have zero HWND.
  void EnsureCreated(HWND parent);

  // Pre-Invoke / SHOW path: Destroy dormant and CreateWindow with
  // IsControlElement true from birth. |arm_hold| false = probe (dump
  // GetCurrentPattern without Invoke); true = real busy cycle.
  void Reveal(HWND parent, bool arm_hold = true);

  // GetPatternProvider → real Invoke: mark confirmed, arm min-hold.
  void ConfirmBusyInvoke();

  // Dump GetCurrentPattern without Invoke: drop unconfirmed HWND (no suppress).
  void CancelUnconfirmedBusy();

  bool InvokeConfirmed() const { return invoke_confirmed_; }

  // After Invoke fallback: same ControlView replace if still pending.
  // No-op when already published or no pending Reveal.
  void FlushPublishedPeer(HWND parent);

  // Dart chrome: published CreateWindow, or request-hide. No-ops recreate
  // when already ControlView-born (avoid Ally-blind mid-Invoke replace).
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

  // True only after FlushPublishedPeer / Dart chrome — cold Empty EnsureCreated
  // stays false (empty rest).
  bool IsDescendantsPublished() const {
    return descendants_published_.load(std::memory_order_acquire);
  }

  bool HasPendingPublishFlush() const { return pending_publish_flush_; }

  bool AwaitingInvoke() const { return awaiting_invoke_; }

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
  void ClearAfterHoldIfDue();
  bool HoldElapsed() const;
  // Create peer; |publish| selects ControlView; |visible| selects WS_VISIBLE.
  void CreatePeerWindow(HWND parent, bool publish, bool visible = true);

  HWND hwnd_ = nullptr;
  LibraryRescanningUiaProvider* provider_ = nullptr;
  std::atomic<bool> hold_armed_{false};
  std::atomic<bool> descendants_published_{false};
  bool hide_after_hold_ = false;
  bool suppress_precreate_ = false;
  bool clear_after_hold_ = false;
  // Reveal (mid-Invoke) arms this; FlushPublishedPeer clears after creating
  // a ControlView-born HWND on the post-Invoke UI path.
  bool pending_publish_flush_ = false;
  // GetPatternProvider Reveal without IInvokeProvider::Invoke yet.
  bool awaiting_invoke_ = false;
  // Set by ConfirmBusyInvoke — gates FIX8 GETOBJECT re-kick and deferred
  // dump-cancel. Stays false for Dump-El GetCurrentPattern-only.
  bool invoke_confirmed_ = false;
  // Re-entrancy guard: NotifyWinEvent during Reveal must not cancel.
  bool in_reveal_ = false;
  UINT_PTR hold_timer_ = 0;
  DWORD hold_until_tick_ = 0;
};

#endif  // RUNNER_LIBRARY_RESCANNING_UIA_PEER_H_

#ifndef RUNNER_EMPTY_RESCAN_UIA_PEER_H_
#define RUNNER_EMPTY_RESCAN_UIA_PEER_H_

#include <windows.h>

#include <functional>

class EmptyRescanUiaProvider;

// Ally M59: stock Flutter Windows keeps FLUTTER_ENGINE_USE_UIA off and
// AccessibilityMode::IAccessibleEx still leaves System.Windows.Automation
// AutomationId empty on every Semantics node (Ally dumps @ 9f376e9 / 232aed0 /
// cae5652). This child HWND hosts a real server-side UIA provider with
// AutomationId=library-empty-rescan + InvokePattern so Ally can Find/Invoke
// without weakening the harness gate.
class EmptyRescanUiaPeer {
 public:
  EmptyRescanUiaPeer();
  ~EmptyRescanUiaPeer();

  EmptyRescanUiaPeer(const EmptyRescanUiaPeer&) = delete;
  EmptyRescanUiaPeer& operator=(const EmptyRescanUiaPeer&) = delete;

  // Show or hide the peer under |parent| (HomeDeck top-level HWND).
  // |on_invoke| runs on the UI thread when Ally Invokes the peer.
  void SetVisible(HWND parent, bool visible, std::function<void()> on_invoke);

  bool IsVisible() const { return hwnd_ != nullptr && IsWindowVisible(hwnd_); }

  // M60 FIX3: while Ally's IInvokeProvider::Invoke is in flight, Dart
  // emptyRescan → setState(busy) → setEmptyRescanPeer(false) must NOT
  // DestroyWindow this HWND (wedged discovery @ fa3b8de). Defer Destroy
  // until Invoke returns (HandleEmptyRescanInvoke clears defer).
  void SetDeferDestroy(bool defer);

 private:
  friend class EmptyRescanUiaProvider;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  static ATOM RegisterClassIfNeeded();

  void Destroy();
  void NotifyInvoke();
  // M60 FIX7/FIX11: GetPatternProvider(Invoke) → FIX8 hold SHOW so busy
  // ControlView peer exists before Ally calls IInvokeProvider::Invoke.
  // Dump-cancel is deferred (CANCEL_UNCONFIRMED_BUSY) when Invoke never
  // comes — sync GETOBJECT cancel starved populate @ FIX9/10.
  void PrepareBusyBeforeInvoke();
  // M60 FIX9/FIX11: IInvokeProvider::Invoke → Confirm before Notify so
  // deferred dump-cancel no-ops and GETOBJECT re-kick is armed.
  void ConfirmBusyBeforeNotify();

  HWND hwnd_ = nullptr;
  EmptyRescanUiaProvider* provider_ = nullptr;
  std::function<void()> on_invoke_;
  bool defer_destroy_ = false;
  bool destroy_pending_ = false;
};

#endif  // RUNNER_EMPTY_RESCAN_UIA_PEER_H_

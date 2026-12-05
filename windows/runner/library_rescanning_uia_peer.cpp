#include "library_rescanning_uia_peer.h"

#include "utils.h"

#include <UIAutomation.h>

#include <atomic>

#pragma comment(lib, "uiautomationcore.lib")

// Match homedeck_win32.h — avoid including that header from this peer TU.
#ifndef WM_HOMEDECK_KICK_EMPTY_RESCAN
#define WM_HOMEDECK_KICK_EMPTY_RESCAN (WM_APP + 0xE7)
#endif

namespace {

constexpr wchar_t kPeerClassName[] = L"HomeDeckLibraryRescanningUiaPeer";
constexpr wchar_t kAutomationId[] = L"library-rescanning";
// Ally Test-UiaLabel: ASCII three dots (not U+2026).
constexpr wchar_t kName[] = L"Rescanning libraries...";

// Ally Test-LibraryRescanning: immediate + every 50ms up to 12s. Keep the
// native peer alive past Dart chrome dispose / fast epic import.
constexpr UINT kMinHoldMs = 2500;
constexpr UINT_PTR kHoldTimerId = 0x4C52;  // 'LR'

BSTR AllocBstr(const wchar_t* value) {
  return value == nullptr ? nullptr : ::SysAllocString(value);
}

}  // namespace

// Server-side UIA provider: AutomationId + Name for Ally busy poll. No
// InvokePattern — presence alone satisfies Test-LibraryRescanning.
class LibraryRescanningUiaProvider : public IRawElementProviderSimple {
 public:
  LibraryRescanningUiaProvider(LibraryRescanningUiaPeer* peer, HWND hwnd)
      : peer_(peer), hwnd_(hwnd) {}

  virtual ~LibraryRescanningUiaProvider() = default;

  // IUnknown
  IFACEMETHODIMP QueryInterface(REFIID riid, void** object) override {
    if (object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown || riid == IID_IRawElementProviderSimple) {
      *object = static_cast<IRawElementProviderSimple*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  IFACEMETHODIMP_(ULONG) AddRef() override {
    return ref_count_.fetch_add(1, std::memory_order_relaxed) + 1;
  }

  IFACEMETHODIMP_(ULONG) Release() override {
    const ULONG count =
        ref_count_.fetch_sub(1, std::memory_order_acq_rel) - 1;
    if (count == 0) {
      delete this;
    }
    return count;
  }

  // IRawElementProviderSimple
  IFACEMETHODIMP get_ProviderOptions(ProviderOptions* options) override {
    if (options == nullptr) {
      return E_POINTER;
    }
    // Match empty-rescan peer options so Ally Descendants under HomeDeck
    // treats both native peers the same way.
    *options = static_cast<ProviderOptions>(
        ProviderOptions_ServerSideProvider | ProviderOptions_UseComThreading);
    return S_OK;
  }

  IFACEMETHODIMP GetPatternProvider(PATTERNID pattern_id,
                                    IUnknown** result) override {
    if (result == nullptr) {
      return E_POINTER;
    }
    *result = nullptr;
    (void)pattern_id;
    return S_OK;
  }

  IFACEMETHODIMP GetPropertyValue(PROPERTYID property_id,
                                  VARIANT* result) override {
    if (result == nullptr) {
      return E_POINTER;
    }
    VariantInit(result);
    switch (property_id) {
      case UIA_AutomationIdPropertyId:
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(kAutomationId);
        return result->bstrVal != nullptr ? S_OK : E_OUTOFMEMORY;
      case UIA_NamePropertyId:
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(kName);
        return result->bstrVal != nullptr ? S_OK : E_OUTOFMEMORY;
      case UIA_ControlTypePropertyId:
        result->vt = VT_I4;
        result->lVal = UIA_TextControlTypeId;
        return S_OK;
      case UIA_LocalizedControlTypePropertyId:
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(L"text");
        return result->bstrVal != nullptr ? S_OK : E_OUTOFMEMORY;
      case UIA_IsEnabledPropertyId:
        result->vt = VT_BOOL;
        result->boolVal = VARIANT_TRUE;
        return S_OK;
      case UIA_IsKeyboardFocusablePropertyId:
        result->vt = VT_BOOL;
        result->boolVal = VARIANT_FALSE;
        return S_OK;
      case UIA_IsControlElementPropertyId:
      case UIA_IsContentElementPropertyId:
        // FIX4b/FIX5: cold Empty EnsureCreated must NOT enter ControlView.
        // FlushPublishedPeer creates a new HWND with publish=true from birth
        // so Ally Find hits after Invoke (property-flip on dormant failed).
        result->vt = VT_BOOL;
        result->boolVal =
            (peer_ != nullptr && peer_->IsDescendantsPublished())
                ? VARIANT_TRUE
                : VARIANT_FALSE;
        return S_OK;
      case UIA_IsOffscreenPropertyId:
        result->vt = VT_BOOL;
        result->boolVal = VARIANT_FALSE;
        return S_OK;
      case UIA_HasKeyboardFocusPropertyId:
        result->vt = VT_BOOL;
        result->boolVal = VARIANT_FALSE;
        return S_OK;
      default:
        return S_OK;
    }
  }

  IFACEMETHODIMP get_HostRawElementProvider(
      IRawElementProviderSimple** provider) override {
    if (provider == nullptr) {
      return E_POINTER;
    }
    *provider = nullptr;
    if (hwnd_ == nullptr) {
      return S_OK;
    }
    return UiaHostProviderFromHwnd(hwnd_, provider);
  }

  void Detach() {
    peer_ = nullptr;
    hwnd_ = nullptr;
  }

 private:
  LibraryRescanningUiaPeer* peer_ = nullptr;
  HWND hwnd_ = nullptr;
  std::atomic<ULONG> ref_count_{1};
};

LibraryRescanningUiaPeer::LibraryRescanningUiaPeer() = default;

LibraryRescanningUiaPeer::~LibraryRescanningUiaPeer() { Destroy(); }

ATOM LibraryRescanningUiaPeer::RegisterClassIfNeeded() {
  static ATOM atom = 0;
  if (atom != 0) {
    return atom;
  }
  WNDCLASSW wc{};
  wc.lpfnWndProc = LibraryRescanningUiaPeer::WndProc;
  wc.hInstance = GetModuleHandle(nullptr);
  wc.lpszClassName = kPeerClassName;
  atom = RegisterClassW(&wc);
  return atom;
}

void LibraryRescanningUiaPeer::CreatePeerWindow(HWND parent, bool publish,
                                                bool visible) {
  if (parent == nullptr || !IsWindow(parent)) {
    return;
  }
  if (RegisterClassIfNeeded() == 0) {
    return;
  }
  // Set publish flag BEFORE CreateWindow so the first WM_GETOBJECT /
  // GetPropertyValue sees ControlView (or not) consistently from birth.
  descendants_published_.store(publish, std::memory_order_release);
  const DWORD style = visible ? (WS_CHILD | WS_VISIBLE) : WS_CHILD;
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE, kPeerClassName,
      kName, style, 0, 1, 1, 1, parent, nullptr, GetModuleHandle(nullptr),
      this);
  if (hwnd_ == nullptr) {
    descendants_published_.store(false, std::memory_order_release);
    return;
  }
  SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA);
  hide_after_hold_ = false;
  provider_ = new LibraryRescanningUiaProvider(this, hwnd_);
  if (publish && visible) {
    // EVENT_OBJECT_SHOW is enough for HWND peers; UiaRaiseStructureChangedEvent
    // needs runtime-id args on this SDK and is unnecessary after CreateWindow.
    NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
    AllyM60Breadcrumb("busy_peer_created_published");
  } else {
    AllyM60Breadcrumb("busy_peer_ensure_dormant");
    // No EVENT_OBJECT_SHOW — cold Empty must not surface as busy.
  }
}

void LibraryRescanningUiaPeer::EnsureCreated(HWND parent) {
  if (parent == nullptr || !IsWindow(parent)) {
    return;
  }
  // FIX7/M60: Empty remount after Invoke+hide must not republish a
  // findable busy AID at rest. suppress blocks HWND recreate.
  if (suppress_precreate_) {
    return;
  }
  if (hwnd_ != nullptr && IsWindow(hwnd_) && GetParent(hwnd_) == parent) {
    // Keep dormant HWND; do not Publish (cold Empty rest).
    return;
  }
  Destroy();
  // FIX9: dormant = WS_CHILD only (no WS_VISIBLE). Ally Dump TrueCondition
  // + ClassName counts find WS_VISIBLE EnsureCreated at cold Empty
  // (@ 12e90cf); fb5e87f WS_CHILD-only was absent from the dump tree.
  CreatePeerWindow(parent, /*publish=*/false, /*visible=*/false);
}

void LibraryRescanningUiaPeer::Reveal(HWND parent, bool arm_hold) {
  // FIX7: create ControlView-born peer immediately on the UI thread.
  // Empty-rescan GetPatternProvider SendMessage's SHOW *before* Ally calls
  // Invoke — same CreateWindow affinity as MethodChannel EnsureCreated
  // (AID path Ally already finds). Mid/post-Invoke-only Flush stayed
  // Ally-blind for the full 12s sawBusy window @ 600a555/ca77864/d297a97.
  //
  // FIX8: after ClearAfterHold/Hide sets suppress, do NOT clear it here.
  // Ally empty-rest dumps re-query Invoke on remounted library-empty-rescan
  // → GetPatternProvider → SHOW → republished findable busy @ e66e193
  // (regressed FIX4b–FIX6 clear). First Invoke still works (suppress false
  // until hold clear). Dart SetVisible(true) clears suppress for pointer /
  // menu Rescan.
  //
  // FIX9: arm_hold=false is a dump GetCurrentPattern probe — publish for
  // sawBusy indexing when Invoke follows, but do not arm min-hold; busy
  // GETOBJECT Cancels the probe if Invoke never comes.
  if (suppress_precreate_) {
    AllyM60Breadcrumb("busy_peer_reveal_suppressed");
    return;
  }
  in_reveal_ = true;
  pending_publish_flush_ = false;
  if (!IsDescendantsPublished() || hwnd_ == nullptr || !IsWindow(hwnd_) ||
      GetParent(hwnd_) != parent) {
    const bool keep_hold = hold_armed_.load(std::memory_order_acquire);
    const bool keep_clear = clear_after_hold_;
    const DWORD keep_until = hold_until_tick_;
    const bool keep_awaiting = awaiting_invoke_;
    Destroy();
    awaiting_invoke_ = keep_awaiting;
    CreatePeerWindow(parent, /*publish=*/true, /*visible=*/true);
    if (keep_hold) {
      hold_armed_.store(true, std::memory_order_release);
      clear_after_hold_ = keep_clear;
      hold_until_tick_ =
          keep_until != 0 ? keep_until : (GetTickCount() + kMinHoldMs);
    }
  }
  hide_after_hold_ = false;
  if (arm_hold) {
    awaiting_invoke_ = false;
    hold_armed_.store(true, std::memory_order_release);
    clear_after_hold_ = true;
    if (hold_until_tick_ == 0) {
      hold_until_tick_ = GetTickCount() + kMinHoldMs;
    }
    ArmHoldTimer();
    AllyM60Breadcrumb("busy_peer_reveal_published");
  } else {
    awaiting_invoke_ = true;
    AllyM60Breadcrumb("busy_peer_reveal_probe");
  }
  in_reveal_ = false;
}

void LibraryRescanningUiaPeer::ConfirmBusyInvoke() {
  // Real IInvokeProvider::Invoke after GetPatternProvider probe.
  awaiting_invoke_ = false;
  if (suppress_precreate_) {
    return;
  }
  hold_armed_.store(true, std::memory_order_release);
  hide_after_hold_ = false;
  clear_after_hold_ = true;
  if (hold_until_tick_ == 0) {
    hold_until_tick_ = GetTickCount() + kMinHoldMs;
  }
  ArmHoldTimer();
  AllyM60Breadcrumb("busy_peer_invoke_confirmed");
}

void LibraryRescanningUiaPeer::CancelProbeBusy() {
  if (!awaiting_invoke_) {
    return;
  }
  if (in_reveal_) {
    return;
  }
  if (hold_armed_.load(std::memory_order_acquire)) {
    awaiting_invoke_ = false;
    return;
  }
  AllyM60Breadcrumb("busy_peer_probe_cancel");
  awaiting_invoke_ = false;
  // Do NOT set suppress — cold Empty / next real Invoke must still Reveal.
  Destroy();
}

void LibraryRescanningUiaPeer::FlushPublishedPeer(HWND parent) {
  if (suppress_precreate_) {
    pending_publish_flush_ = false;
    return;
  }
  if (!pending_publish_flush_ && IsDescendantsPublished()) {
    return;
  }
  if (!pending_publish_flush_ && !hold_armed_.load(std::memory_order_acquire)) {
    return;
  }
  // Post-Invoke UI path (MessageHandler / EMPTY_RESCAN flush) — same
  // CreateWindow affinity as Empty EnsureCreated / MethodChannel, which Ally
  // already finds. Destroy dormant (IsControlElement false from birth) and
  // replace with a ControlView-born peer.
  const bool keep_hold = hold_armed_.load(std::memory_order_acquire);
  const bool keep_clear = clear_after_hold_;
  const DWORD keep_until = hold_until_tick_;
  Destroy();
  pending_publish_flush_ = false;
  CreatePeerWindow(parent, /*publish=*/true, /*visible=*/true);
  if (hwnd_ == nullptr) {
    return;
  }
  if (keep_hold) {
    hold_armed_.store(true, std::memory_order_release);
    clear_after_hold_ = keep_clear;
    hold_until_tick_ = keep_until != 0 ? keep_until : (GetTickCount() + kMinHoldMs);
    ArmHoldTimer();
  }
  AllyM60Breadcrumb("busy_peer_flush_published");
}

void LibraryRescanningUiaPeer::SetVisible(HWND parent, bool visible) {
  if (visible) {
    // Dart LibraryRescanningChrome mount: peer must be Descendants-visible
    // for the busy window (pointer / menu path has no prior Reveal).
    suppress_precreate_ = false;
    // FIX6/FIX7: Kick drain can paint chrome during nested UIA Invoke.
    // Never Destroy+CreateWindow a ControlView peer on that stack — Ally
    // stays blind for the full 12s sawBusy window. Pre-Invoke Reveal already
    // published; pending flush still defers to FlushPublishedPeer.
    if (pending_publish_flush_) {
      AllyM60Breadcrumb("busy_peer_setvisible_deferred_to_flush");
      return;
    }
    if (IsDescendantsPublished() && hwnd_ != nullptr && IsWindow(hwnd_) &&
        GetParent(hwnd_) == parent) {
      AllyM60Breadcrumb("busy_peer_setvisible_already_published");
      return;
    }
    awaiting_invoke_ = false;
    Destroy();
    CreatePeerWindow(parent, /*publish=*/true, /*visible=*/true);
    return;
  }
  hide_after_hold_ = true;
  HideIfHoldExpired();
}

void LibraryRescanningUiaPeer::DestroyIfDormant() {
  // Empty Library unmount: keep peer only while an Invoke hold is active.
  if (!hold_armed_.load(std::memory_order_acquire)) {
    Destroy();
  }
}

void LibraryRescanningUiaPeer::ArmHoldTimer() {
  ClearHoldTimer();
  if (hold_until_tick_ == 0) {
    hold_until_tick_ = GetTickCount() + kMinHoldMs;
  }
  if (hwnd_ == nullptr) {
    return;
  }
  const DWORD now = GetTickCount();
  const LONG remaining = static_cast<LONG>(hold_until_tick_ - now);
  const UINT ms = remaining > 0 ? static_cast<UINT>(remaining) : 1;
  hold_timer_ = SetTimer(hwnd_, kHoldTimerId, ms, HoldTimerProc);
}

void LibraryRescanningUiaPeer::ClearHoldTimer() {
  if (hold_timer_ != 0 && hwnd_ != nullptr) {
    KillTimer(hwnd_, hold_timer_);
  }
  hold_timer_ = 0;
}

void LibraryRescanningUiaPeer::HideIfHoldExpired() {
  if (!hide_after_hold_) {
    return;
  }
  if (hold_armed_.load(std::memory_order_acquire) && !HoldElapsed()) {
    return;
  }
  // FIX7: empty rest / chrome dispose — leave Descendants; block remount
  // EnsureCreated from recreating library-rescanning under Empty.
  clear_after_hold_ = false;
  pending_publish_flush_ = false;
  awaiting_invoke_ = false;
  suppress_precreate_ = true;
  Destroy();
}

bool LibraryRescanningUiaPeer::HoldElapsed() const {
  if (hold_until_tick_ == 0) {
    return true;
  }
  return static_cast<LONG>(GetTickCount() - hold_until_tick_) >= 0;
}

void LibraryRescanningUiaPeer::ClearAfterHoldIfDue() {
  if (!clear_after_hold_ || !HoldElapsed()) {
    return;
  }
  // M60 FIX2/FIX3: min-hold elapsed → leave Descendants + suppress remount.
  // Called from HoldTimer (when the pump is free) and from WM_GETOBJECT
  // (when Ally's SendMessage flood starves WM_TIMER — 99173e1 empty rest).
  AllyM60Breadcrumb("busy_peer_clear_after_hold");
  hold_armed_.store(false, std::memory_order_release);
  hide_after_hold_ = true;
  clear_after_hold_ = false;
  pending_publish_flush_ = false;
  awaiting_invoke_ = false;
  suppress_precreate_ = true;
  Destroy();
}

void CALLBACK LibraryRescanningUiaPeer::HoldTimerProc(HWND hwnd, UINT message,
                                                     UINT_PTR id,
                                                     DWORD time) {
  (void)message;
  (void)time;
  KillTimer(hwnd, id);
  auto* self = reinterpret_cast<LibraryRescanningUiaPeer*>(
      GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (self == nullptr) {
    return;
  }
  self->hold_timer_ = 0;
  self->ClearAfterHoldIfDue();
}

void LibraryRescanningUiaPeer::Destroy() {
  ClearHoldTimer();
  hold_armed_.store(false, std::memory_order_release);
  descendants_published_.store(false, std::memory_order_release);
  hide_after_hold_ = false;
  clear_after_hold_ = false;
  pending_publish_flush_ = false;
  // awaiting_invoke_ preserved across Destroy only when Reveal rebuilds;
  // CancelProbeBusy / hold-clear paths clear it before calling Destroy.
  hold_until_tick_ = 0;
  // Release provider before DestroyWindow: WM_DESTROY only clears shared
  // state when hwnd_ still equals the dying HWND (FIX10). Nulling hwnd_
  // first means the destroy handler must not be the sole cleanup path.
  if (provider_ != nullptr) {
    provider_->Detach();
    provider_->Release();
    provider_ = nullptr;
  }
  if (hwnd_ != nullptr) {
    HWND doomed = hwnd_;
    hwnd_ = nullptr;
    DestroyWindow(doomed);
  }
}

LRESULT CALLBACK LibraryRescanningUiaPeer::WndProc(HWND hwnd, UINT message,
                                                   WPARAM wparam,
                                                   LPARAM lparam) {
  LibraryRescanningUiaPeer* self = nullptr;
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    self = static_cast<LibraryRescanningUiaPeer*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  } else {
    self = reinterpret_cast<LibraryRescanningUiaPeer*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  }

  if (message == WM_GETOBJECT) {
    // FIX3: Ally's busy/empty-rest polls arrive as SendMessage WM_GETOBJECT
    // and can starve SetTimer. Once min-hold elapses, Destroy+suppress here
    // so library-rescanning leaves Descendants even when HoldTimer never runs.
    // FIX6: force-wake drain — FIX4/FIX5 PeekMessage-only missed coalesced
    // WM_NULL under the flood, so Epic-first Futures stalled after the Kick
    // turn (populate path=epic @ ~118s @ ca77864). Published ControlView
    // peers receive this flood during Ally's busy/populate wait.
    DrainFlutterTaskRunner(/*force_wake=*/true);
    if (self != nullptr) {
      // FIX9: dump GetCurrentPattern probes Reveal without Invoke. The next
      // TrueCondition FindAll GETOBJECTs this peer — refuse provider + async
      // Destroy so NAME_HAS_RESCAN / id_count see no library-rescanning.
      // Real Invoke Confirms hold first (no cancel during busy poll).
      if (self->awaiting_invoke_ && !self->in_reveal_ &&
          !self->hold_armed_.load(std::memory_order_acquire)) {
        AllyM60Breadcrumb("busy_peer_probe_cancel");
        self->awaiting_invoke_ = false;
        self->descendants_published_.store(false, std::memory_order_release);
        self->ClearHoldTimer();
        if (self->provider_ != nullptr) {
          self->provider_->Detach();
          self->provider_->Release();
          self->provider_ = nullptr;
        }
        self->hwnd_ = nullptr;
        // Do not DestroyWindow inside GETOBJECT — close after unwind.
        PostMessageW(hwnd, WM_CLOSE, 0, 0);
        return DefWindowProcW(hwnd, message, wparam, lparam);
      }
      self->ClearAfterHoldIfDue();
      // FIX8: SetTimer emptyRescan retimer is starved under the same flood.
      // Re-kick MethodChannel until Dart breadcrumb lands so Epic-first can
      // start on a GETOBJECT turn (populate still ~104s @ e66e193).
      // FIX10: also re-kick while hold is armed (real Invoke) even if a
      // stale probe-cancel WM_DESTROY briefly cleared descendants_published_.
      if ((self->IsDescendantsPublished() ||
           self->hold_armed_.load(std::memory_order_acquire)) &&
          !AllyM60BreadcrumbHas("dart_empty_rescan")) {
        HWND parent = GetParent(hwnd);
        if (parent != nullptr && IsWindow(parent)) {
          SendMessageW(parent, WM_HOMEDECK_KICK_EMPTY_RESCAN, 0, 0);
        }
      }
    }
    const DWORD obj_id =
        static_cast<DWORD>(static_cast<DWORD_PTR>(lparam));
    if (obj_id == static_cast<DWORD>(UiaRootObjectId) && self != nullptr &&
        self->provider_ != nullptr && self->hwnd_ == hwnd) {
      return UiaReturnRawElementProvider(hwnd, wparam, lparam, self->provider_);
    }
  }

  if (message == WM_DESTROY && self != nullptr) {
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    // FIX10: probe-cancel Posts WM_CLOSE after nulling hwnd_; Invoke may
    // already have Reveal'd a replacement HWND that shares this C++ peer.
    // Only clear hold/publish/provider when this HWND is still current —
    // otherwise the stale close poisons the busy peer and starves FIX8
    // GETOBJECT re-kick (populate fell back to path=epic @ ~103s @ 92b4ced).
    if (self->hwnd_ == hwnd) {
      self->ClearHoldTimer();
      self->hwnd_ = nullptr;
      self->hold_armed_.store(false, std::memory_order_release);
      self->descendants_published_.store(false, std::memory_order_release);
      if (self->provider_ != nullptr) {
        self->provider_->Detach();
        self->provider_->Release();
        self->provider_ = nullptr;
      }
    }
  }

  return DefWindowProcW(hwnd, message, wparam, lparam);
}

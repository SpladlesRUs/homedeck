#include "library_rescanning_uia_peer.h"

#include <UIAutomation.h>

#include <atomic>

#include "utils.h"

#pragma comment(lib, "uiautomationcore.lib")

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
  explicit LibraryRescanningUiaProvider(HWND hwnd) : hwnd_(hwnd) {}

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
        // FIX6b / M60 FIX: always ControlView while HWND exists. Gating on
        // IsWindowVisible (M60 dormant) left Ally sawBusy=False even after
        // Reveal ShowWindow — invisible HWND children never enter the
        // HomeDeck Descendants walk Ally uses. Empty rest clears by Destroy.
        result->vt = VT_BOOL;
        result->boolVal = VARIANT_TRUE;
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

  void Detach() { hwnd_ = nullptr; }

 private:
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
    ShowWindow(hwnd_, SW_SHOWNA);
    return;
  }
  Destroy();
  if (RegisterClassIfNeeded() == 0) {
    return;
  }
  // MethodChannel UI path CreateWindow (not mid-Invoke). Same shape as
  // HomeDeckEmptyRescanUiaPeer: WS_CHILD|WS_VISIBLE so Ally TreeScope
  // Descendants ControlView Find matches AutomationId/Name before Invoke
  // returns (FIX6b). M60 dormant (no WS_VISIBLE) never entered that walk.
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE, kPeerClassName,
      kName, WS_CHILD | WS_VISIBLE, 0, 1, 1, 1, parent, nullptr,
      GetModuleHandle(nullptr), this);
  if (hwnd_ == nullptr) {
    return;
  }
  SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA);
  hide_after_hold_ = false;
  provider_ = new LibraryRescanningUiaProvider(hwnd_);
  NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
}

void LibraryRescanningUiaPeer::Reveal(HWND parent) {
  // Invoke path: peer must already be a HomeDeck Descendants node from
  // EnsureCreated (WS_VISIBLE). Do not CreateWindow here (FIX5 mid-Invoke
  // CreateWindow never appeared in Ally's walk). Arm min-hold only.
  // Clear suppress so a fresh Empty mount can pre-create after rest clear.
  suppress_precreate_ = false;
  if (hwnd_ == nullptr || !IsWindow(hwnd_) || GetParent(hwnd_) != parent) {
    // Last-resort MethodChannel-shaped create if Empty mount raced Invoke.
    EnsureCreated(parent);
  } else {
    ShowWindow(hwnd_, SW_SHOWNA);
  }
  if (hwnd_ == nullptr) {
    return;
  }
  hold_armed_.store(true, std::memory_order_release);
  hide_after_hold_ = false;
  // FIX3: always leave Descendants after min-hold even if Dart never hid
  // chrome / HoldTimer is starved — WM_GETOBJECT from Ally clears too.
  clear_after_hold_ = true;
  ArmHoldTimer();
  NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
}

void LibraryRescanningUiaPeer::SetVisible(HWND parent, bool visible) {
  if (visible) {
    // Dart LibraryRescanningChrome mount: peer must be Descendants-visible
    // for the busy window (pointer / menu path has no prior Reveal).
    suppress_precreate_ = false;
    EnsureCreated(parent);
    return;
  }
  hide_after_hold_ = true;
  HideIfHoldExpired();
}

void LibraryRescanningUiaPeer::DestroyIfDormant() {
  // Empty Library unmount: keep peer only while an Invoke min-hold is active.
  if (!hold_armed_.load(std::memory_order_acquire)) {
    Destroy();
  }
}

void LibraryRescanningUiaPeer::ArmHoldTimer() {
  ClearHoldTimer();
  hold_until_tick_ = GetTickCount() + kMinHoldMs;
  if (hwnd_ == nullptr) {
    return;
  }
  hold_timer_ = SetTimer(hwnd_, kHoldTimerId, kMinHoldMs, HoldTimerProc);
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
  // FIX4: HandleEmptyRescanInvoke must not Reveal after this (recreate).
  AllyM60Breadcrumb("busy_peer_clear_after_hold");
  hold_armed_.store(false, std::memory_order_release);
  hide_after_hold_ = true;
  clear_after_hold_ = false;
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
  hide_after_hold_ = false;
  clear_after_hold_ = false;
  hold_until_tick_ = 0;
  if (hwnd_ != nullptr) {
    HWND doomed = hwnd_;
    hwnd_ = nullptr;
    DestroyWindow(doomed);
    return;
  }
  if (provider_ != nullptr) {
    provider_->Detach();
    provider_->Release();
    provider_ = nullptr;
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
    // FIX4: also drain FlutterTaskRunnerWindow so Epic-first async work
    // progresses while Ally is SendMessage-flooding this HWND.
    DrainFlutterTaskRunner();
    if (self != nullptr) {
      self->ClearAfterHoldIfDue();
    }
    const DWORD obj_id =
        static_cast<DWORD>(static_cast<DWORD_PTR>(lparam));
    if (obj_id == static_cast<DWORD>(UiaRootObjectId) && self != nullptr &&
        self->provider_ != nullptr) {
      return UiaReturnRawElementProvider(hwnd, wparam, lparam, self->provider_);
    }
  }

  if (message == WM_DESTROY && self != nullptr) {
    self->ClearHoldTimer();
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    if (self->hwnd_ == hwnd) {
      self->hwnd_ = nullptr;
    }
    self->hold_armed_.store(false, std::memory_order_release);
    if (self->provider_ != nullptr) {
      self->provider_->Detach();
      self->provider_->Release();
      self->provider_ = nullptr;
    }
  }

  return DefWindowProcW(hwnd, message, wparam, lparam);
}

#include "library_rescanning_uia_peer.h"

#include <UIAutomation.h>

#include <atomic>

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
      case UIA_IsContentElementPropertyId: {
        result->vt = VT_BOOL;
        // Dormant pre-create (no WS_VISIBLE) must not appear in Ally
        // ControlView Descendants as busy at empty rest (M60).
        const bool shown = hwnd_ != nullptr && IsWindowVisible(hwnd_);
        result->boolVal = shown ? VARIANT_TRUE : VARIANT_FALSE;
        return S_OK;
      }
      case UIA_IsOffscreenPropertyId: {
        result->vt = VT_BOOL;
        const bool shown = hwnd_ != nullptr && IsWindowVisible(hwnd_);
        result->boolVal = shown ? VARIANT_FALSE : VARIANT_TRUE;
        return S_OK;
      }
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
  // findable busy AID at rest. suppress blocks even dormant HWND recreate.
  if (suppress_precreate_) {
    return;
  }
  if (hwnd_ != nullptr && IsWindow(hwnd_) && GetParent(hwnd_) == parent) {
    // Keep dormant — Reveal owns ShowWindow. Showing here left
    // library-rescanning WS_VISIBLE at empty rest (Ally M59 soft debt).
    return;
  }
  Destroy();
  if (RegisterClassIfNeeded() == 0) {
    return;
  }
  // MethodChannel UI path CreateWindow (not mid-Invoke). WS_CHILD only —
  // no WS_VISIBLE. Ally Descendants Find for busy needs a live provider
  // HWND before Invoke; visibility waits for Reveal (SHOW_RESCANNING).
  // Pre-create that stayed WS_VISIBLE was still findable at empty rest.
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE, kPeerClassName,
      kName, WS_CHILD, 0, 1, 1, 1, parent, nullptr,
      GetModuleHandle(nullptr), this);
  if (hwnd_ == nullptr) {
    return;
  }
  SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA);
  hide_after_hold_ = false;
  provider_ = new LibraryRescanningUiaProvider(hwnd_);
}

void LibraryRescanningUiaPeer::Reveal(HWND parent) {
  // Invoke path: peer HWND should already exist from EnsureCreated (dormant).
  // Do not rely on CreateWindow here (FIX5 mid-Invoke CreateWindow never
  // appeared in Ally's walk). Show + arm min-hold so immediate Descendants
  // Find hits AutomationId/Name while Invoke returns.
  // Clear suppress so a fresh Invoke can show busy after an empty-rest cycle.
  suppress_precreate_ = false;
  if (hwnd_ == nullptr || !IsWindow(hwnd_) || GetParent(hwnd_) != parent) {
    // Last-resort MethodChannel-shaped create if Empty mount raced Invoke.
    EnsureCreated(parent);
  }
  if (hwnd_ == nullptr) {
    return;
  }
  ShowWindow(hwnd_, SW_SHOWNA);
  hold_armed_.store(true, std::memory_order_release);
  hide_after_hold_ = false;
  ArmHoldTimer();
  NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
}

void LibraryRescanningUiaPeer::SetVisible(HWND parent, bool visible) {
  if (visible) {
    // Dart LibraryRescanningChrome mount: peer must be Descendants-visible
    // for the busy window (pointer / menu path has no prior Reveal).
    suppress_precreate_ = false;
    EnsureCreated(parent);
    if (hwnd_ != nullptr) {
      ShowWindow(hwnd_, SW_SHOWNA);
      NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
    }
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
  if (hold_armed_.load(std::memory_order_acquire)) {
    const DWORD now = GetTickCount();
    if (hold_until_tick_ != 0 &&
        static_cast<LONG>(now - hold_until_tick_) < 0) {
      return;
    }
  }
  // FIX7: empty rest / chrome dispose — leave Descendants; block remount
  // EnsureCreated from recreating library-rescanning under Empty.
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
  // Min-hold elapsed even if Dart has not yet requested hide — allow
  // DestroyIfDormant / HideIfHoldExpired to drop the peer.
  self->hold_armed_.store(false, std::memory_order_release);
  self->HideIfHoldExpired();
}

void LibraryRescanningUiaPeer::Destroy() {
  ClearHoldTimer();
  hold_armed_.store(false, std::memory_order_release);
  hide_after_hold_ = false;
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

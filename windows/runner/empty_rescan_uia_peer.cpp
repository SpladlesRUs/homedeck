#include "empty_rescan_uia_peer.h"

#include "utils.h"

#include <UIAutomation.h>

#include <atomic>
#include <string>

#pragma comment(lib, "uiautomationcore.lib")

// Match homedeck_win32.h — avoid including that header from this peer TU.
#ifndef WM_HOMEDECK_SHOW_RESCANNING
#define WM_HOMEDECK_SHOW_RESCANNING (WM_APP + 0xE6)
#endif
#ifndef WM_HOMEDECK_CONFIRM_BUSY_INVOKE
#define WM_HOMEDECK_CONFIRM_BUSY_INVOKE (WM_APP + 0xE8)
#endif
#ifndef WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY
#define WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY (WM_APP + 0xE9)
#endif

namespace {

constexpr wchar_t kPeerClassName[] = L"HomeDeckEmptyRescanUiaPeer";
constexpr wchar_t kAutomationId[] = L"library-empty-rescan";
constexpr wchar_t kName[] = L"Rescan all";

BSTR AllocBstr(const wchar_t* value) {
  return value == nullptr ? nullptr : ::SysAllocString(value);
}

}  // namespace

// Server-side UIA provider: AutomationId + Name + Button + InvokePattern.
class EmptyRescanUiaProvider : public IRawElementProviderSimple,
                               public IInvokeProvider {
 public:
  explicit EmptyRescanUiaProvider(EmptyRescanUiaPeer* peer, HWND hwnd)
      : peer_(peer), hwnd_(hwnd) {}

  virtual ~EmptyRescanUiaProvider() = default;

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
    if (riid == IID_IInvokeProvider) {
      *object = static_cast<IInvokeProvider*>(this);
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
    if (pattern_id == UIA_InvokePatternId) {
      // FIX7: Ally indexes ControlView *before* Invoke. Publish busy chrome
      // here (pre-Invoke) via Sync SendMessage to the UI thread — mid/post-
      // Invoke CreateWindow stayed Ally-blind for 12s @ FIX5/FIX6.
      // FIX11: FIX8 hold Reveal (not FIX9 probe). Dump-cancel is deferred so
      // sync GETOBJECT cancel cannot starve kick/drain before Confirm.
      if (peer_ != nullptr) {
        peer_->PrepareBusyBeforeInvoke();
      }
      *result = static_cast<IInvokeProvider*>(this);
      AddRef();
    }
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
        result->lVal = UIA_ButtonControlTypeId;
        return S_OK;
      case UIA_LocalizedControlTypePropertyId:
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(L"button");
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

  // IInvokeProvider
  IFACEMETHODIMP Invoke() override {
    if (peer_ != nullptr) {
      // FIX11: Confirm before Notify so deferred dump-cancel no-ops and
      // GETOBJECT re-kick is armed for FIX8 sync Epic populate.
      peer_->ConfirmBusyBeforeNotify();
      peer_->NotifyInvoke();
    }
    return S_OK;
  }

  void Detach() {
    peer_ = nullptr;
    hwnd_ = nullptr;
  }

 private:
  EmptyRescanUiaPeer* peer_ = nullptr;
  HWND hwnd_ = nullptr;
  std::atomic<ULONG> ref_count_{1};
};

EmptyRescanUiaPeer::EmptyRescanUiaPeer() = default;

EmptyRescanUiaPeer::~EmptyRescanUiaPeer() { Destroy(); }

ATOM EmptyRescanUiaPeer::RegisterClassIfNeeded() {
  static ATOM atom = 0;
  if (atom != 0) {
    return atom;
  }
  WNDCLASSW wc{};
  wc.lpfnWndProc = EmptyRescanUiaPeer::WndProc;
  wc.hInstance = GetModuleHandle(nullptr);
  wc.lpszClassName = kPeerClassName;
  atom = RegisterClassW(&wc);
  return atom;
}

void EmptyRescanUiaPeer::SetDeferDestroy(bool defer) {
  defer_destroy_ = defer;
  if (!defer && destroy_pending_) {
    destroy_pending_ = false;
    Destroy();
  }
}

void EmptyRescanUiaPeer::SetVisible(HWND parent, bool visible,
                                    std::function<void()> on_invoke) {
  if (!visible || parent == nullptr || !IsWindow(parent)) {
    Destroy();
    return;
  }
  destroy_pending_ = false;
  if (hwnd_ != nullptr && IsWindow(hwnd_) && GetParent(hwnd_) == parent) {
    on_invoke_ = std::move(on_invoke);
    ShowWindow(hwnd_, SW_SHOWNA);
    return;
  }
  // Force destroy even when defer is armed — remount replaces the HWND.
  defer_destroy_ = false;
  destroy_pending_ = false;
  Destroy();
  // M66: assign after Destroy() (which clears it). Assigning first left
  // every freshly created peer without a callback, so Invoke never reached
  // NotifyEmptyRescan.
  on_invoke_ = std::move(on_invoke);
  if (RegisterClassIfNeeded() == 0) {
    return;
  }
  // 1x1 visible child — Ally FindAll Descendants matches AutomationId; mouse
  // hit-testing is not required for InvokePattern.
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE, kPeerClassName,
      kName, WS_CHILD | WS_VISIBLE, 0, 0, 1, 1, parent, nullptr,
      GetModuleHandle(nullptr), this);
  if (hwnd_ == nullptr) {
    return;
  }
  SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA);
  provider_ = new EmptyRescanUiaProvider(this, hwnd_);
  // Notify clients that a new accessible HWND appeared under HomeDeck.
  NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
}

void EmptyRescanUiaPeer::Destroy() {
  if (defer_destroy_ && hwnd_ != nullptr) {
    // Keep the Invoked HWND alive until SetDeferDestroy(false).
    destroy_pending_ = true;
    on_invoke_ = nullptr;
    return;
  }
  destroy_pending_ = false;
  on_invoke_ = nullptr;
  if (hwnd_ != nullptr) {
    // WM_DESTROY detaches + Releases the provider (UIA may still hold refs).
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

void EmptyRescanUiaPeer::NotifyInvoke() {
  // Copy: the callback can re-enter Destroy(), which clears on_invoke_;
  // destroying the std::function being executed is a use-after-free.
  std::function<void()> callback = on_invoke_;
  if (callback) {
    callback();
  } else {
    AllyM60Breadcrumb("empty_rescan_invoke_no_callback");
  }
}

void EmptyRescanUiaPeer::PrepareBusyBeforeInvoke() {
  if (hwnd_ == nullptr || !IsWindow(hwnd_)) {
    return;
  }
  HWND parent = GetParent(hwnd_);
  if (parent == nullptr || !IsWindow(parent)) {
    return;
  }
  AllyM60Breadcrumb("empty_rescan_prepare_busy_before_invoke");
  // FIX11/FIX8: WPARAM 0 = hold Reveal for sawBusy. Dump GetCurrentPattern
  // without Invoke is cleared by deferred CANCEL_UNCONFIRMED_BUSY (not
  // sync GETOBJECT cancel — that starved populate @ FIX9/10).
  SendMessageW(parent, WM_HOMEDECK_SHOW_RESCANNING, 0, 0);
  PostMessageW(parent, WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY, 0, 0);
}

void EmptyRescanUiaPeer::ConfirmBusyBeforeNotify() {
  if (hwnd_ == nullptr || !IsWindow(hwnd_)) {
    AllyM60Breadcrumb("empty_rescan_confirm_skipped_no_hwnd");
    return;
  }
  HWND parent = GetParent(hwnd_);
  if (parent == nullptr || !IsWindow(parent)) {
    AllyM60Breadcrumb("empty_rescan_confirm_skipped_no_parent");
    return;
  }
  AllyM60Breadcrumb("empty_rescan_confirm_busy_before_notify");
  // Mark confirmed before NotifyEmptyRescan's SHOW/KICK so deferred cancel
  // no-ops and busy GETOBJECT may re-kick.
  SendMessageW(parent, WM_HOMEDECK_CONFIRM_BUSY_INVOKE, 0, 0);
}

LRESULT CALLBACK EmptyRescanUiaPeer::WndProc(HWND hwnd, UINT message,
                                             WPARAM wparam, LPARAM lparam) {
  EmptyRescanUiaPeer* self = nullptr;
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    self = static_cast<EmptyRescanUiaPeer*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  } else {
    self = reinterpret_cast<EmptyRescanUiaPeer*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  }

  if (message == WM_GETOBJECT) {
    // Ally Find/Invoke floods GETOBJECT on this peer; force-wake Dart tasks
    // so Epic-first can advance even before the busy peer is published.
    DrainFlutterTaskRunner(/*force_wake=*/true);
    const DWORD obj_id =
        static_cast<DWORD>(static_cast<DWORD_PTR>(lparam));
    if (obj_id == static_cast<DWORD>(UiaRootObjectId) && self != nullptr &&
        self->provider_ != nullptr) {
      return UiaReturnRawElementProvider(hwnd, wparam, lparam, self->provider_);
    }
  }

  if (message == WM_DESTROY && self != nullptr) {
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    if (self->hwnd_ == hwnd) {
      self->hwnd_ = nullptr;
    }
    if (self->provider_ != nullptr) {
      self->provider_->Detach();
      self->provider_->Release();
      self->provider_ = nullptr;
    }
  }

  return DefWindowProcW(hwnd, message, wparam, lparam);
}

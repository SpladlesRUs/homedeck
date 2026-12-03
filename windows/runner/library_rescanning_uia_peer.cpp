#include "library_rescanning_uia_peer.h"

#include <UIAutomation.h>

#include <atomic>

#pragma comment(lib, "uiautomationcore.lib")

namespace {

constexpr wchar_t kPeerClassName[] = L"HomeDeckLibraryRescanningUiaPeer";
constexpr wchar_t kAutomationId[] = L"library-rescanning";
// Ally Test-UiaLabel: ASCII three dots (not U+2026).
constexpr wchar_t kName[] = L"Rescanning libraries...";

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

void LibraryRescanningUiaPeer::SetVisible(HWND parent, bool visible) {
  if (!visible || parent == nullptr || !IsWindow(parent)) {
    Destroy();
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
  // 1x1 visible child — Ally FindAll Descendants matches Name/AutomationId.
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE, kPeerClassName,
      kName, WS_CHILD | WS_VISIBLE, 0, 1, 1, 1, parent, nullptr,
      GetModuleHandle(nullptr), this);
  if (hwnd_ == nullptr) {
    return;
  }
  SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA);
  provider_ = new LibraryRescanningUiaProvider(hwnd_);
  NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
}

void LibraryRescanningUiaPeer::Destroy() {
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

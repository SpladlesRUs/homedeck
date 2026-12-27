#include "settings_uia_peer.h"

#include <UIAutomation.h>

#include <atomic>

#pragma comment(lib, "uiautomationcore.lib")

namespace {

BSTR AllocBstr(const wchar_t* value) {
  return value == nullptr ? nullptr : ::SysAllocString(value);
}

#ifndef UIA_E_ELEMENTNOTAVAILABLE
#define UIA_E_ELEMENTNOTAVAILABLE ((HRESULT)0x80040201L)
#endif

constexpr UINT kActivateMessage = WM_APP + 0x167;
constexpr UINT_PTR kHideTimerId = 1;

}  // namespace

class SettingsUiaProvider : public IRawElementProviderSimple,
                            public IInvokeProvider,
                            public IToggleProvider {
 public:
  SettingsUiaProvider(SettingsUiaPeer* peer, HWND hwnd)
      : peer_(peer), hwnd_(hwnd) {}

  virtual ~SettingsUiaProvider() = default;

  // IUnknown
  IFACEMETHODIMP QueryInterface(REFIID riid, void** object) override {
    if (object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown || riid == IID_IRawElementProviderSimple) {
      *object = static_cast<IRawElementProviderSimple*>(this);
    } else if (riid == IID_IInvokeProvider && !IsText()) {
      *object = static_cast<IInvokeProvider*>(this);
    } else if (riid == IID_IToggleProvider && IsToggle()) {
      *object = static_cast<IToggleProvider*>(this);
    } else {
      *object = nullptr;
      return E_NOINTERFACE;
    }
    AddRef();
    return S_OK;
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
    if (pattern_id == UIA_InvokePatternId && !IsText()) {
      *result = static_cast<IInvokeProvider*>(this);
      AddRef();
    } else if (pattern_id == UIA_TogglePatternId && IsToggle()) {
      *result = static_cast<IToggleProvider*>(this);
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
    if (peer_ == nullptr) {
      return S_OK;
    }
    switch (property_id) {
      case UIA_AutomationIdPropertyId:
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(peer_->automation_id_);
        return result->bstrVal != nullptr ? S_OK : E_OUTOFMEMORY;
      case UIA_NamePropertyId: {
        const auto name = peer_->name_reader_ ? peer_->name_reader_() : peer_->name_;
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(name.c_str());
        return result->bstrVal != nullptr ? S_OK : E_OUTOFMEMORY;
      }
      case UIA_ControlTypePropertyId:
        result->vt = VT_I4;
        result->lVal = IsText()     ? UIA_TextControlTypeId
                       : IsToggle() ? UIA_CheckBoxControlTypeId
                                    : UIA_ButtonControlTypeId;
        return S_OK;
      case UIA_LocalizedControlTypePropertyId:
        result->vt = VT_BSTR;
        result->bstrVal = AllocBstr(IsText()     ? L"text"
                                    : IsToggle() ? L"check box"
                                                 : L"button");
        return result->bstrVal != nullptr ? S_OK : E_OUTOFMEMORY;
      case UIA_IsEnabledPropertyId:
      case UIA_IsControlElementPropertyId:
      case UIA_IsContentElementPropertyId:
        result->vt = VT_BOOL;
        result->boolVal = VARIANT_TRUE;
        return S_OK;
      case UIA_IsKeyboardFocusablePropertyId:
      case UIA_IsOffscreenPropertyId:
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
    // UIA may call a provider it still holds after its peer HWND is gone
    // (Detach clears peer_), and an STA re-entrant call can land while the
    // peer is mid-update. Copy the callback so a SetOnInvokeNow / Destroy
    // during the call can never free the target being executed.
    SettingsUiaPeer* peer = peer_;
    if (peer == nullptr || hwnd_ == nullptr) {
      return UIA_E_ELEMENTNOTAVAILABLE;
    }
    std::function<void()> now = peer->on_invoke_now_;
    std::function<void()> cancelled = now ? peer->on_invoke_cancelled_ : nullptr;
    if (now) {
      now();
    }
    if (peer_ != nullptr) {
      if (!peer_->PostActivate(std::move(cancelled))) {
        return UIA_E_ELEMENTNOTAVAILABLE;
      }
    } else if (cancelled) {
      cancelled();
      return UIA_E_ELEMENTNOTAVAILABLE;
    }
    return S_OK;
  }

  // IToggleProvider
  IFACEMETHODIMP Toggle() override {
    if (peer_ == nullptr || hwnd_ == nullptr) {
      return UIA_E_ELEMENTNOTAVAILABLE;
    }
    return peer_->PostActivate() ? S_OK : UIA_E_ELEMENTNOTAVAILABLE;
  }

  IFACEMETHODIMP get_ToggleState(enum ToggleState* state) override {
    if (state == nullptr) {
      return E_POINTER;
    }
    *state = peer_ != nullptr && peer_->toggle_on_ ? ToggleState_On
                                                   : ToggleState_Off;
    return S_OK;
  }

  void Detach() {
    peer_ = nullptr;
    hwnd_ = nullptr;
  }

 private:
  bool IsToggle() const {
    return peer_ != nullptr && peer_->kind_ == SettingsUiaPeer::Kind::kToggle;
  }

  bool IsText() const {
    return peer_ != nullptr && peer_->kind_ == SettingsUiaPeer::Kind::kText;
  }

  SettingsUiaPeer* peer_ = nullptr;
  HWND hwnd_ = nullptr;
  std::atomic<ULONG> ref_count_{1};
};

SettingsUiaPeer::SettingsUiaPeer(Kind kind, const wchar_t* class_name,
                                 const wchar_t* automation_id,
                                 const wchar_t* name, int x)
    : kind_(kind),
      class_name_(class_name),
      automation_id_(automation_id),
      name_(name),
      x_(x) {}

SettingsUiaPeer::~SettingsUiaPeer() { Destroy(); }

ATOM SettingsUiaPeer::RegisterClassIfNeeded() {
  if (atom_ != 0) {
    return atom_;
  }
  WNDCLASSW wc{};
  wc.lpfnWndProc = SettingsUiaPeer::WndProc;
  wc.hInstance = GetModuleHandle(nullptr);
  wc.lpszClassName = class_name_;
  atom_ = RegisterClassW(&wc);
  if (atom_ == 0 && GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
    WNDCLASSW existing{};
    atom_ = static_cast<ATOM>(
        GetClassInfoW(GetModuleHandle(nullptr), class_name_, &existing));
  }
  return atom_;
}

void SettingsUiaPeer::SetVisible(HWND parent, bool visible,
                                 std::function<void()> on_activate,
                                 UINT hide_delay_ms) {
  // CreateWindowEx / DestroyWindow / UIA calls can dispatch messages that
  // land back here; a nested create would orphan a visible HWND. Apply the
  // newest nested request once the outer call is done.
  if (in_set_visible_) {
    deferred_ = Request{parent, visible, std::move(on_activate), hide_delay_ms};
    return;
  }
  in_set_visible_ = true;
  ApplyVisible(parent, visible, std::move(on_activate), hide_delay_ms);
  in_set_visible_ = false;
  if (deferred_.has_value()) {
    Request next = std::move(*deferred_);
    deferred_.reset();
    SetVisible(next.parent, next.visible, std::move(next.on_activate),
               next.hide_delay_ms);
  }
}

void SettingsUiaPeer::ApplyVisible(HWND parent, bool visible,
                                   std::function<void()> on_activate,
                                   UINT hide_delay_ms) {
  const bool alive = hwnd_ != nullptr && IsWindow(hwnd_);
  if (!visible || parent == nullptr || !IsWindow(parent)) {
    // Hide, never destroy: a UIA client may be mid-FindAll over this HWND.
    if (!alive || !IsWindowVisible(hwnd_)) {
      return;
    }
    if (hide_delay_ms == 0) {
      CancelPendingHide();
      ShowWindow(hwnd_, SW_HIDE);
    } else if (!hide_pending_) {
      hide_pending_ = SetTimer(hwnd_, kHideTimerId, hide_delay_ms, nullptr) != 0;
      if (!hide_pending_) {
        ShowWindow(hwnd_, SW_HIDE);
      }
    }
    return;
  }
  CancelPendingHide();
  on_activate_ = std::move(on_activate);
  if (alive && GetParent(hwnd_) == parent) {
    if (!IsWindowVisible(hwnd_)) {
      ShowWindow(hwnd_, SW_SHOWNA);
      NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
    }
    return;
  }
  std::function<void()> callback = std::move(on_activate_);
  Destroy();
  on_activate_ = std::move(callback);
  if (RegisterClassIfNeeded() == 0) {
    return;
  }
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE, class_name_,
      name_.c_str(),
      WS_CHILD | WS_VISIBLE, x_, 0, 1, 1, parent, nullptr,
      GetModuleHandle(nullptr), this);
  if (hwnd_ == nullptr) {
    return;
  }
  SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA);
  provider_ = new SettingsUiaProvider(this, hwnd_);
  NotifyWinEvent(EVENT_OBJECT_SHOW, hwnd_, OBJID_WINDOW, CHILDID_SELF);
}

void SettingsUiaPeer::SetToggleState(bool on) {
  if (toggle_on_ == on) {
    return;
  }
  toggle_on_ = on;
  if (kind_ != Kind::kToggle || provider_ == nullptr || hwnd_ == nullptr) {
    return;
  }
  VARIANT old_value;
  VARIANT new_value;
  VariantInit(&old_value);
  VariantInit(&new_value);
  old_value.vt = VT_I4;
  old_value.lVal = on ? ToggleState_Off : ToggleState_On;
  new_value.vt = VT_I4;
  new_value.lVal = on ? ToggleState_On : ToggleState_Off;
  SettingsUiaProvider* provider = provider_;
  provider->AddRef();
  UiaRaiseAutomationPropertyChangedEvent(
      provider, UIA_ToggleToggleStatePropertyId, old_value, new_value);
  provider->Release();
}

void SettingsUiaPeer::SetName(const std::wstring& name) {
  if (name_ == name) {
    return;
  }
  VARIANT old_value;
  VARIANT new_value;
  VariantInit(&old_value);
  VariantInit(&new_value);
  old_value.vt = VT_BSTR;
  old_value.bstrVal = AllocBstr(name_.c_str());
  name_ = name;
  if (provider_ != nullptr && hwnd_ != nullptr) {
    SetWindowTextW(hwnd_, name_.c_str());
  }
  // Raising can re-enter (UIA queries the provider, STA pumps); only do it
  // for a shown peer with listeners, and keep the provider alive across it.
  if (provider_ != nullptr && hwnd_ != nullptr && IsWindowVisible(hwnd_) &&
      UiaClientsAreListening()) {
    SettingsUiaProvider* provider = provider_;
    provider->AddRef();
    new_value.vt = VT_BSTR;
    new_value.bstrVal = AllocBstr(name_.c_str());
    UiaRaiseAutomationPropertyChangedEvent(provider, UIA_NamePropertyId,
                                           old_value, new_value);
    provider->Release();
  }
  VariantClear(&old_value);
  VariantClear(&new_value);
}

void SettingsUiaPeer::CancelPendingHide() {
  if (hide_pending_ && hwnd_ != nullptr) {
    KillTimer(hwnd_, kHideTimerId);
  }
  hide_pending_ = false;
}

bool SettingsUiaPeer::PostActivate(std::function<void()> cancelled) {
  // Invoke/Toggle arrive inside a UIA COM call on the UI thread; the callback
  // shows/hides peers and calls into Dart, so run it after the call returns.
  if (hwnd_ != nullptr) {
    activations_.push_back({on_activate_, std::move(cancelled)});
    if (PostMessageW(hwnd_, kActivateMessage, 0, 0)) return true;
    cancelled = std::move(activations_.back().cancelled);
    activations_.pop_back();
  }
  if (cancelled) cancelled();
  return false;
}

void SettingsUiaPeer::Activate() {
  if (activating_) {
    ++deferred_activations_;
    return;
  }
  activating_ = true;
  // Keep the Invoke's action even if SetVisible replaced it before delivery.
  // One action per posted message preserves ordering with queued keyboard input.
  if (!activations_.empty()) {
    auto action = std::move(activations_.front());
    activations_.pop_front();
    if (action.run) {
      action.run();
    } else if (action.cancelled) {
      action.cancelled();
    }
  }
  activating_ = false;
  while (deferred_activations_ != 0) {
    --deferred_activations_;
    if (!PostMessageW(hwnd_, kActivateMessage, 0, 0)) {
      CancelActivations();
    }
  }
}

void SettingsUiaPeer::CancelActivations() {
  deferred_activations_ = 0;
  while (!activations_.empty()) {
    auto cancelled = std::move(activations_.front().cancelled);
    activations_.pop_front();
    if (cancelled) cancelled();
  }
}

void SettingsUiaPeer::Destroy() {
  CancelPendingHide();
  on_activate_ = nullptr;
  CancelActivations();
  if (hwnd_ != nullptr) {
    // WM_DESTROY detaches + Releases the provider (UIA may still hold refs).
    HWND doomed = hwnd_;
    hwnd_ = nullptr;
    DestroyWindow(doomed);
    return;
  }
  if (provider_ != nullptr) {
    SettingsUiaProvider* provider = provider_;
    provider_ = nullptr;
    provider->Detach();
    UiaDisconnectProvider(provider);
    provider->Release();
  }
}

LRESULT CALLBACK SettingsUiaPeer::WndProc(HWND hwnd, UINT message,
                                          WPARAM wparam, LPARAM lparam) {
  SettingsUiaPeer* self = nullptr;
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    self = static_cast<SettingsUiaPeer*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  } else {
    self = reinterpret_cast<SettingsUiaPeer*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  }

  if (message == WM_GETOBJECT) {
    const DWORD obj_id = static_cast<DWORD>(static_cast<DWORD_PTR>(lparam));
    if (obj_id == static_cast<DWORD>(UiaRootObjectId) && self != nullptr &&
        self->provider_ != nullptr) {
      return UiaReturnRawElementProvider(hwnd, wparam, lparam, self->provider_);
    }
  }

  if (message == WM_TIMER && wparam == kHideTimerId) {
    KillTimer(hwnd, kHideTimerId);
    if (self != nullptr && self->hwnd_ == hwnd && self->hide_pending_) {
      self->hide_pending_ = false;
      ShowWindow(hwnd, SW_HIDE);
    }
    return 0;
  }

  // M97 (Ally #129 RA3): a peer is a 1x1 automation handle, never a
  // keyboard target. If a UIA client or the system moves Win32 focus onto
  // it, hand focus back to the Flutter view (its sibling under the same
  // top-level window), so typed keys keep reaching HomeDeck's focused
  // control. A click never activates it either.
  if (message == WM_MOUSEACTIVATE) {
    return MA_NOACTIVATE;
  }
  if (message == WM_SETFOCUS) {
    HWND parent = GetParent(hwnd);
    HWND target = parent != nullptr
                      ? FindWindowExW(parent, nullptr, L"FLUTTERVIEW", nullptr)
                      : nullptr;
    if (target == nullptr) {
      HWND previous = reinterpret_cast<HWND>(wparam);
      if (previous != nullptr && previous != hwnd && IsWindow(previous)) {
        target = previous;
      }
    }
    if (target != nullptr) {
      SetFocus(target);
    }
    return 0;
  }

  if (message == kActivateMessage) {
    if (self != nullptr && self->hwnd_ == hwnd) {
      self->Activate();
    }
    return 0;
  }

  if (message == WM_DESTROY && self != nullptr) {
    self->CancelActivations();
    UiaReturnRawElementProvider(hwnd, 0, 0, nullptr);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    if (self->hwnd_ == hwnd) {
      self->hwnd_ = nullptr;
    }
    if (self->provider_ != nullptr) {
      // Detach first so any call UIA still routes to this provider is a
      // no-op, then tell UIA core to drop the client references it holds.
      SettingsUiaProvider* provider = self->provider_;
      self->provider_ = nullptr;
      provider->Detach();
      UiaDisconnectProvider(provider);
      provider->Release();
    }
  }

  return DefWindowProcW(hwnd, message, wparam, lparam);
}

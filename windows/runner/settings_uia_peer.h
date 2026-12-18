#ifndef RUNNER_SETTINGS_UIA_PEER_H_
#define RUNNER_SETTINGS_UIA_PEER_H_

#include <windows.h>

#include <functional>
#include <deque>
#include <optional>
#include <string>
#include <utility>

class SettingsUiaProvider;

// M62: Flutter Semantics.identifier never reaches System.Windows.Automation
// AutomationId on stock Flutter Windows (see empty_rescan_uia_peer.h), so
// Settings was unreachable from the Ally harness. This 1x1 child HWND hosts a
// server-side UIA provider with a fixed AutomationId:
//   kButton → Button + InvokePattern (e.g. `settings-open`).
//   kToggle → CheckBox + TogglePattern (+ InvokePattern) (e.g.
//             `settings-autostart`); ToggleState mirrors SetToggleState.
//   kText   → Text, no patterns; Name is a status line (M64
//             `library-folder-page`).
// |on_activate| runs on the UI thread from a message posted by Invoke /
// Toggle, never inside the UIA call. Unlike the empty-rescan peer it never
// drains the Flutter task runner. Hiding keeps the HWND (SW_HIDE drops it
// from the UIA tree); it is destroyed only with the peer.
class SettingsUiaPeer {
 public:
  enum class Kind { kButton, kToggle, kText };

  SettingsUiaPeer(Kind kind, const wchar_t* class_name,
                  const wchar_t* automation_id, const wchar_t* name, int x);
  ~SettingsUiaPeer();

  SettingsUiaPeer(const SettingsUiaPeer&) = delete;
  SettingsUiaPeer& operator=(const SettingsUiaPeer&) = delete;

  // |hide_delay_ms| > 0 hides later (a show before then cancels it), so a
  // peer swap overlaps: UIA walks HWND children client-side, and a walk
  // racing a same-instant show/hide pair could otherwise see neither.
  void SetVisible(HWND parent, bool visible,
                  std::function<void()> on_activate, UINT hide_delay_ms = 0);

  bool IsVisible() const { return hwnd_ != nullptr && IsWindowVisible(hwnd_); }

  // kToggle only: update ToggleState (raises a property-changed event).
  void SetToggleState(bool on);

  // Replace the UIA Name (raises a property-changed event when shown).
  void SetName(const std::wstring& name);

  // Install before exposing the peer; the reader must be thread-safe/nonblocking.
  void SetNameReader(std::function<std::wstring()> reader) { name_reader_ = std::move(reader); }

  bool toggle_on() const { return toggle_on_; }

  // Runs synchronously inside Invoke, before the posted |on_activate|. Only
  // for flipping native state that a key arriving right after Invoke must
  // see (low-level hook callbacks run ahead of posted messages); it must not
  // block, touch windows, or call Dart.
  void SetOnInvokeNow(std::function<void()> callback) {
    on_invoke_now_ = std::move(callback);
  }
  // Balance a synchronous hint if its queued activation cannot be delivered.
  void SetOnInvokeCancelled(std::function<void()> callback) {
    on_invoke_cancelled_ = std::move(callback);
  }

 private:
  friend class SettingsUiaProvider;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  ATOM RegisterClassIfNeeded();
  struct Request {
    HWND parent;
    bool visible;
    std::function<void()> on_activate;
    UINT hide_delay_ms;
  };

  void ApplyVisible(HWND parent, bool visible,
                    std::function<void()> on_activate, UINT hide_delay_ms);
  void Destroy();
  void CancelPendingHide();
  bool PostActivate(std::function<void()> cancelled = nullptr);
  void Activate();
  void CancelActivations();

  const Kind kind_;
  const wchar_t* const class_name_;
  const wchar_t* const automation_id_;
  std::wstring name_;
  std::function<std::wstring()> name_reader_;
  const int x_;
  ATOM atom_ = 0;
  HWND hwnd_ = nullptr;
  SettingsUiaProvider* provider_ = nullptr;
  std::function<void()> on_activate_;
  std::function<void()> on_invoke_now_;
  std::function<void()> on_invoke_cancelled_;
  struct Activation {
    std::function<void()> run;
    std::function<void()> cancelled;
  };
  std::deque<Activation> activations_;
  bool toggle_on_ = false;
  bool activating_ = false;
  unsigned int deferred_activations_ = 0;
  bool hide_pending_ = false;
  bool in_set_visible_ = false;
  std::optional<Request> deferred_;
};

#endif  // RUNNER_SETTINGS_UIA_PEER_H_

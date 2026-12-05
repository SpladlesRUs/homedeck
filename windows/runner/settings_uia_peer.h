#ifndef RUNNER_SETTINGS_UIA_PEER_H_
#define RUNNER_SETTINGS_UIA_PEER_H_

#include <windows.h>

#include <functional>

class SettingsUiaProvider;

// M62: Flutter Semantics.identifier never reaches System.Windows.Automation
// AutomationId on stock Flutter Windows (see empty_rescan_uia_peer.h), so
// Settings was unreachable from the Ally harness. This 1x1 child HWND hosts a
// server-side UIA provider with a fixed AutomationId:
//   kButton → Button + InvokePattern (e.g. `settings-open`).
//   kToggle → CheckBox + TogglePattern (+ InvokePattern) (e.g.
//             `settings-autostart`); ToggleState mirrors SetToggleState.
// |on_activate| runs on the UI thread on Invoke / Toggle. Unlike the
// empty-rescan peer it never drains the Flutter task runner.
class SettingsUiaPeer {
 public:
  enum class Kind { kButton, kToggle };

  SettingsUiaPeer(Kind kind, const wchar_t* class_name,
                  const wchar_t* automation_id, const wchar_t* name, int x);
  ~SettingsUiaPeer();

  SettingsUiaPeer(const SettingsUiaPeer&) = delete;
  SettingsUiaPeer& operator=(const SettingsUiaPeer&) = delete;

  void SetVisible(HWND parent, bool visible,
                  std::function<void()> on_activate);

  bool IsVisible() const { return hwnd_ != nullptr && IsWindowVisible(hwnd_); }

  // kToggle only: update ToggleState (raises a property-changed event).
  void SetToggleState(bool on);

  bool toggle_on() const { return toggle_on_; }

 private:
  friend class SettingsUiaProvider;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  ATOM RegisterClassIfNeeded();
  void Destroy();
  void Activate();

  const Kind kind_;
  const wchar_t* const class_name_;
  const wchar_t* const automation_id_;
  const wchar_t* const name_;
  const int x_;
  ATOM atom_ = 0;
  HWND hwnd_ = nullptr;
  SettingsUiaProvider* provider_ = nullptr;
  std::function<void()> on_activate_;
  bool toggle_on_ = false;
};

#endif  // RUNNER_SETTINGS_UIA_PEER_H_

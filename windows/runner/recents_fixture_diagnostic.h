#ifndef RECENTS_FIXTURE_DIAGNOSTIC_H_
#define RECENTS_FIXTURE_DIAGNOSTIC_H_
#include <algorithm>
#include <string>
namespace recents_diagnostic {
inline bool Allowed(bool windows, const std::string& github, const std::string& ci,
                    const std::string& fixture, std::string epic, std::string menu) {
  auto suffix = [](std::string value, const std::string& end) {
    std::replace(value.begin(), value.end(), '\\', '/');
    std::transform(value.begin(), value.end(), value.begin(),
                   [](char c) {
                     return c >= 'A' && c <= 'Z'
                         ? static_cast<char>(c + ('a' - 'A')) : c;
                   });
    return value.size() >= end.size() &&
        value.compare(value.size() - end.size(), end.size(), end) == 0;
  };
  return windows && github == "true" && ci == "true" && fixture == "1" &&
      suffix(epic, "/homedeck-m67-recents/epic") &&
      suffix(menu, "/homedeck-m67-recents/startmenu");
}
enum class Event { open, navigation_sent, navigation_ack, confirm, returned };
inline const char* Name(Event e) {
  switch (e) {
    case Event::open: return "open";
    case Event::navigation_sent: return "navigation_sent";
    case Event::navigation_ack: return "navigation_ack";
    case Event::confirm: return "confirm";
    case Event::returned: return "returned";
  }
  return "unknown";
}
class Snapshot {
 public:
  explicit Snapshot(bool enabled) : enabled_(enabled) {}
  bool active() const { return enabled_ && active_ && used_ < 8; }
  void Open() { if (episode_ >= 4) { Close(); return; } if (enabled_) { ++episode_; used_ = 0; active_ = true; } }
  void NoteReturn() { if (enabled_) returns_ = std::min(returns_ + 1, 30u); }
  void Close() { active_ = false; }
  std::string Record(Event event, bool foreground, unsigned pending) {
    if (!enabled_ || !active_ || used_ >= 8) return {};
    ++used_;
    return "recents_diag producer=native episode=" + std::to_string(episode_) +
        " seq=" + std::to_string(++seq_) + " returns=" + std::to_string(returns_) + " event=" + Name(event) +
        " foreground=" + (foreground ? "1" : "0") +
        " pending=" + std::to_string(std::min(pending, 30u)) +
        " capped=" + (used_ == 8 ? "1" : "0");
  }
 private:
  bool enabled_, active_ = false;
  unsigned episode_ = 0, used_ = 0, seq_ = 0, returns_ = 0;
};
}
#endif

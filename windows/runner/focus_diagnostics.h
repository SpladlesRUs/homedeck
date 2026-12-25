#ifndef HOMEDECK_FOCUS_DIAGNOSTICS_H_
#define HOMEDECK_FOCUS_DIAGNOSTICS_H_
#include <cstdint>
#include <string>
namespace focus_diagnostics {
inline bool AllowedKey(uint64_t key) {
 return key==0 || key==9 || key==13 || key==16 || key==160 || key==161 || (key>=37 && key<=40);
}
inline bool AllowedSource(const std::string& s) {
 return s=="callback_home" || s=="semantics" || s=="traversal" || s=="ready" || s=="frame" || s=="hardware" || s=="nudge" || s=="focus_id" ||
 s=="passive_np" || s=="passive_game" || s=="accessibility_game" || s=="tap_np" ||
 s=="tap_game" || s=="power_heal" || s=="layout_heal" || s=="dock_request" ||
 s=="confirm_dispatch" || s=="confirm_complete" || s=="confirm_entry" ||
 s=="confirm_guard" || s=="confirm_action";
}
class Budget {
 public:
  bool Take(bool enabled,bool foreground) {
   if (!enabled || !foreground || count_>=2048) return false;
   ++count_; return true;
  }
  uint64_t count() const {return count_;}
 private: uint64_t count_=0;
};
}  // namespace focus_diagnostics
#endif

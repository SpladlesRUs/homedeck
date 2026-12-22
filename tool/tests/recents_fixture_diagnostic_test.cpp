#include "../../windows/runner/recents_fixture_diagnostic.h"
#include <cassert>

int main() {
  using namespace recents_diagnostic;
  auto allowed = [](bool windows, const std::string& github,
                    const std::string& ci, const std::string& fixture,
                    const std::string& epic, const std::string& menu) {
    return Allowed(windows, github, ci, fixture, epic, menu);
  };
  const std::string epic = "C:\\Temp\\homedeck-m67-recents\\epic";
  const std::string menu = "C:\\Temp\\homedeck-m67-recents\\startmenu";
  assert(allowed(true, "true", "true", "1", epic, menu));
  assert(allowed(true, "true", "true", "1",
      "C:/TEMP/HOMEDECK-M67-RECENTS/EPIC",
      "C:/TEMP/HOMEDECK-M67-RECENTS/STARTMENU"));
  assert(!allowed(false, "true", "true", "1", epic, menu));
  assert(!allowed(true, "", "true", "1", epic, menu));
  assert(!allowed(true, "true", "", "1", epic, menu));
  assert(!allowed(true, "true", "true", "", epic, menu));
  assert(!allowed(true, "true", "true", "1", "", menu));
  assert(!allowed(true, "true", "true", "1", epic, ""));
  assert(!allowed(true, "TRUE", "true", "1", epic, menu));
  for (const auto& bad : {epic + "/", epic + "-other", std::string("/live/epic")}) {
    assert(!allowed(true, "true", "true", "1", bad, menu));
  }
  for (const auto& bad : {menu + "/", menu + "-other", std::string("/live/startmenu")}) {
    assert(!allowed(true, "true", "true", "1", epic, bad));
  }
  Snapshot off(false); off.Open();
  assert(off.Record(Event::confirm, true, 0).empty());
  Snapshot on(true); on.NoteReturn(); on.Open();
  assert(on.Record(Event::open, true, 99).find("returns=1") != std::string::npos);
  for (unsigned i = 1; i < 8; ++i) {
    assert(!on.Record(Event::navigation_ack, false, 99).empty());
  }
  assert(on.Record(Event::confirm, true, 0).empty());
  on.Close(); assert(!on.active());
}

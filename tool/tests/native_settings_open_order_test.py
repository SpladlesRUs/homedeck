"""Actual Settings-open handler with reentrant native-peer publication; fake transport only."""
from pathlib import Path
import argparse
import subprocess
import tempfile
parser=argparse.ArgumentParser()
parser.add_argument('--late-open',action='store_true',help='expected failing negative control')
args=parser.parse_args()
root=Path(__file__).resolve().parents[2]
text=(root/'windows/runner/homedeck_win32.cpp').read_text()
start=text.index('void HomedeckWin32::HandleSettingsOpenInvoke()')
opening=text.index('{',start);depth=1;end=opening+1
while depth:
    depth+=(text[end]=='{')-(text[end]=='}');end+=1
method=text[start:end]
block='  if (channel_ != nullptr) {\n    channel_->InvokeMethod("openSettings", nullptr);\n  }'
assert block in method
if args.late_open:
    method=method.replace(block,'')[:-1] + block + '\n}'
fixture=r'''
#include <functional>
#include <memory>
#include <string>
#include <vector>
#include <iostream>
using HWND=void*;
namespace recents_diagnostic { enum class Event { open }; }
struct DiagSnapshot { void Open(){} };
DiagSnapshot& RecentsDiagnostic(){static DiagSnapshot s;return s;}
void RecordRecentsDiagnostic(recents_diagnostic::Event, HWND, unsigned) {}
struct Window {HWND GetHandle(){return this;}};
struct Channel {std::vector<std::string> sent;void InvokeMethod(const char* name,std::nullptr_t){sent.push_back(name);}};
struct Peer {
 std::function<void()> reenter;
 void SetVisible(HWND,bool,std::function<void()>) {if(reenter)reenter();}
};
struct HomedeckWin32 {
 Window window;Window* window_=&window;unsigned peer_navigation_pending_=0;std::unique_ptr<Channel> channel_=std::make_unique<Channel>();
 Peer autostart_peer_,clear_recents_peer_;
 void HandleAutostartToggle(){} void NotifyRecentsPeer(const char*){}
 void HandleSettingsOpenInvoke();
};
'''
main=r'''
int main(){
 for(int target=0;target<3;target++) {
  HomedeckWin32 app;
  auto immediate=[&]{app.channel_->InvokeMethod("nudge-down",nullptr);app.channel_->InvokeMethod("confirm",nullptr);};
  if(target==1)app.autostart_peer_.reenter=immediate;
  if(target==2)app.clear_recents_peer_.reenter=immediate;
  app.HandleSettingsOpenInvoke();
  if(app.channel_->sent.empty() || app.channel_->sent.front()!="openSettings") {
   std::cerr<<"FAIL reentrant Down/Enter reached Dart before Settings open\n";return 1;
  }
 }
 std::cout<<"PASS Settings opens before reentrant native-peer Down/Enter (no file I/O or launch)\n";
}
'''
with tempfile.TemporaryDirectory(prefix='hd_settings_order_') as temp:
    path=Path(temp);(path/'test.cpp').write_text(fixture+method+main)
    subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Werror',str(path/'test.cpp'),'-o',str(path/'test')],check=True)
    subprocess.run([str(path/'test')],check=True)

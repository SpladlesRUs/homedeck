"""Actual Register outer ordering; injected reentry at native peer creation."""
from pathlib import Path
import subprocess
import tempfile
import argparse
parser=argparse.ArgumentParser();parser.add_argument('--source-root',type=Path,default=Path(__file__).resolve().parents[2]);args=parser.parse_args()
text=(args.source_root/'windows/runner/homedeck_win32.cpp').read_text()
method=text[text.index('void HomedeckWin32::Register('):text.index('\nvoid HomedeckWin32::InstallHook()')]
start=method.index('  channel_->SetMethodCallHandler(');end=method.index('\n  InstallHook();',start)
# Only erase the unrelated 1,200-line method dispatcher; preserve registration,
# handler installation, peer publication and all outer statement ordering.
method=method[:start]+'  channel_->SetMethodCallHandler([](){});'+method[end:]
cpp=r'''
#include <memory>
#include <string>
#include <vector>
#include <iostream>
namespace flutter {
struct EncodableValue{};
struct BinaryMessenger {bool installed=false,initial_sent=false;int settings=0;
 void Reenter(){if(!initial_sent){initial_sent=true;if(installed)++settings;}}
};
struct StandardMethodCodec{static StandardMethodCodec& GetInstance(){static StandardMethodCodec c;return c;}};
template<class T> struct MethodChannel {
 BinaryMessenger* m;MethodChannel(BinaryMessenger* p,const char*,StandardMethodCodec*):m(p){}
 template<class F>void SetMethodCallHandler(F){m->installed=true;}
};
}
using HWND=void*;
struct Win32Window{HWND GetHandle(){return this;}};
std::wstring NativeTraceStatus(){return L"synthetic";}
std::vector<std::string> GetCommandLineArguments(){return {};}
constexpr const char* kAutostartFlag="--autostart";constexpr const char* kChannel="synthetic";
struct Peer {flutter::BinaryMessenger* m=nullptr;
 template<class F>void SetNameReader(F){}
 void SetVisible(HWND,bool,std::nullptr_t){m->Reenter();}
};
struct HomedeckWin32 {
 static HomedeckWin32* instance_;Win32Window* window_=nullptr;bool autostart_launch_=false;
 Peer trace_state_peer_;std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
 void Register(flutter::BinaryMessenger*,Win32Window*);
 void InstallHook(){}void RegisterPowerNotifications(){}
};
HomedeckWin32* HomedeckWin32::instance_=nullptr;
__METHOD__
int main(){
 flutter::BinaryMessenger messenger;Win32Window window;HomedeckWin32 native;
 native.trace_state_peer_.m=&messenger;native.Register(&messenger,&window);
 if(messenger.settings!=1){std::cerr<<"FAIL initial Settings peer update lost during Register reentry\n";return 1;}
 std::cout<<"PASS actual Register installs method handler before native peer publication can reenter (fake Flutter/Win32)\n";
}
'''.replace('__METHOD__',method)
with tempfile.TemporaryDirectory(prefix='hd-register-order-') as tmp:
 path=Path(tmp);(path/'test.cpp').write_text(cpp)
 subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Werror',str(path/'test.cpp'),'-o',str(path/'test')],check=True)
 subprocess.run([str(path/'test')],check=True)

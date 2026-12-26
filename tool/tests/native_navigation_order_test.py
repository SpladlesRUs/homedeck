# Actual-method contract: no Win32 calls, engine, executable or real game launch.
# Run on Orca Mac: python3 tool/tests/native_navigation_order_test.py
# Optional --source-root replays these assertions against another saved source.
from pathlib import Path
import argparse, subprocess, tempfile
parser=argparse.ArgumentParser()
parser.add_argument('--source-root',type=Path,default=Path(__file__).resolve().parents[2])
parser.add_argument('--negative-control',choices=['no-barrier','early-ack','settings-open-unrouted','mirror-ends-opening'])
args=parser.parse_args()
source=(args.source_root/'windows/runner/homedeck_win32.cpp').read_text()
if args.negative_control=='no-barrier':
 source=source.replace('dismiss_pending_ != 0 || peer_navigation_pending_ != 0','false')
if args.negative_control=='settings-open-unrouted':
 source=source.replace('remove_armed_ || settings_opening || settings_open_)','remove_armed_ || settings_opening)')
if args.negative_control=='mirror-ends-opening':
 source=source.replace('  focused_cwd_optional_ = !path.empty() && cwd_optional;\n','  focused_cwd_optional_ = !path.empty() && cwd_optional;\n  if (path.empty()) settings_opening_ = false;\n')
if args.negative_control=='early-ack':
 source=source.replace('AppendScanTrace(std::string("focus_navigation sent method=")', 'EndPeerNavigation();\n  AppendScanTrace(std::string("focus_navigation sent method=")')
peer_source=(args.source_root/'windows/runner/settings_uia_peer.cpp').read_text()
def function(text,marker):
 start=text.index(marker); b=text.index('{',start); depth=1; i=b+1
 while depth:
  depth+=(text[i]=='{')-(text[i]=='}');i+=1
 return text[start:i]
prefix = r'''
#include <cassert>
#include <functional>
#include <memory>
#include <string>
#include <vector>
#include <iostream>
#include <deque>
#include <utility>
using HWND=void*; using DWORD=unsigned long; using WPARAM=unsigned long;
const int VK_LEFT=37,VK_UP=38,VK_RIGHT=39,VK_DOWN=40,VK_PRIOR=33,VK_NEXT=34,VK_ESCAPE=27,WM_HOMEDECK_NUDGE=5;
unsigned long long GetTickCount64(){return 10000;}
bool LayoutTimingEnabled(){return false;}
unsigned long GetTickCount(){return 10000;}
const int WM_HOMEDECK_CONFIRM=1, WM_HOMEDECK_DISMISS=2, WM_HOMEDECK_LAUNCH_FOCUSED=3;
const unsigned long kSettingsOpeningMs=1000;
std::vector<int> queue;
std::vector<HWND> handles;
std::vector<std::string> traces;
bool post_ok=true;
const int kActivateMessage=4;
int PostMessageW(HWND h,int msg,int,int){if(!post_ok)return 0;queue.push_back(msg);handles.push_back(h);return 1;}
void AppendScanTrace(const std::string& s){traces.push_back(s);}
void OutputDebugStringW(const wchar_t*){}
std::string Utf8FromUtf16(const wchar_t* p){std::wstring w(p); return std::string(w.begin(),w.end());}
namespace recents_diagnostic { enum class Event { open, navigation_sent, navigation_ack, confirm, returned }; }
void RecordRecentsDiagnostic(recents_diagnostic::Event, HWND, unsigned) {}
namespace flutter {
struct EncodableValue{explicit EncodableValue(const std::string&){};};
template<typename T> struct MethodResultFunctions {
 std::function<void(const T*)> success;
 std::function<void(const std::string&,const std::string&,const T*)> error;
 std::function<void()> missing;
 MethodResultFunctions(decltype(success) a,decltype(error) b,decltype(missing) c):success(a),error(b),missing(c){}
};
}
struct Channel {
 std::vector<std::string> invocations;
 std::vector<std::unique_ptr<flutter::MethodResultFunctions<flutter::EncodableValue>>> results;
 void InvokeMethod(const char* name,std::unique_ptr<flutter::EncodableValue>){invocations.push_back(name);}
 void InvokeMethod(const char* name,std::nullptr_t){invocations.push_back(name);}
 void InvokeMethod(const char* name,std::unique_ptr<flutter::EncodableValue>,std::unique_ptr<flutter::MethodResultFunctions<flutter::EncodableValue>> r){invocations.push_back(name);results.push_back(std::move(r));}
};
struct Window {HWND GetHandle(){return this;}};

struct SettingsUiaProvider;
void DestroyWindow(HWND){}
void UiaDisconnectProvider(SettingsUiaProvider*){}
struct SettingsUiaPeer {
 HWND hwnd_=this; bool activating_=false; unsigned deferred_activations_=0;
 std::function<void()> on_activate_,on_invoke_now_,on_invoke_cancelled_;
 struct Activation {std::function<void()> run,cancelled;}; std::deque<Activation> activations_;
 void SetOnInvokeNow(std::function<void()> f){on_invoke_now_=std::move(f);}
 void SetOnInvokeCancelled(std::function<void()> f){on_invoke_cancelled_=std::move(f);}
 void SetVisible(HWND,bool,std::function<void()> f){on_activate_=std::move(f);}
 void SetName(const std::wstring&){}
 bool PostActivate(std::function<void()> cancelled=nullptr);
 void Activate(); void Destroy(); void CancelActivations(); void CancelPendingHide(){}
 SettingsUiaProvider* provider_=nullptr;
};
const int UIA_E_ELEMENTNOTAVAILABLE=-1,S_OK=0;
struct SettingsUiaProvider {
 SettingsUiaPeer* peer_; HWND hwnd_;
 explicit SettingsUiaProvider(SettingsUiaPeer* p):peer_(p),hwnd_(p){}
 int Invoke(); void Detach(){} void Release(){}
};

struct HomedeckWin32 {
 Window window; Window* window_=&window; Channel channel; Channel* channel_=&channel;
 unsigned int dismiss_pending_=0,peer_navigation_pending_=0;
 SettingsUiaPeer library_open_peer_,folder_open_peer_,folder_prev_peer_,folder_next_peer_,folder_back_peer_,folder_page_peer_;
 bool picking_file_=false,remove_armed_=false, settings_opening_=false, media_opening_=false,
 game_detail_open_=false,media_open_=false,game_settings_open_=false,home_edit_open_=false,
 home_edit_opening_=false,search_open_=false,collection_overlay_=false,collection_opening_=false,
 collection_home_focus_=false,collection_reordering_=false,recents_open_=false,achievements_open_=false,tile_menu_open_=false,settings_open_=false;
 unsigned long settings_opening_tick_=0,media_opening_tick_=0,home_edit_opening_tick_=0,collection_opening_tick_=0;
 std::wstring focused_path_=L"04",focused_args_,focused_cwd_,posted_launch_path_,posted_launch_args_,posted_launch_cwd_;
 bool focused_maximized_=false,focused_cwd_optional_=false,posted_launch_maximized_=false,posted_launch_cwd_optional_=false;
 int directLaunch=0, requests=0;
 bool LaunchFocused(){if(focused_path_.empty())return false;directLaunch++;return true;}
 void RequestDartLaunch(){requests++;}
 static HomedeckWin32* instance_; bool ModifierHeld(){return false;}
 struct Info{unsigned long vkCode;}; bool Arrow(unsigned long);
 unsigned long long layout_nudge_tick_=0; void HandleNudgeKey(WPARAM);
 bool HandleEnter(bool); void HandleDismissKey(); void HandleConfirmKey(); void NotifyLibraryPeer(const char*,bool prearmed=false);
 void BeginPeerNavigation(); void EndPeerNavigation();
 void NotifyNavigationPeer(const char*,const char*,bool prearmed=false);
 void SetLibraryPeers(bool,const std::wstring&,const std::wstring&);
 bool Escape();
 void SetFocusedLaunch(const std::wstring& path,const std::wstring& args,const std::wstring& cwd=L"",bool maximized=false,bool cwd_optional=false);
 void NoteSettingsOpen(bool);
};

HomedeckWin32* HomedeckWin32::instance_=nullptr;
'''
tests = r'''
int main(){
 // Actual bare-arrow hook block and delivery methods: no Dart in between.
 { HomedeckWin32 h;queue.clear();h.Arrow(VK_DOWN);h.HandleEnter(true);
   std::cerr<<"ARROW_PENDING route="<<queue.back()<<" snapshot="<<Utf8FromUtf16(h.posted_launch_path_.c_str())<<"\n";
   assert((queue==std::vector<int>{WM_HOMEDECK_NUDGE,WM_HOMEDECK_CONFIRM}));
   assert(h.posted_launch_path_.empty());h.HandleNudgeKey(VK_DOWN);
   assert(h.peer_navigation_pending_==1 && h.channel.invocations[0]=="nudge");
   h.focused_path_=L"07";h.channel.results[0]->success(nullptr);
   assert(h.peer_navigation_pending_==0);h.HandleConfirmKey();
   assert(h.channel.invocations[1]=="confirmFocused");
   queue.clear();h.HandleEnter(true);assert(h.posted_launch_path_==L"07");
 }
 // Repeated arrows and a boundary no-op retain each intent and balance ACKs.
 for(int count: {1,3}) {
  HomedeckWin32 h;queue.clear();for(int n=0;n<count;n++)h.Arrow(VK_UP);
  h.HandleEnter(true);assert(h.peer_navigation_pending_==(unsigned)count);
  for(int n=0;n<count;n++)h.HandleNudgeKey(VK_UP);
  assert(h.channel.invocations.size()==(unsigned)count);
  for(int n=count-1;n>=0;n--)h.channel.results[n]->success(nullptr);
  assert(h.peer_navigation_pending_==0);h.HandleConfirmKey();
  assert(h.channel.invocations.size()==(unsigned)count+1); // one intentional Enter
 }
 {HomedeckWin32 h;h.Arrow(VK_DOWN);h.picking_file_=true;h.HandleNudgeKey(VK_DOWN);assert(h.peer_navigation_pending_==0);}
 {HomedeckWin32 h;h.Arrow(VK_DOWN);h.channel_=nullptr;h.HandleNudgeKey(VK_DOWN);assert(h.peer_navigation_pending_==0);}
 {HomedeckWin32 h;post_ok=false;h.Arrow(VK_DOWN);post_ok=true;assert(h.peer_navigation_pending_==0);}

 // Actual HandleEnter consumes the key and posts one CONFIRM behind DISMISS.
 { HomedeckWin32 h; queue.clear(); traces.clear();h.Escape();assert(h.focused_path_.empty());assert(h.HandleEnter(true));
   assert((queue==std::vector<int>{2,1}));assert(traces.back().find("route=confirm dismiss_pending=1")!=std::string::npos); assert(h.posted_launch_path_.empty());assert(h.directLaunch==0);
   h.HandleDismissKey();assert(h.dismiss_pending_==1); h.focused_path_=L"01";
   queue.clear();assert(h.HandleEnter(true));assert((queue==std::vector<int>{1}));
   h.channel.results[0]->success(nullptr);assert(h.dismiss_pending_==0);
   queue.clear();assert(h.HandleEnter(true));assert((queue==std::vector<int>{3}));assert(h.posted_launch_path_==L"01"); }
 // Two Escape events require two results; out-of-order results do not enable mirror early.
 { HomedeckWin32 h;h.Escape();h.Escape();h.HandleDismissKey();h.HandleDismissKey();assert(h.dismiss_pending_==2);
   h.channel.results[1]->success(nullptr);assert(h.dismiss_pending_==1);
   queue.clear();h.focused_path_=L"01";h.HandleEnter(true);h.HandleEnter(true);assert((queue==std::vector<int>{1,1}));
   h.channel.results[0]->success(nullptr);assert(h.dismiss_pending_==0); }
 // A missing acknowledgement never times out into a cached native launch.
 { HomedeckWin32 h;h.Escape();h.HandleDismissKey();h.focused_path_=L"01";queue.clear();
   for(int n=0;n<100;n++)assert(h.HandleEnter(true));
   assert(h.dismiss_pending_==1 && queue.size()==100 && h.directLaunch==0 && h.posted_launch_path_.empty()); }
 // Error/not-implemented complete exactly one outstanding dismissal each.
 { HomedeckWin32 h;h.Escape();h.Escape();h.HandleDismissKey();h.HandleDismissKey();
   h.channel.results[0]->error("error","",nullptr);assert(h.dismiss_pending_==1);
   h.channel.results[1]->missing();assert(h.dismiss_pending_==0); }
 // Channel/picker early exits cannot leave a pending count behind.
 { HomedeckWin32 h;h.Escape();h.channel_=nullptr;h.HandleDismissKey();assert(h.dismiss_pending_==0); }
 { HomedeckWin32 h;h.Escape();h.picking_file_=true;h.HandleDismissKey();assert(h.dismiss_pending_==0); }
 // Existing overlay routing remains confirm-only once acknowledgements complete.
 { HomedeckWin32 h;h.search_open_=true;queue.clear();assert(h.HandleEnter(true));assert((queue==std::vector<int>{1}));assert(h.directLaunch==0); }
 // HandleConfirmKey invokes Dart once; while picker/channel unavailable it does not.
 { HomedeckWin32 h;h.HandleConfirmKey();assert((h.channel.invocations==std::vector<std::string>{"confirmFocused"}));h.picking_file_=true;h.HandleConfirmKey();assert(h.channel.invocations.size()==1); }
 
 // UIA Invoke -> posted activation -> Dart state acknowledgement: no poll.
 // All five Library navigation peers must be armed before NotifyLibraryPeer.
 for(int which=0;which<5;which++){
   HomedeckWin32 h;h.SetLibraryPeers(false,L"Native",L"Native page1 focused04");
   SettingsUiaPeer* peers[]={&h.folder_back_peer_,&h.folder_next_peer_,&h.folder_prev_peer_,&h.folder_open_peer_,&h.library_open_peer_};
   auto* p=peers[which];SettingsUiaProvider provider(p);queue.clear();handles.clear();
   assert(provider.Invoke()==S_OK);
   h.HandleEnter(true); // Deliberately no activation, Dart or ACK in between.
   assert((queue==std::vector<int>{kActivateMessage,WM_HOMEDECK_CONFIRM}));
   assert(h.posted_launch_path_.empty() && h.directLaunch==0);
   assert(h.peer_navigation_pending_==1);
   // Hiding/replacing the peer must not lose its already accepted action.
   p->on_activate_=nullptr;p->Activate();
   assert(h.channel.invocations.size()==1 && h.channel.invocations[0]=="libraryPeer");
   h.HandleConfirmKey();
   assert(h.channel.invocations[1]=="confirmFocused");
   h.focused_path_=L"01";queue.clear();traces.clear();h.HandleEnter(true);
   assert(queue==std::vector<int>{WM_HOMEDECK_CONFIRM}); // mirror not trusted before ACK
   assert(traces.back().find("peer_pending=1")!=std::string::npos);
   h.channel.results[0]->success(nullptr);assert(h.peer_navigation_pending_==0);
   queue.clear();h.HandleEnter(true);
   assert(queue==std::vector<int>{WM_HOMEDECK_LAUNCH_FOCUSED});
   assert(h.posted_launch_path_==L"01"); // exactly the fresh intended target
 }
 // Missing channel, method errors and cancellation cannot leak armed tickets.
 {HomedeckWin32 h;h.channel_=nullptr;h.NotifyLibraryPeer("back");assert(h.peer_navigation_pending_==0);}
 {HomedeckWin32 h;h.NotifyLibraryPeer("back");h.NotifyLibraryPeer("next");
  h.channel.results[1]->error("error","",nullptr);assert(h.peer_navigation_pending_==1);
  h.channel.results[0]->missing();assert(h.peer_navigation_pending_==0);}
 {HomedeckWin32 h;h.SetLibraryPeers(false,L"",L"folder");post_ok=false;
  SettingsUiaProvider p(&h.folder_back_peer_);assert(p.Invoke()==UIA_E_ELEMENTNOTAVAILABLE);post_ok=true;
  assert(h.peer_navigation_pending_==0 && h.folder_back_peer_.activations_.empty());}
 // One accepted Invoke is delivered exactly once, never replayed on a spare message.
 {HomedeckWin32 h;h.SetLibraryPeers(false,L"",L"folder");SettingsUiaProvider p(&h.folder_back_peer_);
  p.Invoke();h.folder_back_peer_.Activate();h.folder_back_peer_.Activate();
  assert(h.channel.invocations.size()==1);h.channel.results[0]->success(nullptr);
  assert(h.peer_navigation_pending_==0);}
 {HomedeckWin32 h;h.SetLibraryPeers(false,L"",L"folder");SettingsUiaProvider p(&h.folder_back_peer_);
  p.Invoke();h.folder_back_peer_.Destroy();assert(h.peer_navigation_pending_==0);
  h.folder_back_peer_.Activate();assert(h.channel.invocations.empty());}
 {HomedeckWin32 h;h.SetLibraryPeers(false,L"",L"folder");SettingsUiaProvider p(&h.folder_back_peer_);
  h.folder_back_peer_.on_invoke_now_=[&](){h.BeginPeerNavigation();p.peer_=nullptr;};
  assert(p.Invoke()==UIA_E_ELEMENTNOTAVAILABLE);assert(h.peer_navigation_pending_==0);}
 // All audited entry methods share the same pre-ACK routing and completion.
 for(const char* method: {"searchPeer","recentsPeer"}) {
  HomedeckWin32 h;h.BeginPeerNavigation();queue.clear();h.HandleEnter(true);
  assert(queue==std::vector<int>{WM_HOMEDECK_CONFIRM});
  h.NotifyNavigationPeer(method,"open",true);assert(h.channel.invocations[0]==method);
  h.channel.results[0]->success(nullptr);assert(h.peer_navigation_pending_==0);
 }
 // A re-entrant queued delivery whose repost fails cancels its outstanding hint.
 {HomedeckWin32 h;h.SetLibraryPeers(false,L"",L"folder");SettingsUiaProvider p(&h.folder_back_peer_);
  p.Invoke();p.Invoke();
  h.folder_back_peer_.activations_[0].run=[&](){
   h.folder_back_peer_.Activate();post_ok=false;h.NotifyLibraryPeer("back",true);
  };
  h.folder_back_peer_.Activate();post_ok=true;
  assert(h.peer_navigation_pending_==1 && h.folder_back_peer_.activations_.empty());
  h.channel.results[0]->success(nullptr);assert(h.peer_navigation_pending_==0);
 }
 // Re-entrant delivery is rescheduled once and keeps both accepted actions.
 {HomedeckWin32 h;h.SetLibraryPeers(false,L"",L"folder");SettingsUiaProvider p(&h.folder_back_peer_);
  p.Invoke();p.Invoke();
  h.folder_back_peer_.activations_[0].run=[&](){h.folder_back_peer_.Activate();h.NotifyLibraryPeer("back",true);};
  h.folder_back_peer_.Activate();assert(h.channel.invocations.size()==1);
  h.folder_back_peer_.Activate();h.folder_back_peer_.Activate();
  assert(h.channel.invocations.size()==2);
  h.channel.results[0]->success(nullptr);h.channel.results[1]->success(nullptr);
  assert(h.peer_navigation_pending_==0);
 }
 {HomedeckWin32 h;post_ok=false;h.Escape();post_ok=true;assert(h.dismiss_pending_==0);}
 // CI Recents recents_cleared_by_keys: settings-open Invoke, Dart empties the
 // mirror (before or after setSettingsPeers(settingsOpen: true)), then an
 // immediate {DOWN} is acknowledged and the {ENTER} arrives. The unconsumed
 // key only reached Settings through Flutter keyboard focus, which is absent
 // after a game exits, so it must be one consumed CONFIRM while Settings is up.
 { HomedeckWin32 h;h.settings_opening_=true;h.settings_opening_tick_=GetTickCount();
   h.SetFocusedLaunch(L"",L""); // mirror cleared first: no gap before the peers call
   queue.clear();assert(h.HandleEnter(true));assert(queue==std::vector<int>{WM_HOMEDECK_CONFIRM});
   h.NoteSettingsOpen(true);assert(!h.settings_opening_);
   h.Arrow(VK_DOWN);h.HandleNudgeKey(VK_DOWN);h.channel.results.back()->success(nullptr);
   assert(h.peer_navigation_pending_==0);
   queue.clear();traces.clear();assert(h.HandleEnter(true));
   assert(queue==std::vector<int>{WM_HOMEDECK_CONFIRM});assert(h.requests==0 && h.directLaunch==0);
   // Closing Settings restores the mirrored launch on Home, no stale confirm.
   h.NoteSettingsOpen(false);h.SetFocusedLaunch(L"01",L"");queue.clear();
   assert(h.HandleEnter(true));assert(queue==std::vector<int>{WM_HOMEDECK_LAUNCH_FOCUSED});
   assert(h.posted_launch_path_==L"01"); }
 // Settings open reported, opening window long expired: still confirm-only.
 { HomedeckWin32 h;h.NoteSettingsOpen(true);h.focused_path_.clear();queue.clear();
   assert(h.HandleEnter(true));assert(queue==std::vector<int>{WM_HOMEDECK_CONFIRM});assert(h.requests==0); }
 // Settings closed within the opening window ends it: Home Enter is unchanged.
 { HomedeckWin32 h;h.settings_opening_=true;h.settings_opening_tick_=GetTickCount();
   h.NoteSettingsOpen(true);h.NoteSettingsOpen(false);h.focused_path_.clear();queue.clear();
   assert(!h.HandleEnter(true));assert(queue.empty());assert(h.requests==1); }
 std::cout<<"EXTRACTED_NATIVE_ORDERING PASS (33 scenarios; stubbed Win32/channel transport)\n";
}
'''

markers=['bool HomedeckWin32::HandleEnter(bool from_hook)', 'void HomedeckWin32::SetFocusedLaunch(', 'void HomedeckWin32::NoteSettingsOpen(', 'void HomedeckWin32::HandleDismissKey()', 'void HomedeckWin32::HandleConfirmKey()', 'void HomedeckWin32::NotifyLibraryPeer(', 'void HomedeckWin32::SetLibraryPeers(', 'void HomedeckWin32::HandleNudgeKey(WPARAM vk)']
methods='\n'.join(function(source,m) for m in markers)
if 'void HomedeckWin32::BeginPeerNavigation()' in source:
 methods+='\n'+'\n'.join(function(source,m) for m in ['void HomedeckWin32::BeginPeerNavigation()', 'void HomedeckWin32::EndPeerNavigation()', 'void HomedeckWin32::NotifyNavigationPeer('])
else:
 methods=methods.replace('NotifyLibraryPeer(const char* action)', 'NotifyLibraryPeer(const char* action, bool)')
 methods+='\nvoid HomedeckWin32::BeginPeerNavigation(){}\nvoid HomedeckWin32::EndPeerNavigation(){}'
# Old PostActivate does not accept a cancellation argument; retain its original
# implementation body, changing only its declaration to fit the harness.
arrow=function(source,'if ((info->vkCode == VK_LEFT')
methods+='\nbool HomedeckWin32::Arrow(unsigned long vk){instance_=this;Info event{vk};const Info* info=&event;'+arrow+'return false;}'
escape=function(source,'if (info->vkCode == VK_ESCAPE && !ModifierHeld())')
methods+='\nbool HomedeckWin32::Escape(){instance_=this;Info event{VK_ESCAPE};const Info* info=&event;'+escape+'return false;}'
p_methods='\n'.join(function(peer_source,m) for m in [('bool SettingsUiaPeer::PostActivate(' if 'bool SettingsUiaPeer::PostActivate(' in peer_source else 'void SettingsUiaPeer::PostActivate('), 'void SettingsUiaPeer::Activate()', 'void SettingsUiaPeer::Destroy()'])
if 'void SettingsUiaPeer::CancelActivations()' in peer_source:
 p_methods+='\n'+function(peer_source,'void SettingsUiaPeer::CancelActivations()')
if 'void SettingsUiaPeer::PostActivate()' in p_methods:
 legacy=function(peer_source,'void SettingsUiaPeer::PostActivate()')
 updated=legacy.replace('void SettingsUiaPeer::PostActivate()', 'bool SettingsUiaPeer::PostActivate(std::function<void()>)')
 updated=updated[:-1]+'return true;}'
 p_methods=p_methods.replace(legacy,updated)
invoke=function(peer_source,'IFACEMETHODIMP Invoke() override').replace('IFACEMETHODIMP Invoke() override','int SettingsUiaProvider::Invoke()')
with tempfile.TemporaryDirectory(prefix='hd-native-order-') as tmp:
 cpp=Path(tmp)/'contract.cpp';exe=Path(tmp)/'contract'
 cpp.write_text(prefix+methods+p_methods+invoke+tests)
 subprocess.run(['clang++','-std=c++17','-Wall','-Wextra',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
print('Actual-method UIA pre-activation / pre-ACK, cancellation and Escape trace controls passed; transport is stubbed.')

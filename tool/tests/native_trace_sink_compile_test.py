"""Portable syntax/type check of the complete Windows sink header, not Win32 execution."""
from pathlib import Path
import subprocess
import tempfile
root=Path(__file__).resolve().parents[2]
windows=r'''
#pragma once
#include <cstdint>
#include <cstddef>
using DWORD=uint32_t; using LONG=int32_t; using BOOL=int; using UINT=unsigned;
using ULONGLONG=uint64_t; using HANDLE=void*; using HMODULE=void*;
struct SRWLOCK {void* p;};
#define SRWLOCK_INIT {nullptr}
#define INVALID_HANDLE_VALUE reinterpret_cast<HANDLE>(static_cast<intptr_t>(-1))
constexpr BOOL FALSE=0;
constexpr DWORD FILE_APPEND_DATA=4,FILE_SHARE_READ=1,FILE_SHARE_WRITE=2,FILE_SHARE_DELETE=4,
 OPEN_ALWAYS=4,FILE_ATTRIBUTE_NORMAL=128,FILE_MAP_ALL_ACCESS=0xF001F,SYNCHRONIZE=0x100000,
 EVENT_MODIFY_STATE=2,INFINITE=0xffffffff,WAIT_OBJECT_0=0,WAIT_TIMEOUT=258,PAGE_READWRITE=4,
 JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE=0x2000,CREATE_SUSPENDED=4,CREATE_NO_WINDOW=0x8000000;
struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {struct {DWORD LimitFlags;} BasicLimitInformation;};
struct STARTUPINFOW {DWORD cb;};
struct PROCESS_INFORMATION {HANDLE hProcess,hThread;};
enum JOBOBJECTINFOCLASS {JobObjectExtendedLimitInformation=9};
void AcquireSRWLockShared(SRWLOCK*);void ReleaseSRWLockShared(SRWLOCK*);
void AcquireSRWLockExclusive(SRWLOCK*);void ReleaseSRWLockExclusive(SRWLOCK*);
LONG InterlockedCompareExchange(volatile LONG*,LONG,LONG);LONG InterlockedExchange(volatile LONG*,LONG);
LONG InterlockedIncrement(volatile LONG*);
DWORD GetEnvironmentVariableW(const wchar_t*,wchar_t*,DWORD);DWORD GetTempPathW(DWORD,wchar_t*);
HANDLE CreateFileW(const wchar_t*,DWORD,DWORD,void*,DWORD,DWORD,HANDLE);
BOOL WriteFile(HANDLE,const void*,DWORD,DWORD*,void*);BOOL CloseHandle(HANDLE);
wchar_t* GetCommandLineW();void* LocalFree(void*);
HANDLE OpenFileMappingW(DWORD,BOOL,const wchar_t*);HANDLE OpenEventW(DWORD,BOOL,const wchar_t*);
void* MapViewOfFile(HANDLE,DWORD,DWORD,DWORD,size_t);BOOL UnmapViewOfFile(const void*);
DWORD WaitForSingleObject(HANDLE,DWORD);BOOL SetEvent(HANDLE);BOOL ResetEvent(HANDLE);void Sleep(DWORD);
HANDLE CreateFileMappingW(HANDLE,void*,DWORD,DWORD,DWORD,const wchar_t*);
HANDLE CreateEventW(void*,BOOL,BOOL,const wchar_t*);HANDLE CreateJobObjectW(void*,const wchar_t*);
BOOL SetInformationJobObject(HANDLE,JOBOBJECTINFOCLASS,void*,DWORD);
DWORD GetCurrentProcessId();ULONGLONG GetTickCount64();DWORD GetModuleFileNameW(HMODULE,wchar_t*,DWORD);
BOOL CreateProcessW(const wchar_t*,wchar_t*,void*,void*,BOOL,DWORD,void*,const wchar_t*,STARTUPINFOW*,PROCESS_INFORMATION*);
BOOL AssignProcessToJobObject(HANDLE,HANDLE);BOOL TerminateProcess(HANDLE,UINT);BOOL TerminateJobObject(HANDLE,UINT);
DWORD ResumeThread(HANDLE);
'''
with tempfile.TemporaryDirectory(prefix='hd_trace_win_syntax_') as temp:
    path=Path(temp)
    (path/'windows.h').write_text(windows)
    (path/'shellapi.h').write_text('#pragma once\nwchar_t** CommandLineToArgvW(const wchar_t*,int*);\n')
    (path/'test.cpp').write_text('#include "native_trace_sink.h"\nint main(){return 0;}\n')
    subprocess.run(['clang++','-std=c++17','-pthread','-Wall','-Wextra','-Wconversion','-Werror',
      '-fsyntax-only','-I',str(path),'-I',str(root/'windows/runner'),str(path/'test.cpp')],check=True)
print('PASS full Windows sink header syntax/types (Win32 declarations stubbed; runtime remains Windows CI)')

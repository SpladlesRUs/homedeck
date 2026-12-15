# Crash triage (Windows)

Every CI run of the Windows job (push and pull_request) uploads two build
artifacts:

| Artifact | Contents |
| --- | --- |
| `homedeck-windows-release` | The shipped bundle (`homedeck.exe`, `flutter_windows.dll`, plugins, `data\`). No PDBs. This is what the Ally Deploy scripts install. |
| `homedeck-windows-symbols` | `homedeck.pdb` for the runner, `flutter_windows.dll.pdb` for the engine (from the Flutter SDK cache), and `build-info.txt` (commit, run link, Flutter version, engine hash, SHA-256 of the matching `homedeck.exe`). |

A PDB only matches the exact binary it was built with, so always take both
artifacts from the **same run** as the build that crashed.

## 1. Get the dump

On the Ally, Windows Error Reporting writes user-mode dumps to

```
%LOCALAPPDATA%\CrashDumps\homedeck.exe.<pid>.dmp
```

(e.g. `C:\Users\<user>\AppData\Local\CrashDumps`). If the folder is empty,
WER local dumps are off; enable them once (admin) and reproduce:

```powershell
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\homedeck.exe'
New-Item -Force $k | Out-Null
New-ItemProperty -Force $k -Name DumpType -PropertyType DWord -Value 2   # 2 = full dump
New-ItemProperty -Force $k -Name DumpCount -PropertyType DWord -Value 10
```

The Event Viewer entry (Application log, *Application Error*, event 1000) and
`C:\ProgramData\Microsoft\Windows\WER\ReportArchive` give the exception code
and faulting module if there is no dump.

## 2. Download the symbols for that build

Find the commit the Ally build came from (the Deploy script log, or
`build-info.txt` next to it if you kept the symbols artifact; compare
`homedeck.exe.sha256` with `Get-FileHash homedeck.exe` to be sure). Then:

```powershell
# Latest successful push run for the commit
$sha = '<commit sha>'
$run = gh run list -R SpladlesRUs/homedeck --workflow CI --commit $sha --event push `
  --json databaseId,conclusion -q '.[0].databaseId'
gh run download $run -R SpladlesRUs/homedeck -n homedeck-windows-symbols -D C:\crash\$sha\symbols
gh run download $run -R SpladlesRUs/homedeck -n homedeck-windows-release -D C:\crash\$sha\bin
```

Or in the browser: Actions → CI → the run for the commit → *Artifacts* →
`homedeck-windows-symbols`. Artifacts expire after the repository's retention
period (90 days by default); download symbols for anything you ship to the
Ally that you might need later.

If `build-info.txt` says `flutter_windows.dll.pdb=not shipped`, fetch the engine
PDB from the `engine_zip_with_pdb` URL in that file (the Flutter
`windows-x64-release/windows-x64-flutter.zip` for that engine hash contains
`flutter_windows.dll.pdb`) and put it in the symbols folder.

## 3. Open the dump with cdb

`cdb.exe` ships with the Windows SDK *Debugging Tools for Windows*
(`C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe`) or WinDbg
from the Store (`cdbX64.exe`). Microsoft's public symbols (ntdll, user32,
d3d11, the AMD driver's exports, ...) come from the Microsoft symbol server,
ours from the downloaded folder:

```bat
cdb -z C:\crash\homedeck.exe.1234.dmp ^
    -y "srv*C:\symbols*https://msdl.microsoft.com/download/symbols;C:\crash\<sha>\symbols" ^
    -i C:\crash\<sha>\bin ^
    -c "!analyze -v; .ecxr; k; ~*k; q"
```

* `-y` symbol path: the MS server cached into `C:\symbols`, then our PDBs.
* `-i` image path: the matching release bundle, needed when the dump does not
  contain full module images (minidumps usually do not).
* `!analyze -v` exception record, faulting frame, bucket.
* `.ecxr; k` switches to the exception context and prints the faulting
  thread's stack (the one that matters for an access violation).
* `~*k` prints every thread's stack (useful for deadlocks and for seeing what
  the raster / platform threads were doing).

Save the output with `-logo C:\crash\<sha>\analyze.txt`. For an interactive
session drop `q` from `-c` (or use WinDbg: *File → Open dump file*, then
`.sympath` / `.exepath` the same paths and `.reload /f`).

### Checking symbols loaded

```
lmvm homedeck          # "private pdb symbols" with the path to our homedeck.pdb
lmvm flutter_windows   # same for the engine
!sym noisy; .reload /f homedeck.exe   # if it says "no symbols" or "deferred"
```

If `lmvm` shows `(export symbols)` or a mismatch, the PDB is from a different
build: recheck the commit / run.

## Reading the result

* `0xc0000005` with the faulting address in *unknown module* (e.g.
  `0x0000001000000000`) means a call or jump through a bad function pointer.
  The interesting frame is the caller: the first frame under `.ecxr; k` with
  a module name, usually a vtable call on a freed object.
* Frames in `amdxx64` / `atidxx64` / `d3d11` point at GPU driver work (see the
  M84 art/texture lifetime notes in `DECISIONS.md`).
* Frames only in `flutter_windows` need the engine PDB; without it they show
  as `flutter_windows+0x...` offsets, which can still be resolved later with
  the right engine hash.

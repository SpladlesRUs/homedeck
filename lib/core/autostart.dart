/// Command-line flag the per-user Run key passes so HomeDeck knows it was
/// started at Windows sign-in.
const String kAutostartFlag = '--autostart';

/// Value name under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
const String kAutostartRunValueName = 'HomeDeck';

/// True when [args] (Dart entrypoint arguments) carry [kAutostartFlag].
bool isAutostartLaunch(List<String> args) => args.contains(kAutostartFlag);

/// Run-key command for [exePath]: quoted path plus [kAutostartFlag].
String autostartCommand(String exePath) => '"$exePath" $kAutostartFlag';

import 'dart:io';

/// Test-only switch (M67): with `HOMEDECK_STORES_FIXTURE_ONLY=1`, store
/// scanners read only their `HOMEDECK_<STORE>_ROOT` fixture roots. Real
/// discovery (Program Files / ProgramData guesses, `reg query`, the default
/// Start Menu folders, the Settings ROM folder) is skipped, so a scanner
/// with no fixture root finds nothing. Unset (or any other value) changes
/// nothing.
const String kStoresFixtureOnlyEnv = 'HOMEDECK_STORES_FIXTURE_ONLY';

/// Tests may override the environment read.
Map<String, String> Function() storesFixtureEnvironment = _platformEnvironment;

Map<String, String> _platformEnvironment() => Platform.environment;

bool storesFixtureOnly() =>
    storesFixtureEnvironment()[kStoresFixtureOnlyEnv]?.trim() == '1';

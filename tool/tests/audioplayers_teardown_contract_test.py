"""Contract for the patched audioplayers_windows (Ally shutdown crash).

HomeDeck crashed at every exit on the Ally (0xC0000409 abort in ucrtbase
from VCRUNTIME140, UI thread, audioplayers -> mfplat/RTWorkQ -> audioplayers
-> Flutter) because the plugin's players outlived its event channels and
threw or called back from teardown. The runtime gate is
tool/windows_shutdown_smoke.ps1 with a virtual audio device in CI; this
checks the source contract so the fix cannot silently regress (for example
by dropping the dependency override on a pub upgrade).

Run: python tool/tests/audioplayers_teardown_contract_test.py
"""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[2]
plugin = root / 'third_party' / 'audioplayers_windows'
src = plugin / 'windows'
failures = []


def check(name, ok, detail=''):
    print(('PASS ' if ok else 'FAIL ') + name + (' -- ' + detail if detail and not ok else ''))
    if not ok:
        failures.append(name)


def body(text, signature):
    """Return the brace-balanced body that follows |signature|."""
    start = text.find(signature)
    if start < 0:
        return None
    opening = text.index('{', start + len(signature) - 1)
    depth, end = 1, opening + 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[opening + 1:end - 1]


def code(text):
    """Strip // comments so prose cannot satisfy or break a check."""
    return re.sub(r'//[^\n]*', '', text)


pubspec = (root / 'pubspec.yaml').read_text()
override = re.search(r'^dependency_overrides:\n((?:[ \t]+.*\n|\n)*)', pubspec, re.M)
check('pubspec_overrides_audioplayers_windows',
      override is not None and re.search(
          r'audioplayers_windows:\s*\n\s+path:\s*third_party/audioplayers_windows', override.group(1)) is not None)
lock = (root / 'pubspec.lock').read_text()
entry = re.search(r'  audioplayers_windows:\n((?:    .*\n)+)', lock)
check('lock_uses_patched_copy', entry is not None and 'source: path' in entry.group(1)
      and 'third_party/audioplayers_windows' in entry.group(1))
vendored = (plugin / 'pubspec.yaml').read_text()
check('vendored_is_4_4_1_patch', re.search(r'^version: 4\.4\.1\+homedeck\.\d+$', vendored, re.M) is not None)
check('vendored_not_workspace_member', 'resolution: workspace' not in vendored)
check('vendored_registers_windows_plugin', 'pluginClass: AudioplayersWindowsPlugin' in vendored)
check('license_kept', (plugin / 'LICENSE').is_file())

plugin_cpp = code((src / 'audioplayers_windows_plugin.cpp').read_text())
dtor = body(plugin_cpp, 'AudioplayersWindowsPlugin::~AudioplayersWindowsPlugin()')
check('plugin_dtor_tears_players_down_first',
      dtor is not None and 'Teardown()' in dtor and 'audioPlayers.clear()' in dtor
      and dtor.index('Teardown()') < dtor.index('audioPlayers.clear()'), repr(dtor))
# Players must be declared before the channels: then the explicit clear in
# the destructor body runs while the channels (later members) still exist.
decl = plugin_cpp.index('audioPlayers;')
check('players_cleared_before_channels_destroyed',
      decl < plugin_cpp.index('globalEventChannel{}') and decl < plugin_cpp.index('playerEventChannels;'))

player_cpp = code((src / 'audio_player.cpp').read_text())
player_dtor = body(player_cpp, 'AudioPlayer::~AudioPlayer()')
check('player_dtor_calls_teardown', player_dtor is not None and 'Teardown()' in player_dtor)
teardown = body(player_cpp, 'void AudioPlayer::Teardown() noexcept')
check('player_teardown_noexcept_detaches_engine_before_flutter',
      teardown is not None and 'm_mediaEngineWrapper->Teardown()' in teardown
      and '_eventHandler = nullptr' in teardown
      and teardown.index('m_mediaEngineWrapper->Teardown()') < teardown.index('_eventHandler = nullptr'),
      repr(teardown))
on_log = body(player_cpp, 'void AudioPlayer::OnLog(const std::string& message)')
check('on_log_checks_handler', on_log is not None and 'if (!this->_eventHandler)' in on_log)

wrapper_h = code((src / 'MediaEngineWrapper.h').read_text())
check('wrapper_dtor_tears_down', re.search(r'~MediaEngineWrapper\(\)\s*\{\s*Teardown\(\);\s*\}', wrapper_h) is not None)
wrapper_cpp = code((src / 'MediaEngineWrapper.cpp').read_text())
wteardown = body(wrapper_cpp, 'void MediaEngineWrapper::Teardown() noexcept')
check('wrapper_teardown_detaches_then_shuts_down_without_throwing',
      wteardown is not None and 'Detach();' in wteardown and 'catch (...)' in wteardown
      and wteardown.index('Detach();') < wteardown.index('Shutdown();'), repr(wteardown))
detach = body(wrapper_cpp, 'void MediaEngineWrapper::Detach() noexcept')
check('wrapper_detach_detaches_callback_helper', detach is not None and 'm_detachCallbacks()' in detach)
check('helper_detach_bound_at_creation', 'raw->DetachParent()' in wrapper_cpp)
shutdown = body(wrapper_cpp, 'void MediaEngineWrapper::Shutdown()')
check('wrapper_shutdown_drops_engine', shutdown is not None and 'm_mediaEngine = nullptr' in shutdown)
release = body(wrapper_cpp, 'void MediaEngineWrapper::ReleaseMediaSource()')
check('release_media_source_null_safe', release is not None and 'if (m_mediaEngine)' in release)

helpers = code((src / 'MediaFoundationHelpers.h').read_text())
mf_dtor = body(helpers, 'virtual ~MFPlatformRef()')
check('mf_platform_dtor_never_throws', mf_dtor is not None and 'THROW' not in mf_dtor
      and re.search(r'(?<!MF)Shutdown\(\)', mf_dtor) is None and 'LOG_IF_FAILED(MFShutdown())' in mf_dtor, repr(mf_dtor))

# No destructor anywhere in the plugin may throw directly.
for file in sorted(src.glob('*.*')):
    text = code(file.read_text())
    for match in re.finditer(r'~\w+\(\)[^;{]*\{', text):
        dbody = body(text, match.group(0))
        if dbody is not None:
            check('no_throw_in_%s_%s' % (file.name, match.group(0).split('(')[0].lstrip('~')),
                  'THROW' not in dbody, dbody)

if failures:
    print('FAILED: ' + ', '.join(failures))
    sys.exit(1)
print('audioplayers teardown contract passed')

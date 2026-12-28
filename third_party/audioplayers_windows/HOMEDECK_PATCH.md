# HomeDeck patch to audioplayers_windows 4.4.1

This is the pub.dev audioplayers_windows 4.4.1 package (MIT, see LICENSE).
It is used through `dependency_overrides` in HomeDeck's pubspec.yaml. Only
`pubspec.yaml` (no workspace resolution, no dev dependencies) and the C++
sources below were changed. Every change is marked `HomeDeck:`.

## The crash

The Ally recorded a crash every time HomeDeck ended: 0xC0000409
FAST_FAIL_FATAL_APP_EXIT (abort) in ucrtbase, called from VCRUNTIME140, on
the UI thread during teardown. The stack went from the HomeDeck window through
Flutter (engine shutdown) into this plugin, then mfplat and RTWorkQ, then this
plugin and Flutter again, then abort.

In 4.4.1:

- `~AudioplayersWindowsPlugin` was empty. Members are destroyed in reverse
  order, so `audioPlayers` (the first member) was destroyed last, after the
  event channels and the stream handlers that every `AudioPlayer` points to.
- `~AudioPlayer` did not shut its media engine down or detach the engine's
  `IMFMediaEngineNotify` callbacks. Releasing a playing engine let Media
  Foundation deliver one last event, which called into the player and on into
  a destroyed `EventSink` or messenger.
- `~MFPlatformRef` ran `THROW_IF_FAILED(MFShutdown())`, which throws from a
  destructor.

Each of these ends in std::terminate and abort. It only happens when a player
is really playing at exit, which needs an audio device, so CI never hit it.

## The fix

- `MediaEngineWrapper::Detach()` detaches the callback helper. It waits for
  any in-flight event to finish, and after it returns no event reaches the
  wrapper or the player. `Teardown()` calls Detach and then Shutdown, and
  never throws. `~MediaEngineWrapper` calls Teardown. Shutdown drops the
  engine, so a second call does nothing. ReleaseMediaSource checks for a null
  engine.
- `AudioPlayer::Teardown()` tears the wrapper down and then clears the Flutter
  pointers. `~AudioPlayer` calls it, and `OnLog` checks the event handler.
- `~AudioplayersWindowsPlugin` tears every player down and clears the map
  while the channels still exist.
- `~MFPlatformRef` logs a failed MFShutdown instead of throwing.

Drop this copy when upstream ships an equivalent fix.

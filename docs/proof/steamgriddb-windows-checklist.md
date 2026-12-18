# Optional SteamGridDB covers — Windows device checklist

Status: implementation and mocked tests run on Orca Mac; device checks below
are pending. No Ally access or live API key/network test is authorized.

Use a disposable Windows user/profile with no pre-existing HomeDeck credential.
Use only a synthetic 32-character hexadecimal value. Never inspect, replace or
remove another profile's credentials; never capture entered secrets. The online
network flow is verified exclusively with mocked HTTP in Flutter tests.

- Run `flutter analyze --no-fatal-infos` and `flutter test` on Windows, including
  `test/core/steamgriddb_test.dart`, `test/core/online_media_lifecycle_test.dart`
  and `test/ui/manage_media_test.dart`. The
  latter traverses the real HomeScreen keyboard/controller route with an
  injected in-memory credential store and mocked HTTP.
- Open a game's existing Manage Media panel from Details and the Library tile
  menu. Check Close remains reachable. D-pad down past Close reaches
  SteamGridDB covers; A opens it, B returns to the slot panel, then Details.
- In that empty disposable profile, enter a synthetic key with physical
  hexadecimal keys and the D-pad keyboard, delete/clear it, cancel with B,
  then save a full synthetic value. Input must remain masked, including
  accessibility text; no raw key may appear in media-state or trace output.
  Do not choose Search against the live API with this value.
- Restart HomeDeck and use Remove API key. Verify only HomeDeck's dedicated
  Credential Manager target is removed for this disposable Windows user.
  Credential Manager/native ABI behavior is pending real Windows validation;
  Mac and mocked tests do not prove it.
- Run tool/tests/windows_media_art_path_test.ps1. Its frozen vectors must
  preserve existing paths for literal U+FFFD and valid surrogate pairs, while
  each lone-surrogate imported ID gets a distinct utf16 namespace. In an
  isolated synthetic library, save/reset a malformed-ID game's image and
  confirm valid U+FFFD-ID and other malformed-ID art remain byte-identical.
  Do not migrate or delete the old ambiguous lossy folders.
- Block an owned cover.png destination with a directory and keep a real
  box.jpg alias plus legacy cover. Local and mocked-download replacement must
  fail cleanly, preserve both real files, emit no change callback and clean
  temporary files. The alias must still resolve; if removed, legacy should
  resolve until that game's reset marker suppresses it. A directory must
  never be returned as an image path.
- In a disposable profile, create two different game records with exactly the
  same title, and another pair named Pilot: One / Pilot One. Import different
  local images and verify each game owns its own art/games/<ID hash>/ PNG.
  Replacing or resetting one must preserve the other's file and display.
  Repeat through mocked downloads, never the live API.
- Seed legacy art/<title-slug>/ cover, box/grid aliases, hero, logo and icon.
  Verify initial reads still work with no migration. Replace one game's cover;
  shared legacy files must be byte-identical. Reset only that game's cover:
  its cover.default marker must survive restart, bypass all legacy cover
  aliases and show the store/icon/placeholder default, while the other game
  and other slots retain their legacy art. Rename the edited game and verify
  owned paths remain stable. A later explicit import must display normally.
- Verify a failed marker write leaves the prior owned image and sanitized
  feedback. Preserve an old custom-art index before reset, restore it only
  inside the disposable profile, then relaunch: the reset legacy cover must
  never flash back while the resolver refreshes. Run repeated atomic overwrite
  and reset checks under Windows sharing load; do not weaken their assertions.
- With network disabled, choose local PNG/JPEG/WebP overrides for all four
  slots; relaunch and verify art still resolves. Reset cover and ensure hero,
  logo and icon survive; local Steam/GOG/exe fallbacks remain intact.
- In mocked widget tests verify game choice, artist/id cover choice, explicit
  preview, explicit save, offline local override, API-key removal preserving
  artwork, and cover reset. Exercise no matches, rejected key, 429, redirect,
  malformed JSON, oversized download, invalid/huge image and retry behavior.
- With mocked empty game results and empty cover results, Search must remain
  visibly selected and pressing A/Enter must search again without a recovery
  arrow press. During a stalled mocked search, cover lookup or preview, Back/B
  must immediately return to local slots; an abandoned success or failure must
  not change feedback, choices, preview or busy state after returning or
  starting a newer search. The underlying bounded HTTP request may finish in
  the background; its result must be ignored.
- While a genuine cover save or credential save/deletion is pending, Back/B
  remains guarded until persistence and refresh finish. Verify synthetic key
  deletion succeeds again when already absent, preserves downloaded art and
  never exposes the key through status, accessibility, screenshots or logs.
- Verify >1 screen of results scrolls with D-pad, long labels fit, and focus
  remains visible at 1280×800 and narrower layouts. Repeated same-path cover
  replacement should refresh art without launching a game or opening another
  screen. Use existing media/art stress tests.
- At a 1280×800 physical window and 150% display scaling (about 853×533
  logical), use a title that wraps the Manage Media header to three lines.
  Open Library tile menu → Manage Media and press Down five times. The
  SteamGridDB row and its selected highlight must be entirely inside the
  scroll viewport. Check each local slot row, Close and both Choose/Reset
  columns; repeat rapid Down/Up bursts to both limits and in both directions.
  A must activate the highlighted row only. Open SteamGridDB without searching,
  B back to its still-visible local row, then choose another local slot and
  return from the image browser. Repeat at 100% scaling; no game launch,
  credential read or HTTP call is expected during navigation. Permanent mocked
  controller/viewport coverage: `test/ui/media_slots_viewport_test.dart`.
- Run existing Windows CI smokes, including the unchanged M60 harness and
  local-media smoke. M60 source, force-wake/empty-rescan paths and harness
  must remain unchanged by this feature.

Do not merge, release, access Ally, modify PR #94, or test live credentials.

For any separately authorized future package, preserve the previous local
staging only as a template. Apply the bot-home
`memory/ally-root-default.patch` to its device scripts **before** computing any
source inventory, manifest or archive hashes, and use explicit `-Root` in every
verification/staging invocation. Do not reuse superseded binaries or hashes.

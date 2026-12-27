# iiSU parity gap audit

Refreshed for M83 against `main` @ `becbf6c` (M82-core, #90) plus the M83
pull request (local Notifications). The first audit (M64) was taken on
`134f23f` (M63); its rows and ranked list were stale after M64–M82 and are
replaced here. M85 (achievement notifications, on `main` @ `65c8d31` with
M78) closed the top remaining gap; its rows are updated below. M87 closed
the two Search gaps (collections as results, store / platform filters). M89
added iiSU's "Default launch page" and M90 its home music choice (Settings →
Audio), both found on re-reads of the iiSU study. M91 added iiSU's Input
"Swap A/B and X/Y" (controller face buttons), the top of the remaining
small-settings list. M93 added iiSU's Input "right stick: Scroll" (the right
stick turns Library / Home pages), found on a re-read of the study's Input
settings. M92 added iiSU's "Add Custom Music" (a user audio file as
looped home music, picked with a controller file browser). M94 added
iiSU's Library "Add game library folder" (several linked ROM folders,
picked with a controller browser), found on a re-read of the study's
Library settings. M95 added iiSU's Settings → Appearance → Motion (page
transition, animate heroes, asset settle delay), the last offline gap on
the ranked list. M96 added the Appearance display toggles "Button
Hints" and "Show System Status" (Settings → Display). The question for each row is still "does this feel like
iiSU on a ROG Ally X, driven only by the controller, on a real library
(dozens to hundreds of titles)?"

Sources: our own iiSU study on a Retroid Pocket 5
(`docs/research/iisu-findings.md`, iiSU 0.0.7.4), the public README at
[github.com/iisu-network/iiSU](https://github.com/iisu-network/iiSU), and the
release notes for
[Alpha 0.0.7.4](https://iisu.network/news/iisu-alpha-0-0-7-4-mizu-and-media)
and [Alpha 0.0.7.5](https://github.com/iisu-network/iiSU/releases/tag/0.0.7.5).

Status: **done** = works like iiSU for a controller user. **partial** = the
surface exists but a controller user hits a wall, a placeholder or missing
data. **missing** = no user-facing feature. **pending** = built in an open
pull request, not on `main`.

HomeDeck is offline by design: every row below works with no network and
no account. Online features are listed separately at the end.

## Feature table

| iiSU feature | HomeDeck status | Milestones | Where |
| --- | --- | --- | --- |
| Console-style Home: paged desktop, pinned tiles, now-playing widget, page dots, neighbour peeks | done | before M60; M64 | `lib/ui/home_pager.dart`, `lib/ui/home_grid.dart`, `lib/ui/now_playing_tile.dart` |
| Home layouts: Standard (paged grid), Carousel (one row of big covers), XMB (category cross) | done — all three apply live, persist, keep the focused game on a switch; Library is the same in every layout | M75 | `lib/core/home_layouts.dart`, `lib/ui/carousel_home.dart`, `lib/ui/xmb_home.dart` |
| Home edit mode (pencil): pick up / carry across pages / drop, remove, add / remove pages, Manage Media, Layout | done — edit mode never launches (the runner consumes Enter); Carousel / XMB get Remove / Media / Layout | M79 | `lib/ui/home_edit_bar.dart`, `lib/ui/home_screen.dart` |
| Jump back in (last five played on Home page 0) | done — cover art, last played, Up from the top row, A relaunches, `-` details, Settings toggle; XMB uses its Recents column | M76 | `lib/ui/jump_back_strip.dart` |
| Library root: console / store folders (By console / By app) | done — the root pages through every folder with a page indicator (the old 14-folder cut-off is gone) | M64 | `lib/ui/library_view.dart`, `lib/core/grid_pager.dart` |
| Console folder: game grid that scrolls through every game | done — folders page through every title; D-pad focus never leaves the visible page, A launches the tile on screen | M64 | `lib/ui/library_view.dart` `FolderInterior`, `lib/core/grid_pager.dart` |
| Hero / cover art (full-bleed hero, box-art tiles) | done for local art — Steam `librarycache` and custom grids, GOG Galaxy webcache, a user `art\<slug>\` override, exe icons, placeholder fallback; hero crossfade behind Home and folders; Heroes soft / sharp | M65 | `lib/core/game_art.dart`, `lib/core/game_art_cache.dart`, `lib/ui/menu_chrome.dart` `ArtBackdrop` |
| Manage Media (per-game cover / hero / logo / icon) | done — controller thumbnail browser (Pictures, Downloads, recent folders on LB / RB), per-slot reset, live refresh, works for Epic | M77 | `lib/ui/manage_media_panel.dart`, `lib/core/manage_media.dart` |
| Game detail page (Details / − menu) | done — full-screen page: hero and cover, source, platform, install path, last played and play time (Steam); Play, Pin, Add to collection, Manage Media, Game settings, Remove, Achievements (Steam), Back; B returns to the same tile and page. Steam games show achievement progress, newest unlocks and a full achievements section | M68, M73, M77, M78, M82 | `lib/ui/game_detail_page.dart`, `lib/core/game_detail_info.dart` |
| Per-game settings | done — rename (reset to the store name), hide from Home / Library / Search (Settings → Show hidden games), move to another store / console folder, launch arguments, working folder and start maximized for `.exe` / `.lnk` / ROMs, Steam launch options (`steam://run/<id>//<args>/`), read-only "Set in <store>" for other stores; kept by rescans | M82 | `lib/core/game_settings.dart`, `lib/ui/game_settings_panel.dart` |
| Launch + return to home | done — ShellExecute on a worker thread (no UI stall on Steam / store URIs), one launch per press, fullscreen on launch, restore when a tracked `.exe` / `.lnk` exits, music ducks; Steam / store URIs are not waited on | M72 | `lib/platform/windows_adapter.dart`, `windows/runner/homedeck_win32.cpp` |
| Controller-only navigation | done for every screen above — D-pad / A / B / X / Y / LB / RB / Start / Back drive Home, Library, folders, overlays, Search and setup through XInput; on-screen keyboards for Search, collection names and Game settings. Physical controller checks on the Ally are deferred by the owner (CI drives the same paths with keys and UIA) | M64, M70, M73, M82 | `lib/core/gamepad.dart`, `lib/platform/windows_xinput.dart`, `lib/ui/on_screen_keyboard.dart` |
| Swap A/B and X/Y (iiSU Settings → Input) | done — Settings → Controller → "Swap A/B and X/Y" (off by default): with it on, controller B selects, A goes back, X opens Search, Y switches By console / By app, everywhere including first-run setup; the press right after the toggle uses the new layout; on-screen hints name the physical button (`(B) Select` / `(A) Back`, Search `X`, grouping `Y`); keyboard keys and UIA peers unchanged; saved across restarts. Physical-button check on the Ally is record-only until the owner's controller pass | M91 | `lib/core/face_buttons.dart`, `lib/ui/face_button_scope.dart`, `lib/app.dart`, `lib/ui/settings_stub.dart` |
| Right stick scrolls (iiSU Settings → Input: right stick Scroll) | done — the right stick turns whole pages: Library root and every folder grid (same row / column, clamped on a short last page), Standard Home pages, the Carousel row (5 tiles); Down / Right next, Up / Left previous; a push pages once, holding repeats; nothing at either end (no tab switch, no dock reveal), ignored in overlays, edit / move / reorder modes, XMB and setup; never launches. Settings → Controller → "Right stick pages" (on by default; off is saved). Before M93 a controller had no page jump: a 300-game folder took ~100 D-pad presses. Physical-stick check on the Ally is record-only until the owner's controller pass | M93 | `lib/core/right_stick.dart`, `lib/platform/windows_xinput.dart`, `lib/ui/home_screen.dart`, `lib/ui/settings_stub.dart` |
| Themes / appearance (presets, colours, fonts, glass blur, selection ring, background dim, dynamic borders, platform badges, heroes) | done — all apply live, persist and survive relaunch | M71 | `lib/ui/appearance_panel.dart`, `lib/core/appearance.dart`, `lib/core/border_colors.dart` |
| Motion (iiSU Settings → Appearance → Motion: page transition, animate heroes, asset settle delay) | done — Settings → Motion: "Page transition" Off / Slide / Pop on Standard Home, Library root and folder page turns (220 ms, paint-only: layout, hit tests and UIA rectangles are the settled page's from the first frame; opening a folder or switching grouping never animates); "Animate heroes" (off: backdrop and folder portrait switch at once); "Art settle" Standard / Calm / Slow (backdrop 0.12 / 0.4 / 0.9 s, folder portrait 0.35 / 0.6 / 1 s). Defaults are the pre-M95 behaviour; only changed values are saved. Selection-gradient and grid "domino" animations are not built (HomeDeck has no domino entrance) | M95 | `lib/core/motion.dart`, `lib/ui/page_motion.dart`, `lib/ui/settings_stub.dart` |
| Display toggles (iiSU Settings → Appearance: Button Hints, Show System Status) | done — Settings → Display: "Button hints" shows or hides the controller hint pills in the bottom corners of Home and Library (`(B) Back · (-) Details`, `(A) Select · (+) Menu`); "System status" shows or hides the top bar's clock, date, battery and FULLSCREEN readout (the notifications bell is a control and stays). Both on by default (the pre-M96 look, iiSU's default); only an "off" is saved. Hiding either moves nothing else: the bottom band keeps its height (the dock and grid stay) and the hidden readout keeps its width (bell, pencil, title pill and RT tail stay; a round chip sits behind the bell alone). Panel-specific key legends (game settings, media, browsers) are part of those panels and stay | M96 | `lib/core/display_toggles.dart`, `lib/ui/menu_chrome.dart`, `lib/ui/settings_stub.dart` |
| Global search (Y) | done — on-screen keyboard (with an accent row), physical typing in any layout, typo-tolerant ranking (exact / prefix always first, initials, accents folded), games, folders and collections with cover art (A on a collection opens it, B returns to Search as it was), store / platform filters (LB / RB or a chip row above the results; B clears in one press; an empty query + filter lists that store), last 8 searches when empty | M70, M80, M87 | `lib/ui/search_sheet.dart`, `lib/core/global_search.dart`, `lib/core/search_history.dart` |
| Favorites (Add to Home) | done — Add / Remove from Home, bare H, tile menu | before M60; M79 | `lib/ui/tile_menu.dart`, `lib/core/library_controller.dart` |
| Collections | done — named collections as Library folders with box-art covers; add from the detail page or tile menu, rename / delete on the on-screen keyboard, persisted. Pin a collection to Home (a second Home slot kind; cover + name tile in Standard / Carousel / XMB, A opens the folder, B back to the tile, moved / removed in edit mode, follows rename / delete) and reorder its games with the D-pad (A drops, B restores) (M86). Global Search finds them by name; A opens the folder, B returns to Search (M87) | M73, M86, M87 | `lib/core/collections.dart`, `lib/ui/collection_sheets.dart`, `lib/core/models/home_layout.dart`, `lib/ui/platform_folder.dart`, `lib/core/global_search.dart` |
| Recents / app drawer | done — every launch recorded; drawer lists the last 20 with cover art, A relaunches, Settings clears | M67 | `lib/core/recents.dart`, `lib/ui/recents_panel.dart` |
| Notifications (bell) | done for local events (M83) — "N new games added" after a scan (A opens the folder with them), game removed, launch failures with the game (A opens its page), scan and setup errors (A opens Settings), Steam achievements unlocked since the last check ("<Game>: N new achievements", newest named; A opens the game's Trophies section); unread badge, opening reads all, D-pad / A / X / Clear all, last 50 persisted off the UI thread; never opens by itself, never moves focus. Online notifications are out of scope (below) | M83, M85 | `lib/core/notifications.dart`, `lib/ui/notifications_panel.dart`, `lib/core/achievement_notify.dart` |
| Achievements (Trophies tab) | done for Steam (and, optionally signed in, RetroAchievements for ROM games, M97) — read offline from Steam's local stats and library caches (no network, no API key): recent unlocks across games, per-game unlocked / total and percent (rounded like Steam) sorted by last played, D-pad navigable, A opens the game's detail achievements section (unlock time in local time, icon or trophy glyph, locked greyed, hidden kept secret), B back; refreshes after rescans and on every return from a launched game. Unlock times are the ones Steam keeps on the device and can differ from the Steam page after a re-sync. Gaps: other stores have no offline data (nothing shown). M97: optional RetroAchievements sign-in (Settings; off by default, user name + Web API key in Credential Manager) adds RA progress for ROM games matched by RetroAchievements hash (cartridge consoles; disc images and archives not yet) to this tab and the game detail page; signed out nothing changes and nothing is requested. New unlocks post a notification after a return from a game or a rescan (M85: offline per-game snapshot, first sight of a game seeds silently, never posted twice) | M78, M85, M97 | `lib/core/steam_achievements.dart`, `lib/ui/achievements_view.dart`, `lib/ui/game_detail_page.dart`, `lib/core/retro_service.dart` |
| Friends | **missing (online)** — the slide-over and dock tab are chrome only | — | `lib/ui/friends_panel.dart`, `lib/ui/friends_view.dart` |
| Settings | done for Windows needs — fullscreen, borderless, return on exit, music / Home music / Custom music / clicks / volume, Swap A/B and X/Y, Right stick pages, Motion (page transition, animate heroes, art settle), Display (button hints, system status), RetroAchievements sign-in (optional, M97), per-store scans, ROM folders (several, M94), start at sign-in, Show Jump back in, Show hidden games, clear Recents / recent searches, Run setup again | M62, M67, M69, M76, M80, M82, M91, M92, M93, M94, M95, M96, M97 | `lib/ui/settings_stub.dart` |
| Store / ROM import | done — Steam, Start Menu, ROM folders, Epic, GOG, Ubisoft, EA, Battle.net, Xbox; Rescan all off the UI thread; empty-library rescan hardened (M60 gates) | M60, M63, M66, M94 | `lib/platform/*_library.dart`, `lib/core/library_controller.dart` |
| Linked game library folders (iiSU Settings → Library: "Add game library folder") | done — Settings → ROM folders lists every linked folder (up to 8; e.g. internal drive + microSD card); "Add ROM folder" opens a controller folder browser over Settings (D-pad / A opens or adds / B or Esc goes up; a duplicate or nested folder is refused with the reason) and scans at once; one ROM scan walks every folder; Remove asks for a second press naming the games that leave with the folder, then removes only those (files untouched). Before M94 there was one ROM folder, picked with the Windows dialog (not controller-usable). Physical-controller check on the Ally is record-only | M94 | `lib/core/rom_folders.dart`, `lib/ui/rom_folder_browser.dart`, `lib/ui/settings_stub.dart`, `lib/core/library_controller.dart` |
| Menu music + UI sounds | done — ten-track playlist, duck on launch / focus loss; Settings "Home music" (iiSU Settings → Audio home music): Shuffle (random start, then in order) or one track that plays at once and loops, saved for the next start (M90). Settings "Custom music" (iiSU "Add Custom Music"): a D-pad file browser (Music / Downloads / home / drives; A opens / picks, B goes up) loops the user's own audio file, saved for the next start; a missing or unplayable file falls back to the playlist (M92) | before M60; M90; M92 | `lib/core/menu_music.dart`, `lib/core/home_music.dart`, `lib/core/custom_music.dart`, `lib/ui/custom_music_picker.dart`, `lib/core/ui_clicks.dart`, `lib/ui/settings_stub.dart` |
| Sleep / resume | done — suspend flushes state off the UI thread; resume heals focus, reclaims the foreground from the desktop (never from a game), re-polls XInput, restores music, rescans quietly only when stale | M74 | `lib/core/power_resume.dart`, `windows/runner/homedeck_win32.cpp` |
| First-run setup (theme, layout, stores, ROM folder, scan, pins, sign-in) | done — controller-driven; "Pick your look" with a live preview and "Emulator ROMs" with a D-pad folder browser (M81); Settings "Run setup again" | M69, M81 | `lib/ui/first_run_setup.dart`, `lib/core/first_run.dart` |
| Start as the default home (launch at sign-in) | done | M62 | `lib/core/autostart.dart` |
| Default launch page (iiSU Settings → General) | done — Settings "Start on" Home / Library; a fresh start (or sign-in) opens on the Library root with focus on the first folder; never switches tabs mid-session, resume keeps the tab, setup ends on Home | M89 | `lib/core/start_page.dart`, `lib/ui/settings_stub.dart`, `lib/ui/home_screen.dart` |
| Stability under fast navigation | hardened (M84) — a rare AMD driver crash (`amdxx64.dll` +0x9d215) during quick focus moves over art: bounded art decodes, ≤2 concurrent decodes, hero / portrait swaps after focus settles with one fading layer, opt-in `--renderer=skia`; a 3-minute art stress in CI and a ≥20-minute real-profile stress on the Ally. Root cause unconfirmed until the Ally dump is symbolized | M77, M84 | `lib/core/art_file_image.dart`, `lib/ui/settled_art.dart`, `tool/windows_art_stress_smoke.ps1` |
| CI coverage | every feature above has a Windows smoke in `ci.yml` driven by UIA peers and the runner key hook, with WM_NULL hang probes; recurring flakes fixed (#80), scan-trace isolated per test (#89) | #80, #89 | `.github/workflows/ci.yml`, `tool/windows_*_smoke.ps1` |

## Closed gaps

The M64 ranked list, with where each one closed:

1. Console folders stopped at 9 games (and the Library root at 14
   folders): **M64**.
2. Hero and cover art were placeholders: **M65** (local art), **M77**
   (Manage Media for any game, including Epic).
3. Recents were never recorded: **M67**, plus Jump back in on Home
   (**M76**).
4. No game detail page: **M68**; per-game settings **M82**.
5. No first-run setup: **M69**; look and ROM steps **M81**.
6. Appearance panels were stubs: **M71**; Carousel / XMB layouts **M75**.
7. Search had no D-pad selection or on-screen keyboard: **M70**; fuzzy
   ranking and recent searches **M80**; collections as results and store /
   platform filters **M87**.
8. No collections: **M73**.
9. No explicit sleep / resume handling: **M74**.
10. (Added after M64) Launches stalled the UI thread on Steam / store
    URIs: **M72**. Home could only be rearranged through the tile menu:
    **M79** (edit mode). The bell was empty: **M83** (local
    notifications). Achievement unlocks did not reach the bell: **M85**.
    Collections could not be pinned to Home or reordered: **M86**.

### Library focus follow-up (December 2026)

The offline navigation audit on `origin/main` at `ca89408` reproduced a
launch-safety gap despite the feature-level completion above: open a
Library folder, press Back, deliver a delayed accessibility-focus callback
from a departed game, then press A. The root folder kept Flutter focus,
but its model selection became the unseen game and A launched it. A widget
regression failed with one launch instead of zero. A late page-one callback
could also undo paging, and departed root callbacks could overwrite a new
root selection after a tab round trip.

The follow-up scopes Library focus to its source folder / grouping, checks
that the target belongs to the currently visible page, and ignores callbacks
whose source tile has detached. Widget coverage includes events before the
transition frame, after detachment, after reopening the same folder / page,
and fresh accessibility focus that must still select normally. Physical
device validation remains deferred; use
[`proof/library-focus-checklist.md`](proof/library-focus-checklist.md).
Search #94, SteamGridDB #97, delivered Pencil work, and network features
were excluded from this audit.

Independent review found a further shared-game case: Alpha and Beta
collections with the same games in the same cells could keep an old Alpha
tile alive through Alpha → Beta → Alpha. The original callback then became
valid again and could select the wrong game. A regression reproduced
`app-4` selected instead of `app-1`; each folder / grouping now owns a
separate interior lifetime. The regression also checks deliberate launches
of the restored selection and a fresh intentional accessibility selection,
using only the fake adapter. The root Add regression now checks the fake
picker on Windows and the Add sheet on other hosts.

A recheck also reproduced B then A before the next rendered frame: the
same folder subtree could survive and its retained callback could revive.
Library navigation now invalidates a callback generation synchronously on
tab / folder / grouping assignments and page transitions, including
same-value origin restores. Permanent controls cover no callback, stale
callbacks before and after redraw, fresh intentional focus and fake launch
targets, plus a same-frame page round trip. A rendered subtree replacement
is no longer required to invalidate the previous navigation lifetime.

### Carousel focus follow-up (December 2026)

The offline follow-up on `main` at `c7991bf` reproduced the same unseen-game
launch through Carousel: retain a Tile 3 accessibility-focus callback,
switch to Library root, render, deliver the callback, then press A. The
fake adapter launched Tile 3 while the root was visible. An old Carousel
callback could also override selection after returning Home. Standard and
XMB rejected the same departed callback.

Carousel now scopes focus to its Home visit, rendered overlay lifetime,
library state and current pins. Old callbacks cannot revive across tab,
layout, overlay or pin changes; fresh accessibility focus, one-tap launches
and Pencil remain covered. Independent review additionally reproduced a
pre-edit callback reviving after Pencil editing ended through B or Done
with unchanged pins. A monotonic edit epoch now retires callbacks across
both edit transitions; no-injection and fresh-focus controls retain their
intended fake launch targets. With M89 "Start on: Library", Carousel is
first built mid-session; a callback from that first Home visit is rejected at
the Library root and on a return visit, while fresh focus still selects.
These are injected widget regressions with fake launch targets, not native
UIA or physical controller qualification. The separate, unrun keyboard + UIA
device checks are in
[`proof/carousel-focus-checklist.md`](proof/carousel-focus-checklist.md).

## Remaining gaps (ranked)

Ranked by how much each one blocks "feels like iiSU on an Ally X". All of
the offline gaps from the M64 audit are closed; what is left is either
waiting on the owner or needs the network.

1. **Physical controller checks — deferred by the owner.** CI and the
   Ally harness drive every flow through UIA peers, SendKeys and the
   runner hook; the gamepad paths are covered by widget tests. A hands-on
   pass with the Ally X's own buttons (A / B / X / Y, LB / RB, the
   D-pad's repeat feel, Start / View) is still owed per checklist.
2. **AMD driver crash — hardened, unconfirmed (M84).** Three Ally crashes
   inside `amdxx64.dll` during fast focus moves. M84 bounds and throttles
   art and crossfades. It stays open until the ≥20-minute Ally stress
   passes and the minidump stack is read. If it still crashes, the opt-in
   Skia renderer is the A/B.
3. **Small offline polish — closed.** Pinning a collection to Home and
   reordering games inside one closed in **M86**; collections and store /
   platform filters in Search closed in **M87**. iiSU's "Default launch
   page" setting (found on a re-read of the iiSU study) closed in **M89**.
   The study's "expose a music picker" (§2 item 11; iiSU Settings → Audio
   home music) closed in **M90**.
4. **Smaller iiSU settings not built (offline, low).** From the same
   Settings re-read, ranked by how often a handheld user would notice:
   Input "Swap A/B and X/Y" closed in **M91**: it changes
   every controller press, so it was ranked first of the three for a
   handheld whose printed layout (Xbox) differs from the Nintendo-style
   layout many iiSU users expect. Input "right stick: Scroll" (not on the
   first list; found on a re-read of the study's Input settings) closed in
   **M93**: without it a controller user had no page jump on a large
   library. "Add Custom Music" closed in **M92** (Settings "Custom music":
   a controller file browser and file-backed playback with a playlist
   fallback). Library "Add game library folder" (several linked ROM
   folders, found on a re-read of the study's Library settings) closed in
   **M94**: ROMs on a second drive (an Ally X microSD card) could not
   reach the Library, and the only folder picker was the Windows dialog.
   The Motion page (page transition, animate heroes, asset settle delay)
   closed in **M95**; its defaults keep the old fixed values, so it
   changes nothing until the user picks a value. No offline iiSU setting
   of real value is left from the study: the rest of its Settings pages
   are online (RetroAchievements popup, scraping, Friends), Android-only
   (dual-screen swap, the Wi-Fi / Bluetooth rail), or small. The display
   toggles (button hints, system status) closed in **M96** (Settings →
   Display; both default to on, and hiding either never moves the rest of
   the chrome). Left: "Find a setting" over a one-page Settings panel, and
   UI haptics (XInput rumble on focus moves —
   felt rather than seen, and only checkable in the owner's deferred
   physical-controller pass).

### Collections text scaling follow-up (December 2026)

Small offline follow-up: the Collections picker now re-reveals its selected row
when live system text scaling changes, in addition to navigation and window
resize. The widget regression fails on `6dd8b9e`; Ally geometry gates remain
unrun in [`proof/m73-ally-checklist.md`](proof/m73-ally-checklist.md).

### Recents viewport follow-up (December 2026)

The offline geometry audit on `d2f5c37` reproduced a selected Recents row
clipped with an injected lower initial selection, after window shrink, and
after live text scaling. Ordinary HomeScreen open/reopen resets to row 01;
retaining a lower selection on reopen was an incorrect spec expectation.
Recents now reveals the current selection after layout on those changes as well as
navigation. Three widget regressions fail on that main tip; each also checks
that revealing never launches and a single row tap launches once.
Corrected-head Ally geometry revalidation remains required in
[`proof/m67-ally-checklist.md`](proof/m67-ally-checklist.md).

Native follow-up on PR #113 (`e0a7817`) found transient row-20 clipping
during 96-DPI growth, recovering about one second later. Selection bounds
are now clamped during viewport layout; a per-frame regression with
synthetic transient scroll state fails on that head and passes with the
correction. Device revalidation remains required by the M67 checklist.

### Online (out of scope while HomeDeck stays offline)

- **Friends** — presence, chat and invites need an account service; the
  panel and dock tab stay chrome.
- **Online notifications** — friend activity, store sales, updates. M83's
  panel takes only events HomeDeck itself saw.
- **Online art scraper** — SteamGridDB-style lookup needs an API key and
  network; local art (M65) and Manage Media (M77) cover it offline.
- **RetroAchievements** — now an optional, read-only sign-in (M97,
  owner-approved 2026-12-27): off by default; signed out HomeDeck makes no
  request. Still out: the in-game unlock popup (that is the emulator's
  rcheevos integration), disc / archive hash rules, and password login
  (RetroAchievements' Connect API is for emulators only).
- **Steam page unlock times** — HomeDeck shows the unlock times Steam
  keeps on the device (M78); after a re-sync the Steam page can show a
  different time (server data via the Web API, key + network).

## Milestone index

One line per milestone that moved a row above; details are in
`docs/DECISIONS.md` and each `docs/proof/m<NN>-ally-checklist.md`.

| Milestone | What it closed |
| --- | --- |
| M60 / M66 | empty-library Rescan all populates (Epic-first, deterministic kick with ack); the four M60 gates |
| M62 | start at Windows sign-in |
| M63 | store scans off the UI thread |
| M64 | Library root and folders page through every game; this audit |
| M65 | local hero / cover art |
| M67 | Recents drawer |
| M68 | full-screen game detail page |
| M69 | first-run setup |
| M70 | Global Search with D-pad and on-screen keyboard |
| M71 | Appearance panels take effect |
| M72 | launches off the UI thread |
| M73 | Collections |
| M74 | sleep / resume |
| M75 | Carousel and XMB Home layouts |
| M76 | Jump back in on Home |
| M77 | Manage Media (per-game art) |
| M79 | Home edit mode (pencil) |
| M80 | fuzzy search and recent searches |
| M81 | first-run look and ROM folder steps |
| M82 | per-game settings |
| M83 | local Notifications; this refresh |
| M84 | art / texture lifetime hardening against the AMD driver crash; art stress harness |
| #80, #89 | CI: Windows smoke flakes, per-test scan-trace file |
| M78 (#85) | Steam achievements (offline) |
| M85 | achievement-unlocked notifications (offline snapshot diff) |
| M86 | pin a collection to Home (second Home slot kind); reorder games inside a collection |
| M87 | collections as Search results; store / platform filters in Search |
| M89 | Settings "Start on" (default launch page: Home / Library) |
| M90 | Settings "Home music" (Shuffle or one looped track; iiSU home music) |
| M91 | Settings "Swap A/B and X/Y" (controller face buttons; iiSU Input) |
| M92 | Settings "Custom music" (a user audio file as looped home music; controller file browser; iiSU Add Custom Music) |
| M93 | right stick turns Library / Home pages; Settings "Right stick pages" (iiSU Input right stick Scroll) |
| M94 | Settings "ROM folders": several linked ROM folders with a controller folder browser (iiSU Library "Add game library folder") |
| M95 | Settings "Motion": page transition Off / Slide / Pop, animate heroes, art settle (iiSU Appearance → Motion) |
| M96 | Settings "Display": Button hints and System status (iiSU Appearance "Button Hints", "Show System Status") |
| M97 | optional RetroAchievements sign-in (Settings; Web API key in Credential Manager; RA progress for hash-matched ROM games on Trophies and game detail; signed out = no requests) |

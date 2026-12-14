# iiSU parity gap audit (M64)

Baseline: `main` @ `134f23f` (M63). The question for each row is "does this
feel like iiSU on a ROG Ally X, driven only by the controller, on a real
library (dozens to hundreds of titles)?"

Sources: our own iiSU study on a Retroid Pocket 5
(`docs/research/iisu-findings.md`, iiSU 0.0.7.4), the public README at
[github.com/iisu-network/iiSU](https://github.com/iisu-network/iiSU), and the
release notes for
[Alpha 0.0.7.4](https://iisu.network/news/iisu-alpha-0-0-7-4-mizu-and-media)
and [Alpha 0.0.7.5](https://github.com/iisu-network/iiSU/releases/tag/0.0.7.5).

Status: **done** = works like iiSU for a controller user. **partial** = the
surface exists but a controller user hits a wall or a placeholder.
**missing** = no user-facing feature.

## Feature table

| iiSU feature | HomeDeck status | Where |
| --- | --- | --- |
| Console-style Home: paged WiiSU desktop, pinned tiles, now-playing widget, page dots, neighbour peeks | done | `lib/ui/home_pager.dart`, `lib/ui/home_grid.dart`, `lib/ui/now_playing_tile.dart` |
| Library root: 5×3 grid of console / store folders (By console / By app) | done (≤14 folders; more are cut off, same root cause as the next row) | `lib/ui/library_view.dart` `_FolderGrid` |
| Console folder: 3-column game grid that scrolls through every game | **partial, blocker** — only the first 9 games (3×3) are drawn. D-pad focus walks the full list, so focus moves onto tiles that are not on screen and A launches a game the user cannot see | `lib/ui/library_view.dart` `FolderInterior._tile`, `lib/ui/home_screen.dart` `_moveSelection` |
| Hero / cover art (full-bleed hero of the focused game, box-art tiles) | done for local art (M65): Steam (`librarycache`, both layouts, plus custom grids), GOG Galaxy webcache, a user `art\<slug>\` override, exe icons, placeholder fallback. Home and folder backdrops show the hero with a crossfade. Tiles and the folder portrait show box art. Heroes toggles soft/sharp. M77 adds a controller browser for per-slot custom cover/hero/logo/icon art, including Epic, with live refresh and reset. Online scraping remains deferred | `lib/core/game_art.dart`, `lib/core/game_art_cache.dart`, `lib/ui/app_tile.dart`, `lib/ui/menu_chrome.dart` `ArtBackdrop`, `lib/ui/library_view.dart` `_HeroPortrait` |
| Game detail page (Details / − menu: art, Manage Media, Settings, achievements, Add to home) | done for the core page (M68): full-screen page with hero backdrop and cover, source and platform, install path, last played and play time (Steam), Play / Pin / Remove / Back on the D-pad; B returns to the same tile and page. M77 adds per-game Manage Media with a controller image browser. M82 adds per-game Game settings (from the page or the tile menu): rename on the on-screen keyboard (reset to the store name), hide from Home / Library / Search (Settings → Show hidden games to find them), move to another store / console folder, and launch options — arguments, working folder and a start-maximized hint for .exe / .lnk / ROM games, Steam launch options via `steam://run/<id>//<args>/`, read-only "Set in <store>" for other stores — all live everywhere, persisted in `library.json` and kept by rescans. Remaining gap: achievements | `lib/ui/game_detail_page.dart`, `lib/core/game_detail_info.dart`, `lib/ui/manage_media_panel.dart`, `lib/core/game_settings.dart`, `lib/ui/game_settings_panel.dart` |
| Launch + return to home (music ducks, fullscreen, back to launcher on exit) | done — native ShellExecute, fullscreen on launch, restore when a tracked `.exe`/`.lnk` exits. Store URIs (`steam://`) are not waited on | `lib/platform/windows_adapter.dart`, `windows/runner/homedeck_win32.cpp` |
| Controller-only navigation everywhere | partial — D-pad / A / B / LB / RB / Start / Back drive Home, Library, dock and overlays through XInput, and Global Search has an on-screen keyboard (M70). Gaps: folder grids (above) | `lib/core/gamepad.dart`, `lib/platform/windows_xinput.dart`, `lib/ui/search_sheet.dart` |
| Themes / appearance (theme editor, layout Standard/Carousel/XMB, fonts, glass blur, selection gradient, heroes, platform icons, background opacity, dynamic borders) | done (M71, layouts M75) — theme presets and accent / background / text colours, bundled fonts, glass blur on/off and strength, selection ring style and colours, background dim, dynamic borders from the focused game's art, platform badges and heroes all apply live, persist and survive relaunch. Layout: Standard (paged grid), Carousel (one row of big covers) and XMB (category row and list) can all be picked and change Home only; Library is the same in every layout | `lib/ui/appearance_panel.dart`, `lib/core/appearance.dart`, `lib/core/border_colors.dart`, `lib/core/models/appearance_prefs.dart`, `lib/core/home_layouts.dart`, `lib/ui/carousel_home.dart`, `lib/ui/xmb_home.dart` |
| Global search (Y) | done (M70) — on-screen keyboard on the D-pad (A / X / Y / B), physical typing, debounced filtering that ignores case and punctuation, D-pad / LB-RB through games and folders with cover art, A launches or opens the folder, `-` opens the detail page, B hides the keyboard then closes Search back on the same tile. M80: typo-tolerant ranking (a missing, extra, wrong or swapped letter; initials; word starts; accents folded) with exact / prefix matches always first; the last 8 queries that led to a launch, folder or detail page show when Search opens empty (D-pad, A re-runs, X removes, Settings clears, persisted); an accent row on the on-screen keyboard and any-letter physical typing. Gaps: collections are not search results; no search by store / platform | `lib/ui/search_sheet.dart`, `lib/core/global_search.dart`, `lib/core/search_history.dart` |
| Favorites (Add to home page) | done — Add to Home / Remove from Home, bare H. M79: a pencil on the Home top bar opens Home edit mode (pick up / carry across pages / drop, remove, add / remove empty pages, Manage Media, Layout) | `lib/ui/tile_menu.dart`, `lib/core/library_controller.dart`, `lib/ui/home_edit_bar.dart` |
| Collections | done (M73) — named collections as Library folders after the store / console folders, with box-art covers. Add from the detail page or the tile menu (now D-pad navigable), new / rename on the on-screen keyboard, Delete takes a game out after a confirm, delete with a confirm, persisted in `collections.json`; games that leave the library drop out. Gaps: a collection cannot be pinned to Home yet (deferred: Home slots hold app ids only, so it needs a second slot kind), no reordering inside a collection, collections are not search results | `lib/core/collections.dart`, `lib/ui/collection_sheets.dart`, `lib/ui/library_view.dart` |
| Recents / app drawer | done (M67) — every launch is recorded and persisted. The drawer (D / menu) lists the last 20, most recent first, with cover art. It is D-pad navigable, A relaunches, and Settings can clear it. Home page 0 has a "Jump back in" strip of the last five (M76): cover art, last played, Up from the top row, A relaunches, `-` details, B back to the tile; Settings "Show Jump back in" hides it | `lib/core/recents.dart`, `lib/ui/recents_panel.dart`, `lib/ui/jump_back_strip.dart` |
| Achievements (Trophies tab), Friends, Notifications | partial — chrome and panels exist; data is empty / placeholder | `lib/ui/achievements_view.dart`, `friends_panel.dart`, `notifications_panel.dart` |
| Settings | done for Windows needs — fullscreen, borderless, restore on exit, music / clicks / volume, per-store scans, ROM folder, start at sign-in (M62) | `lib/ui/settings_stub.dart` |
| Store / ROM import | done — Steam, Start Menu, ROM folder, Epic, GOG, Ubisoft, EA, Battle.net, Xbox; Rescan all off the UI thread (M63) | `lib/platform/*_library.dart`, `lib/core/library_controller.dart` |
| Menu music + UI sounds | done — ten-track playlist, duck on launch / focus loss | `lib/core/menu_music.dart`, `lib/core/ui_clicks.dart` |
| Sleep / resume | done (M74) — `WM_POWERBROADCAST` and console display off / on reach Dart; suspend flushes library / Recents / prefs off the UI thread and pauses music; resume heals the focus ring onto the last tile, reclaims the foreground from the desktop (never from a game), re-fits fullscreen, re-polls XInput, restores music, and re-scans quietly only when the last scan is over 10 minutes old | `windows/runner/homedeck_win32.cpp`, `lib/core/power_resume.dart`, `lib/app.dart` |
| First-run setup (onboarding: theme, ROM folder, scan, shortcuts) | done (M69, M81) — controller-driven setup on first launch: theme preset and Home layout with a live preview (M81), pick stores (detected ones ticked), "Do you have emulator ROMs?" with a controller folder browser (or the Windows dialog) and a ROM count (M81), scan with progress (ROM folder included), pin games with cover art, start at sign-in (default off). Settings "Run setup again" | `lib/ui/first_run_setup.dart`, `lib/core/first_run.dart` |
| Start as the default home (launch at sign-in) | done (M62) | `lib/core/autostart.dart`, `windows/runner/homedeck_win32.cpp` |

Previously out-of-scope stubs, rechecked on `134f23f`: **game hero art is
still a stub** (gradient + initial) and **every Appearance panel is still a
stub**. M65 replaced the hero stub with real local art and made Heroes
control it. M71 made the rest of the Appearance panels take effect.

## Ranked gaps

Ranked by how much each one blocks "feels like iiSU on an Ally X". A gap
that stops a user reaching their games ranks above one that only looks
plainer than iiSU.

1. **Console folders stop at 9 games.** On a real library (Steam, Start
   Menu, ROMs) most games are invisible, focus walks onto hidden tiles, and A
   launches a game that is not on screen (the exact iiSU bug our study said
   to avoid). The Library root has the same cap at 14 folders. Nothing else
   matters if the games cannot be reached.
2. **Hero and cover art are placeholders.** iiSU's identity is the
   full-bleed hero and box-art grid; HomeDeck shows initials on colour.
   Local store art (Steam `appcache/librarycache`, Epic/GOG manifests) would
   give real art with no scraper or network.
3. **Recents are never recorded.** The app drawer and "jump back in" flow
   are empty, so the second-most-common launcher action (relaunch the last
   game) needs a trip through Library. *Closed by M67 (below).*
4. **No game detail page.** Details is a small action card: no art, no
   last played, no per-game launch options. iiSU's − menu is a full page.
5. **No first-run setup.** A new Ally user lands on empty Home and has to
   find Rescan all. iiSU's onboarding picks theme, ROM folder and runs the
   first scan. (Closed by M69, below.)

Further down: Appearance panels are all stubs (6, closed by M71; the
Carousel / XMB layouts by M75), Global Search has no D-pad selection or on-screen
keyboard (7, closed by M70), no collections (8, closed by M73),
sleep/resume has no explicit resume handling (9, closed by M74).

## M64 build

M64 closes gap 1: Library folders and the Library root page through every
title with the D-pad, with a visible page indicator and native UIA peers for
the Ally harness. See `docs/DECISIONS.md` ("M64-core") and
`docs/proof/m64-ally-checklist.md`.

## M65 build

M65 closes gap 2 for local art. Steam and GOG Galaxy art (and a per-game
user override) show on Home and Library tiles. The focused game's hero sits
behind Home and folder grids with a crossfade. A `game-art-state` UIA peer
reports the source for the Ally harness. Resolution and decoding stay off
the UI thread. Epic has no local art source and keeps the icon or the
placeholder. See `docs/DECISIONS.md` ("M65-core") and
`docs/proof/m65-ally-checklist.md`.

## M67 build

M67 closes gap 3. Launches from Home, Library, folders, search and the
drawer are recorded with a timestamp, plus the session end when the runner
tracks the game process. They are kept in `recents.json`, written off the
UI thread. The Recents drawer lists the last 20 with cover art and
relaunches through the same path. Games that leave the library drop out.
`recents-open` and `recents-state` UIA peers serve the Ally harness. See
`docs/DECISIONS.md` ("M67-core") and `docs/proof/m67-ally-checklist.md`.

## M68 build

M68 closes gap 4 for the core page. Details (Select / View or `-`) on a
game opens a full-screen page with the M65 hero and cover, source,
platform, install path, last played and total play time, and Play,
Pin / Unpin Home, Remove and Back on the D-pad. B returns to the exact tile
and page. Native `game-detail-*` UIA peers drive it in CI and on the Ally.
See `docs/DECISIONS.md` ("M68-core") and `docs/proof/m68-ally-checklist.md`.

## M69 build

M69 closes gap 5. A fresh profile opens a controller-driven setup instead of
empty Home: welcome, stores (detected ones ticked), the scan with progress
(same off-thread import pipeline as Rescan all), pin games with cover art,
and start at sign-in (default off). It never shows again unless Settings
"Run setup again" is used. Harnesses that start from a deleted AppData pass
`--skip-first-run` or `HOMEDECK_SKIP_FIRST_RUN=1`. Native UIA peers
(`setup-state`, `setup-next`, `setup-back`, `setup-skip`,
`settings-run-setup`) drive it from the Ally harness. See
`docs/DECISIONS.md` ("M69-core") and `docs/proof/m69-ally-checklist.md`.

## M70 build

M70 closes gap 7. Search (Y) opens with an on-screen keyboard when a
controller is used (letters, digits, space, delete, clear, done on the
D-pad and A / X / Y), and a physical keyboard types into it on Windows too
(the runner hook no longer turns those letters into scans while Search is
open). Filtering is debounced and runs on an index built once per open.
D-pad and LB / RB move through games and folders with cover art. A
launches a game or opens a folder, `-` opens the M68 detail page, and B
hides the keyboard, then closes Search back on the tile that had focus.
Native `search-*` UIA peers drive it in CI and on the Ally. See
`docs/DECISIONS.md` ("M70-core") and `docs/proof/m70-ally-checklist.md`.

## M71 build

M71 closes gap 6 except for layouts. The Appearance panels now change the
screen live, persist in `library.json` and survive relaunch: theme presets
and colours, bundled fonts (Cal Sans, Nunito), glass blur (capped strength,
one shared backdrop filter), selection ring style and colours, background
dim, dynamic borders (ring colour sampled from the focused game's art off
the UI thread) and platform badges. Layout stays Standard; Carousel and XMB
show as "Coming soon". Native `appearance-*` UIA peers drive it in CI and on
the Ally. See `docs/DECISIONS.md` ("M71-core") and
`docs/proof/m71-ally-checklist.md`.

## M73 build

M73 closes gap 8. Collections are named sets of games shown as their own
Library folders after the store and console folders, with the box art of
their games on the tile. From a game's detail page, "Add to collection"
and the tile menu's "Add to collection" (the tile menu now walks its rows
on the D-pad) open a picker: New collection (named on the M70 on-screen
keyboard, or the default "Collection 1" with one A) or any existing
collection (A again asks to take the game out). Inside a collection A
launches through the same path, `-` opens the detail page, B returns to
the same tile and Delete asks, then takes the game out. `-` on a
collection folder renames or deletes it. They persist in
`collections.json`, written off the UI thread, and games that leave the
library drop out. The old Home "New Collection" row (an empty Home page)
is now "New Home page". Pinning a collection to Home stays deferred: Home
slots hold app ids only, so it needs a second slot kind with its own tile,
launch and reorder rules (follow-up). Native `collection-*` and
`tile-menu-state` UIA peers drive it in CI and on the Ally. See
`docs/DECISIONS.md` ("M73-core") and `docs/proof/m73-ally-checklist.md`.

## M74 build

M74 closes gap 9. The runner handles `WM_POWERBROADCAST` (suspend,
resume automatic / suspend) and the console display state, folds each wake
into one suspend and one resume, and tells Dart. Suspend flushes library,
Recents and prefs off the UI thread and pauses the music. Resume with
HomeDeck in front re-takes the foreground from the desktop (never from a
game or the lock screen), heals the focus ring onto the last focused tile,
re-fits fullscreen, re-polls XInput and fades the music back; with a game
in front it changes nothing and the music stays ducked. A debounced
background re-scan runs only if the last scan is over 10 minutes old, with
no busy chrome and never over the M60 empty library. A `power-state` UIA
peer and a CI-only `HOMEDECK_POWER_TEST` hook drive it in CI. See
`docs/DECISIONS.md` ("M74-core") and `docs/proof/m74-ally-checklist.md`.

## M75 build

M75 closes the last part of gap 6: Appearance > Layout offers Standard,
Carousel and XMB. All three can be picked, apply live, persist and survive
relaunch. Carousel shows the pinned games as one row of large covers with
the focused one centred and its hero behind it; the D-pad moves, LB / RB
jump five and the row stops at the ends. XMB is a cross of categories (Home
pins, Recents, each Library folder, Settings) and the focused category's
list with cover thumbnails; Left / Right change category, Up / Down move,
B backs out. Both reuse the launch path, Recents, detail page, tile menu,
Search and M71 ring styles, and a switch keeps the focused game. The M76
Jump back in strip sits above the Carousel row (Up enters it); XMB uses
its Recents column instead. Layouts change Home only. `home-layout-state` and `appearance-layout-*` UIA peers
drive it in CI and on the Ally. See `docs/DECISIONS.md` ("M75-core") and
`docs/proof/m75-ally-checklist.md`.

## M76 build

M76 puts Recents on Home. Page 0 shows a "Jump back in" strip above the
grid with the last five played games, most recent first and larger, each
with cover art and when it was last played. Up from the top row (or Now
Playing) enters it, Left / Right move, A relaunches through the M72 launch
path, `-` opens the detail page, and Down or B return to the same grid
tile. It updates live after a launch, follows Clear Recents and library
removals, hides while Recents is empty, and Settings "Show Jump back in"
turns it off. `jump-back-state` / `jump-back-item-<i>` UIA peers drive it
in CI and on the Ally. See `docs/DECISIONS.md` ("M76-core") and
`docs/proof/m76-ally-checklist.md`.

## M77 build

Manage Media is now a per-game editor on Details and the Library game menu.
Cover, hero, logo and icon each show their source, accept a local image through
a controller thumbnail browser, and reset independently to the resolved default.
Epic games can receive real cover/hero artwork without a restart. Pictures,
Downloads and recent folders are available with LB/RB. Import and listing run
off the UI thread; every art consumer refreshes after replacement.
Online artwork lookup remains a later opt-in requiring an API key.
See docs/proof/m77-ally-checklist.md and DECISIONS (M77-core).

## M79 build

Home is now edited from a pencil on the Home top bar (owner request). Up
from the top row (or the Jump back in strip) moves onto it, Left / Right
reach the bell, A turns edit mode on: tiles get an outline, A picks one up,
the D-pad and LB / RB carry it within and across pages, A drops and B puts
it back. An edit bar (and X) removes the focused tile from Home, opens
Manage Media for it, adds a page or removes an empty one (added pages now
persist), and changes the layout. B, Done or the pencil leave. Edit mode
never launches: the runner consumes Enter while it is on. Tile menu Move
now enters edit mode with the tile picked up. Carousel / XMB show the pencil
with Remove / Media / Layout only. `home-edit-*` UIA peers drive it in CI and
on the Ally. See `docs/DECISIONS.md` ("M79-core") and
`docs/proof/m79-ally-checklist.md`.

## M80 build

Global Search (Y) forgives typos. Titles are ranked exact, prefix, word
start, initials ("boi" → The Binding of Isaac), contains, then fuzzy (one
typo for 4–8 letters, two from 9: "armelo", "kindom", "thronfall",
"bindng isaac"); an exact or prefix hit is never below a fuzzy one, and
accents are folded both ways ("pokemon" ↔ "Pokémon"). It stays a cheap
per-keystroke scan (well under 1ms per keystroke for 1000 titles on a dev
machine). When Search opens with an empty query it lists the last 8 queries
that led to a launch, an opened folder or a detail page: D-pad / LB-RB move,
A re-runs one, X or the row's × removes it, Settings → Clear recent
searches empties the list; they persist in `search_history.json`. The
on-screen keyboard gains an accent row (é è ê ë à á â ä ö ü ñ ç) below
Space / ⌫ / Clear / Done, and physical keys type any letter (AZERTY é on the
2 key, ñ, ç, AltGr letters). See `docs/DECISIONS.md` ("M80-core") and
`docs/proof/m80-ally-checklist.md`.

## M81 build

First-run setup gains iiSU's two missing onboarding steps. After Welcome,
"Pick your look" sets the theme preset (the five M71 presets) and the Home
layout (Standard / Carousel / XMB) with Left / Right; the whole setup screen
repaints in the theme at once and a small sketch shows the layout. Before
the scan, "Emulator ROMs" asks whether there is a ROM folder (No by
default); Yes opens a D-pad folder browser (drives, home, Documents,
Downloads; A opens, B goes up, "Use this folder" picks), and on Windows the
folder dialog is an extra row. The step shows how many ROM files it found
and the scan includes the folder. Both steps start on Next, so pressing A
through setup keeps today's defaults. Choices are saved by Next on their
step and match Appearance and Settings after. `setup-theme-next`,
`setup-layout-next` and `setup-rom-*` UIA peers drive it in CI and on the
Ally. See `docs/DECISIONS.md` ("M81-core") and
`docs/proof/m81-ally-checklist.md`.

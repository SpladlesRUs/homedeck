import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/display_toggles.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/core/retro_service.dart' show kRetroSettingsHint;
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/core/window_mode.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/face_button_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Key, Semantics identifier, and native UIA AutomationId of the
/// "Start HomeDeck at sign-in" toggle.
const String kSettingsAutostartId = 'settings-autostart';

/// Label of the autostart toggle (also the native peer's UIA Name).
const String kSettingsAutostartLabel = 'Start HomeDeck at sign-in';

/// Settings: window chrome, audio, Steam / Start Menu / ROM / Epic / GOG /
/// Ubisoft / EA / Battle.net / Xbox scan, open questions.
class SettingsStub extends StatelessWidget {
  const SettingsStub({
    super.key,
    required this.windowMode,
    required this.scale,
    required this.onClose,
    required this.onToggleFullscreen,
    required this.onToggleBorderless,
    this.fullscreenOnLaunch = true,
    this.onFullscreenOnLaunch,
    this.restoreOnExit = true,
    this.onRestoreOnExit,
    this.startAtSignIn = false,
    this.onStartAtSignIn,
    this.startPage = kStartPageHome,
    this.onStartPage,
    this.onRunSetup,
    this.musicEnabled = true,
    this.homeTrack = kHomeMusicShuffle,
    this.onHomeTrack,
    this.customMusic,
    this.onCustomMusic,
    this.revealRequest,
    this.musicVolume = 0.35,
    this.uiClicksEnabled = true,
    this.swapFaceButtons = false,
    this.onSwapFaceButtons,
    this.rightStickPaging = true,
    this.onRightStickPaging,
    this.pageTransition = kPageTransitionOff,
    this.onPageTransition,
    this.animateHeroes = true,
    this.onAnimateHeroes,
    this.artSettle = kArtSettleStandard,
    this.onArtSettle,
    this.showButtonHints = true,
    this.onShowButtonHints,
    this.showSystemStatus = true,
    this.onShowSystemStatus,
    this.onRetroAction,
    this.retroSignedIn = false,
    this.retroUserName,
    this.retroBusy = false,
    this.retroSignOutArmed = false,
    this.retroMessage,
    this.onRetroFocusLost,
    this.retroFocusNode,

    this.autoArtwork = false,
    this.onAutoArtwork,
    this.onRunAutoArt,
    this.autoArtSummary = '',
    this.onMusicEnabled,
    this.onMusicVolume,
    this.onUiClicksEnabled,
    this.onScanSteam,
    this.steamScanBusy = false,
    this.steamScanMessage,
    this.onScanStartMenu,
    this.startMenuScanBusy = false,
    this.startMenuScanMessage,
    this.romFolders = const [],
    this.onPickRomRoot,
    this.onRemoveRomFolder,
    this.romRemoveArmed,
    this.romRemoveGames = 0,
    this.onRomRemoveFocusLost,
    this.romAddFocusNode,
    this.romRevealRequest,
    this.romRevealIndex,
    this.onScanRoms,
    this.romScanBusy = false,
    this.romScanMessage,
    this.onScanEpic,
    this.epicScanBusy = false,
    this.epicScanMessage,
    this.onScanGog,
    this.gogScanBusy = false,
    this.gogScanMessage,
    this.onScanUbisoft,
    this.ubisoftScanBusy = false,
    this.ubisoftScanMessage,
    this.onScanEa,
    this.eaScanBusy = false,
    this.eaScanMessage,
    this.onScanBattlenet,
    this.battlenetScanBusy = false,
    this.battlenetScanMessage,
    this.onScanXbox,
    this.xboxScanBusy = false,
    this.xboxScanMessage,
    this.onExit,
    this.recentsCount = 0,
    this.onClearRecents,
    this.showJumpBack = true,
    this.onShowJumpBack,
    this.showHiddenGames = false,
    this.hiddenGamesCount = 0,
    this.onShowHiddenGames,
    this.searchHistoryCount = 0,
    this.onClearSearchHistory,
    this.focusScope,
  });

  final WindowModeController windowMode;
  final double scale;
  final VoidCallback onClose;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleBorderless;
  final bool fullscreenOnLaunch;
  final ValueChanged<bool>? onFullscreenOnLaunch;
  final bool restoreOnExit;
  final ValueChanged<bool>? onRestoreOnExit;
  final bool startAtSignIn;
  final ValueChanged<bool>? onStartAtSignIn;

  /// Settings "Start on" (`home` / `library`); null [onStartPage] hides
  /// the row. A / Enter / tap switches to the other page.
  final String startPage;
  final ValueChanged<String>? onStartPage;

  /// M69 "Run setup again"; null hides the row and its UIA peer.
  final VoidCallback? onRunSetup;
  final bool musicEnabled;

  /// M90 Settings "Home music" ([kHomeMusicShuffle] or a playlist index);
  /// null [onHomeTrack] hides the row. A / Enter / tap picks the next one.
  final int homeTrack;
  final ValueChanged<int>? onHomeTrack;

  /// M92 Settings "Custom music": the user's audio file (null = none);
  /// null [onCustomMusic] hides the row. A / Enter / tap opens the browser.
  final String? customMusic;
  final VoidCallback? onCustomMusic;

  /// M92 (Ally #124 C2): a new value asks Settings to bring the focused row
  /// (or, with no row focused, the Custom music row) fully into view after
  /// the next layout, e.g. when the custom music browser closes or the
  /// chosen file changes the row's height.
  final Object? revealRequest;
  final double musicVolume;
  final bool uiClicksEnabled;

  /// M91 "Swap A/B and X/Y" (iiSU Input); null [onSwapFaceButtons] hides
  /// the row. A / Enter / tap toggles it.
  final bool swapFaceButtons;
  final ValueChanged<bool>? onSwapFaceButtons;

  /// M93 "Right stick pages" (iiSU Input: right stick Scroll); null
  /// [onRightStickPaging] hides the row. A / Enter / tap toggles it.
  final bool rightStickPaging;
  final ValueChanged<bool>? onRightStickPaging;

  /// M95 Settings "Motion" (iiSU Appearance → Motion). Each null callback
  /// hides its row; with all three null the heading is hidden too.
  /// "Page transition" and "Art settle" cycle on A / Enter / tap,
  /// "Animate heroes" toggles.
  final String pageTransition;
  final ValueChanged<String>? onPageTransition;
  final bool animateHeroes;
  final ValueChanged<bool>? onAnimateHeroes;
  final String artSettle;
  final ValueChanged<String>? onArtSettle;

  /// M96 Settings "Display" (iiSU Appearance: Button Hints, Show System
  /// Status). A null callback hides its row; with both null the heading is
  /// hidden too. A / Enter / tap toggles.
  final bool showButtonHints;
  final ValueChanged<bool>? onShowButtonHints;
  final bool showSystemStatus;
  final ValueChanged<bool>? onShowSystemStatus;

  /// M97 Settings "RetroAchievements" (optional, off by default). Its one
  /// button reads Sign in while signed out (opens the sign-in sheet) and
  /// Sign out while signed in (the first press arms it,
  /// [retroSignOutArmed]; the second signs out). A null callback hides the
  /// section.
  final VoidCallback? onRetroAction;
  final bool retroSignedIn;

  /// Shown on screen only: kept out of semantics (UIA Names never carry
  /// the user name).
  final String? retroUserName;
  final bool retroBusy;
  final bool retroSignOutArmed;

  /// The last sign-in / sign-out outcome, if any.
  final String? retroMessage;

  /// Focus left the button (disarms Sign out).
  final VoidCallback? onRetroFocusLost;

  /// The button's focus node, owned by HomeScreen so focus stays on the
  /// row across sign-in and sign-out.
  final FocusNode? retroFocusNode;

  /// M98 Settings "Artwork": the opt-in "Automatic artwork" switch and the
  /// "Download missing artwork now" row with its one-line [autoArtSummary].
  /// A null [onAutoArtwork] hides the section.
  final bool autoArtwork;
  final ValueChanged<bool>? onAutoArtwork;
  final VoidCallback? onRunAutoArt;
  final String autoArtSummary;
  final ValueChanged<bool>? onMusicEnabled;
  final ValueChanged<double>? onMusicVolume;
  final ValueChanged<bool>? onUiClicksEnabled;
  final VoidCallback? onScanSteam;
  final bool steamScanBusy;
  final String? steamScanMessage;
  final VoidCallback? onScanStartMenu;
  final bool startMenuScanBusy;
  final String? startMenuScanMessage;
  /// M94 linked ROM folders (primary first). Each gets a Remove button;
  /// with none linked the section keeps its two buttons (and every D-pad
  /// stop below keeps its place).
  final List<String> romFolders;

  /// "Add ROM folder" (M94: opens the controller folder browser).
  final VoidCallback? onPickRomRoot;

  /// Remove button of folder [index] pressed (the first press arms it).
  final ValueChanged<int>? onRemoveRomFolder;

  /// Folder index whose Remove is armed (asks for a second press), naming
  /// [romRemoveGames] games that leave the Library with it.
  final int? romRemoveArmed;
  final int romRemoveGames;

  /// Focus left the Remove button of folder [index] (disarms it).
  final ValueChanged<int>? onRomRemoveFocusLost;

  /// Focus node of "Add ROM folder", owned by HomeScreen so focus can land
  /// there after a folder is added or removed.
  final FocusNode? romAddFocusNode;

  /// Changes after a ROM folder add / remove / browser close: the focused
  /// row is then revealed in full.
  final Object? romRevealRequest;

  /// Folder row just added (revealed with [romRevealRequest]), or null.
  final int? romRevealIndex;
  final VoidCallback? onScanRoms;
  final bool romScanBusy;
  final String? romScanMessage;
  final VoidCallback? onScanEpic;
  final bool epicScanBusy;
  final String? epicScanMessage;
  final VoidCallback? onScanGog;
  final bool gogScanBusy;
  final String? gogScanMessage;
  final VoidCallback? onScanUbisoft;
  final bool ubisoftScanBusy;
  final String? ubisoftScanMessage;
  final VoidCallback? onScanEa;
  final bool eaScanBusy;
  final String? eaScanMessage;
  final VoidCallback? onScanBattlenet;
  final bool battlenetScanBusy;
  final String? battlenetScanMessage;
  final VoidCallback? onScanXbox;
  final bool xboxScanBusy;
  final String? xboxScanMessage;
  final VoidCallback? onExit;

  /// Games in Recents (M67); [onClearRecents] empties the list.
  final int recentsCount;
  final VoidCallback? onClearRecents;

  /// M76 Home "Jump back in" strip; null [onShowJumpBack] hides the row.
  final bool showJumpBack;
  final ValueChanged<bool>? onShowJumpBack;

  /// M82: hidden games show in Library and Search again (to unhide them);
  /// the row shows while any game is hidden (or the toggle is on).
  final bool showHiddenGames;
  final int hiddenGamesCount;
  final ValueChanged<bool>? onShowHiddenGames;

  /// M80 recent Global Search queries; [onClearSearchHistory] forgets them.
  /// The button only shows while there are some, so the rows below keep
  /// their place (and D-pad order) when there are none.
  final int searchHistoryCount;
  final VoidCallback? onClearSearchHistory;

  /// Owner's scope node, so HomeScreen can move focus through the rows.
  final FocusScopeNode? focusScope;

  /// First section, so Clear Recents is the first D-pad stop (when enabled).
  List<Widget> _recentsSection(HomeDeckAppearance look) => [
    Text(
      'Recents',
      style: TextStyle(
        color: look.panelHeading,
        fontWeight: FontWeight.w800,
        fontSize: 18 * scale,
      ),
    ),
    const SizedBox(height: 8),
    Text(
      recentsCount == 0
          ? 'No recently played games. Launches from Home, Library and Recents (D) are listed here, most recent first.'
          : '$recentsCount recently played ${recentsCount == 1 ? 'game' : 'games'}. Clearing does not touch Home pins or the Library.',
      key: const Key('settings-recents-summary'),
      style: TextStyle(
        color: look.panelText,
        fontSize: 18,
        height: 1.35,
      ),
    ),
    if (onClearRecents != null) ...[
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          key: const Key('settings-clear-recents'),
          onPressed: recentsCount == 0 ? null : onClearRecents,
          child: const Text(
            'Clear Recents',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ),
      ),
    ],
    if (onShowJumpBack != null) ...[
      const SizedBox(height: 8),
      _ToggleRow(
        key: const Key('settings-show-jump-back'),
        label: 'Show Jump back in',
        hint: 'Last played games above the Home grid',
        value: showJumpBack,
        onChanged: onShowJumpBack!,
      ),
    ],
    // Only while there is something to show, so the rows below keep their
    // place (and D-pad order) for everyone who never hides a game.
    if (onShowHiddenGames != null &&
        (hiddenGamesCount > 0 || showHiddenGames)) ...[
      const SizedBox(height: 8),
      _ToggleRow(
        key: const Key('settings-show-hidden'),
        label: 'Show hidden games',
        hint: '$hiddenGamesCount hidden — shown in Library and Search '
            'while this is on',
        value: showHiddenGames,
        onChanged: onShowHiddenGames!,
      ),
    ],
    if (onClearSearchHistory != null && searchHistoryCount > 0) ...[
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          key: const Key('settings-clear-search-history'),
          onPressed: onClearSearchHistory,
          child: Text(
            'Clear recent searches ($searchHistoryCount)',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ),
      ),
    ],
    const SizedBox(height: 16),
  ];

  @override
  Widget build(BuildContext context) {
    return _SettingsPeerSync(
      startAtSignIn: startAtSignIn,
      runSetup: onRunSetup != null,
      child: _buildPanel(context),
    );
  }

  Widget _buildPanel(BuildContext context) {
    final look = AppearanceScope.of(context);
    return Actions(
      actions: {
        DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
          onInvoke: (_) {
            onClose();
            return null;
          },
        ),
      },
      // D-pad / arrows walk this scope (HomeScreen calls next/previousFocus);
      // Enter / A activate the focused row.
      child: FocusScope(
        node: focusScope,
        autofocus: true,
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
          },
          child: Material(
          color: Colors.black.withValues(alpha: 0.4),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Material(
                key: const Key('settings-panel'),
                color: look.panel,
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                  side: const BorderSide(color: HomeDeckColors.cyan, width: 3),
                ),
                child: Padding(
                  padding: EdgeInsets.all(32 * scale.clamp(0.8, 1.3)),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.86,
                    ),
                    child: _KeepFocusedRowVisible(
                      request: Object.hash(
                        revealRequest,
                        romRevealRequest,
                      ),
                      fallbackKey: const Key(kSettingsCustomMusicId),
                      child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const HomeDeckMark(size: 56),
                              const SizedBox(width: 12),
                              Text(
                                'Settings',
                                style: TextStyle(
                                  color: look.panelText,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 32 * scale,
                                ),
                              ),
                              const Spacer(),
                              // B / Esc close; keep the first D-pad stop on
                              // Clear Recents.
                              ExcludeFocus(
                                child: IconButton(
                                  onPressed: onClose,
                                  icon: Icon(
                                    Icons.close,
                                    color: look.panelText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          ..._recentsSection(look),
                          _ToggleRow(
                            label: 'Fullscreen',
                            hint: 'F11',
                            value: windowMode.isFullscreen,
                            onChanged: (_) => onToggleFullscreen(),
                          ),
                          _ToggleRow(
                            label: 'Borderless',
                            hint: 'Hide the window frame',
                            value: windowMode.isBorderless,
                            onChanged: (_) => onToggleBorderless(),
                          ),
                          _ToggleRow(
                            key: const Key('settings-fullscreen-on-launch'),
                            label: 'Fullscreen on launch',
                            hint:
                                'Enter covers the display when launching a game (same as F11)',
                            value: fullscreenOnLaunch,
                            onChanged: onFullscreenOnLaunch ?? (_) {},
                          ),
                          _ToggleRow(
                            key: const Key('settings-restore-on-exit'),
                            label: 'Return to HomeDeck when game exits',
                            hint:
                                'Leave launch fullscreen and foreground HomeDeck when a local .exe/.lnk exits (store URIs best-effort only)',
                            value: restoreOnExit,
                            onChanged: onRestoreOnExit ?? (_) {},
                          ),
                          _ToggleRow(
                            key: const Key(kSettingsAutostartId),
                            identifier: kSettingsAutostartId,
                            label: kSettingsAutostartLabel,
                            hint:
                                'Open HomeDeck as your home screen when you sign in to Windows (per-user, no admin)',
                            value: startAtSignIn,
                            onChanged: onStartAtSignIn ?? (_) {},
                          ),
                          if (onStartPage != null)
                            _StartPageRow(
                              page: startPage,
                              onPressed: () =>
                                  onStartPage!(nextStartPage(startPage)),
                            ),
                          if (onRunSetup != null)
                            _RunSetupRow(onPressed: onRunSetup!),
                          _ToggleRow(
                            key: const Key('settings-music-enabled'),
                            label: 'Menu music',
                            hint: 'Playlist of ten instrumentals',
                            value: musicEnabled,
                            onChanged: onMusicEnabled ?? (_) {},
                          ),
                          if (onHomeTrack != null)
                            _HomeMusicRow(
                              pick: homeTrack,
                              customPath: customMusic,
                              onPressed: () => onHomeTrack!(
                                nextHomeTrack(
                                  homeTrack,
                                  hasCustom: customMusic != null,
                                ),
                              ),
                            ),
                          if (onCustomMusic != null)
                            _CustomMusicRow(
                              path: customMusic,
                              onPressed: onCustomMusic!,
                            ),
                          _ToggleRow(
                            key: const Key('settings-ui-clicks'),
                            label: 'UI clicks',
                            hint: 'Short ticks on move, select, back, and page',
                            value: uiClicksEnabled,
                            onChanged: onUiClicksEnabled ?? (_) {},
                          ),
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 4,
                              right: 4,
                              bottom: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Volume',
                                  style: TextStyle(
                                    color: look.panelText,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                                Slider(
                                  key: const Key('settings-music-volume'),
                                  value: musicVolume.clamp(0.0, 1.0),
                                  onChanged: musicEnabled
                                      ? onMusicVolume
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          // M91: after the existing rows, so their D-pad
                          // order (and every smoke that walks it) stays.
                          if (onSwapFaceButtons != null ||
                              onRightStickPaging != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Controller',
                              style: TextStyle(
                                color: look.panelHeading,
                                fontWeight: FontWeight.w800,
                                fontSize: 18 * scale,
                              ),
                            ),
                            if (onSwapFaceButtons != null)
                              _ToggleRow(
                                key: const Key(kSettingsSwapButtonsId),
                                identifier: kSettingsSwapButtonsId,
                                label: 'Swap A/B and X/Y',
                                hint: swapFaceButtons
                                    ? 'B selects, A goes back, X opens Search '
                                        '(Nintendo-style). Keyboard keys do '
                                        'not change'
                                    : 'A selects, B goes back, Y opens Search. '
                                        'Turn on for the Nintendo-style layout',
                                value: swapFaceButtons,
                                onChanged: onSwapFaceButtons!,
                              ),
                            // M93: after Swap A/B so the rows above keep
                            // their D-pad order.
                            if (onRightStickPaging != null)
                              _ToggleRow(
                                key: const Key(kSettingsRightStickId),
                                identifier: kSettingsRightStickId,
                                label: 'Right stick pages',
                                hint: rightStickPaging
                                    ? 'Push the right stick to turn a page '
                                        'in Library folders and on Home. '
                                        'Down / Right is the next page'
                                    : 'The right stick does nothing. Turn '
                                        'on to page Library and Home with it',
                                value: rightStickPaging,
                                onChanged: onRightStickPaging!,
                              ),
                          ],
                          // M95: after Controller, so every row above keeps
                          // its D-pad order.
                          if (onPageTransition != null ||
                              onAnimateHeroes != null ||
                              onArtSettle != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Motion',
                              key: const Key('settings-motion-heading'),
                              style: TextStyle(
                                color: look.panelHeading,
                                fontWeight: FontWeight.w800,
                                fontSize: 18 * scale,
                              ),
                            ),
                            if (onPageTransition != null)
                              _CycleRow(
                                id: kSettingsPageTransitionId,
                                label: 'Page transition',
                                hint: kPageTransitionHint,
                                value: pageTransitionLabel(pageTransition),
                                values: kPageTransitions
                                    .map(pageTransitionLabel)
                                    .toList(),
                                onPressed: () => onPageTransition!(
                                  nextPageTransition(pageTransition),
                                ),
                              ),
                            if (onAnimateHeroes != null)
                              _ToggleRow(
                                key: const Key(kSettingsAnimateHeroesId),
                                identifier: kSettingsAnimateHeroesId,
                                label: 'Animate heroes',
                                hint: kAnimateHeroesHint,
                                value: animateHeroes,
                                onChanged: onAnimateHeroes!,
                              ),
                            if (onArtSettle != null)
                              _CycleRow(
                                id: kSettingsArtSettleId,
                                label: 'Art settle',
                                hint: kArtSettleHint,
                                value: artSettleLabel(artSettle),
                                values: kArtSettles.map(artSettleLabel).toList(),
                                onPressed: () =>
                                    onArtSettle!(nextArtSettle(artSettle)),
                              ),
                          ],
                          // M96: after Motion, so every row above keeps its
                          // D-pad order. Each description is the same for
                          // both values: toggling never changes a row's
                          // height.
                          if (onShowButtonHints != null ||
                              onShowSystemStatus != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Display',
                              key: const Key('settings-display-heading'),
                              style: TextStyle(
                                color: look.panelHeading,
                                fontWeight: FontWeight.w800,
                                fontSize: 18 * scale,
                              ),
                            ),
                            if (onShowButtonHints != null)
                              _ToggleRow(
                                key: const Key(kSettingsButtonHintsId),
                                identifier: kSettingsButtonHintsId,
                                label: 'Button hints',
                                hint: kButtonHintsHint,
                                value: showButtonHints,
                                onChanged: onShowButtonHints!,
                              ),
                            if (onShowSystemStatus != null)
                              _ToggleRow(
                                key: const Key(kSettingsSystemStatusId),
                                identifier: kSettingsSystemStatusId,
                                label: 'System status',
                                hint: kSystemStatusHint,
                                value: showSystemStatus,
                                onChanged: onShowSystemStatus!,
                              ),
                          ],
                          // M97: after Display, so every row above keeps its
                          // D-pad order.
                          if (onRetroAction != null)
                            _RetroRow(
                              key: const Key(kSettingsRetroRowId),
                              scale: scale,
                              signedIn: retroSignedIn,
                              userName: retroUserName,
                              busy: retroBusy,
                              armed: retroSignOutArmed,
                              message: retroMessage,
                              focusNode: retroFocusNode,
                              onPressed: onRetroAction!,
                              onFocusLost: onRetroFocusLost,
                            ),

                          // M98: after RetroAchievements (M97). Both rows keep their height
                          // for every value: the switch's description never
                          // changes and the summary is one line.
                          if (onAutoArtwork != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Artwork',
                              key: const Key('settings-artwork-heading'),
                              style: TextStyle(
                                color: look.panelHeading,
                                fontWeight: FontWeight.w800,
                                fontSize: 18 * scale,
                              ),
                            ),
                            _ToggleRow(
                              key: const Key(kSettingsAutoArtToggleId),
                              identifier: kSettingsAutoArtToggleId,
                              label: 'Automatic artwork',
                              hint: kAutoArtHint,
                              value: autoArtwork,
                              onChanged: onAutoArtwork!,
                            ),
                            _AutoArtRunRow(
                              enabled: autoArtwork,
                              summary: autoArtSummary,
                              onPressed: onRunAutoArt ?? () {},
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Steam library',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan installs Steam games into Library (By app → Steam). Keyboard S (Ally SendKeys s) runs the same scan without opening Settings. Manual Add stays available for .exe, .lnk, URIs, and emulators.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanSteam != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-steam'),
                                onPressed: steamScanBusy ? null : onScanSteam,
                                child: Text(
                                  steamScanBusy
                                      ? 'Scanning…'
                                      : 'Scan Steam library',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (steamScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              steamScanMessage!,
                              key: const Key('settings-scan-steam-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Start Menu',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports Start Menu Programs shortcuts into Library (By app → Other / matching store). Keyboard P (Ally SendKeys p) runs the same scan without opening Settings. Manual Add and Steam Scan (S) stay unchanged.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanStartMenu != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-start-menu'),
                                onPressed:
                                    startMenuScanBusy ? null : onScanStartMenu,
                                child: Text(
                                  startMenuScanBusy
                                      ? 'Scanning…'
                                      : 'Scan Start Menu',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (startMenuScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              startMenuScanMessage!,
                              key: const Key(
                                'settings-scan-start-menu-message',
                              ),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'ROM folders',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports common ROM files (.iso, .nsp, .xci, .gba, .nds, .3ds, .cia, .wbfs, .rvz, .chd, .zip) from every linked folder as emulated Library tiles with {rom} args — for example one on the internal drive and one on the microSD card (up to $kMaxRomFolders). Keyboard R (Ally SendKeys r) runs the same scan. Removing a folder takes its games out of the Library (the files stay). Optional HOMEDECK_ROM_ROOT / HOMEDECK_EMULATOR override the folders and emulator for fixtures. If no emulator is configured, tiles still import — finish the emulator path via Manual Add / edit before launch.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          for (var i = 0; i < romFolders.length; i++)
                            _RomFolderRow(
                              key: ValueKey('settings-rom-folder-$i'),
                              index: i,
                              path: romFolders[i],
                              armed: romRemoveArmed == i,
                              games: romRemoveGames,
                              reveal: romRevealIndex == i
                                  ? romRevealRequest
                                  : null,
                              onRemove: onRemoveRomFolder,
                              onFocusLost: onRomRemoveFocusLost,
                            ),
                          if (onPickRomRoot != null || onScanRoms != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                children: [
                                  if (onPickRomRoot != null)
                                    OutlinedButton(
                                      key: const Key('settings-pick-rom-root'),
                                      focusNode: romAddFocusNode,
                                      // M94: stays enabled during a scan
                                      // (it starts one), so it keeps focus.
                                      onPressed: onPickRomRoot,
                                      child: const Text(
                                        'Add ROM folder',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 18,
                                        ),
                                      ),
                                    ),
                                  if (onScanRoms != null)
                                    FilledButton(
                                      key: const Key('settings-scan-roms'),
                                      onPressed:
                                          romScanBusy ? null : onScanRoms,
                                      child: Text(
                                        romScanBusy
                                            ? 'Scanning…'
                                            : romFolders.length > 1
                                            ? 'Scan ROM folders'
                                            : 'Scan ROM folder',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 18,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (romScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              romScanMessage!,
                              key: const Key('settings-scan-roms-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Epic Games',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports installed Epic Games Launcher titles into Library (By app → Epic) via com.epicgames.launcher://apps/… when available (else resolved .exe). Keyboard E (Ally SendKeys e) runs the same scan without opening Settings. Optional HOMEDECK_EPIC_ROOT points at a fixture Manifests tree. No games-only filter — incomplete installs are skipped; everything else launchable is imported.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanEpic != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-epic'),
                                onPressed: epicScanBusy ? null : onScanEpic,
                                child: Text(
                                  epicScanBusy
                                      ? 'Scanning…'
                                      : 'Scan Epic Games',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (epicScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              epicScanMessage!,
                              key: const Key('settings-scan-epic-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'GOG Galaxy',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports installed GOG Galaxy titles into Library (By app → GOG) via goggalaxy://openGameView/… when available (else resolved .exe from goggame-*.info playTasks). Keyboard G (Ally SendKeys g) runs the same scan without opening Settings. Optional HOMEDECK_GOG_ROOT points at a fixture Games tree or install folder. No games-only filter — every launchable info file is imported.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanGog != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-gog'),
                                onPressed: gogScanBusy ? null : onScanGog,
                                child: Text(
                                  gogScanBusy
                                      ? 'Scanning…'
                                      : 'Scan GOG',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (gogScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              gogScanMessage!,
                              key: const Key('settings-scan-gog-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Ubisoft Connect',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports installed Ubisoft Connect titles into Library (By app → Ubisoft Connect) via uplay://launch/… when available (else resolved .exe). Keyboard U (Ally SendKeys u) runs the same scan without opening Settings. Optional HOMEDECK_UBISOFT_ROOT points at a fixture Games tree or install folder (ubisoftgame-*.info). No games-only filter — every launchable install is imported.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanUbisoft != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-ubisoft'),
                                onPressed:
                                    ubisoftScanBusy ? null : onScanUbisoft,
                                child: Text(
                                  ubisoftScanBusy
                                      ? 'Scanning…'
                                      : 'Scan Ubisoft Connect',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (ubisoftScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              ubisoftScanMessage!,
                              key: const Key('settings-scan-ubisoft-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'EA App / Origin',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports installed EA App / Origin titles into Library (By app → Origin / EA app) via origin://launchgame/… when available (else resolved .exe). Keyboard O (Ally SendKeys o) runs the same scan without opening Settings. Optional HOMEDECK_EA_ROOT points at a fixture Games tree or install folder (__Installer\\installerdata.xml). No games-only filter — every launchable install is imported.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanEa != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-ea'),
                                onPressed: eaScanBusy ? null : onScanEa,
                                child: Text(
                                  eaScanBusy ? 'Scanning…' : 'Scan EA App',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (eaScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              eaScanMessage!,
                              key: const Key('settings-scan-ea-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Battle.net',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports installed Battle.net titles into Library (By app → Battle.net) via battlenet://… when available (else resolved .exe). Keyboard N (Ally SendKeys n) runs the same scan without opening Settings. Optional HOMEDECK_BATTLENET_ROOT points at a fixture Games tree, Agent product.db, or install folder (battlenetgame-*.info). No games-only filter — every launchable install is imported.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanBattlenet != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-battlenet'),
                                onPressed: battlenetScanBusy
                                    ? null
                                    : onScanBattlenet,
                                child: Text(
                                  battlenetScanBusy
                                      ? 'Scanning…'
                                      : 'Scan Battle.net',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (battlenetScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              battlenetScanMessage!,
                              key: const Key(
                                'settings-scan-battlenet-message',
                              ),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Xbox / Microsoft Store',
                            style: TextStyle(
                              color: look.panelHeading,
                              fontWeight: FontWeight.w800,
                              fontSize: 18 * scale,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Scan imports installed Xbox / Microsoft Store / Game Pass PC titles into Library (By app → Xbox / Microsoft Store) via msxbox: / xbox: / ms-windows-store: when available (else AppX AUMID shell:AppsFolder\\… or resolved .exe). Keyboard W (Ally SendKeys w) runs the same scan without opening Settings. Optional HOMEDECK_XBOX_ROOT points at a fixture XboxGames / GamingRoot tree or install folder (xboxgame-*.info or MicrosoftGame.config). WindowsApps is often ACL-locked; UWP/Game Pass launch is best-effort via URI/AUMID (raw .exe frequently fails). No games-only filter — every launchable install is imported.',
                            style: TextStyle(
                              color: look.panelText,
                              fontSize: 18,
                              height: 1.35,
                            ),
                          ),
                          if (onScanXbox != null) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FilledButton(
                                key: const Key('settings-scan-xbox'),
                                onPressed:
                                    xboxScanBusy ? null : onScanXbox,
                                child: Text(
                                  xboxScanBusy
                                      ? 'Scanning…'
                                      : 'Scan Xbox / Microsoft Store',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (xboxScanMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              xboxScanMessage!,
                              key: const Key('settings-scan-xbox-message'),
                              style: TextStyle(
                                color: look.panelMuted,
                                fontSize: 16,
                                height: 1.35,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            'The library can hold games, emulators, and general applications. Scope is still an open product question. Manual Add (A), Steam (S), Start Menu (P), ROM (R), Epic (E), GOG (G), Ubisoft (U), EA (O), Battle.net (N), Xbox (W), and pin to Home (H) stay unchanged.',
                            style: TextStyle(
                              color: look.panelMuted,
                              fontSize: 16,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Center(
                            child: Column(
                              children: [
                                const HomeDeckMark(size: 96),
                                const SizedBox(height: 8),
                                Text(
                                  'HomeDeck',
                                  style: TextStyle(
                                    color: look.panelText,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 22 * scale,
                                  ),
                                ),
                                Text(
                                  'Version 1.0.0',
                                  style: TextStyle(color: look.panelMuted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              spacing: 12,
                              children: [
                                if (onExit != null)
                                  TextButton(
                                    key: const Key('settings-exit'),
                                    onPressed: onExit,
                                    child: const Text(
                                      'Exit  ·  Power',
                                      style: TextStyle(
                                        color: HomeDeckColors.danger,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                TextButton(
                                  onPressed: onClose,
                                  child: Text(
                                    'Close  ·  Esc',
                                    style: TextStyle(
                                      color: look.panelHeading,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the focused Settings row (or the last one focused, while focus is
/// elsewhere) in view when the window changes size. Focus moves already
/// scroll their row into view; a resize kept the old offset, so shrinking
/// the window with Settings open could hide the row (Ally @ ace05fb: Start
/// on at 960x600, 144 DPI).
///
/// M92 (Ally #124 @ 7d19e7f C2): it also re-reveals the focused row when its
/// height changes (a longer value wraps the description), and on every new
/// [request] (the custom music browser closed), falling back to the row
/// keyed [fallbackKey] when no Settings row holds focus. The whole row,
/// description included, ends up inside the viewport.
class _KeepFocusedRowVisible extends StatefulWidget {
  const _KeepFocusedRowVisible({
    required this.child,
    this.request,
    this.fallbackKey,
  });

  final Widget child;
  final Object? request;
  final Key? fallbackKey;

  @override
  State<_KeepFocusedRowVisible> createState() => _KeepFocusedRowVisibleState();
}

class _KeepFocusedRowVisibleState extends State<_KeepFocusedRowVisible> {
  Size? _size;
  FocusNode? _trackedNode;
  double? _trackedHeight;
  var _checkScheduled = false;

  @override
  void didUpdateWidget(covariant _KeepFocusedRowVisible oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request != widget.request) {
      // M94: one frame later, so a just-added ROM folder row reveals itself
      // first and the focused button (Add) is revealed last.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _reveal(fallback: true),
        );
        WidgetsBinding.instance.scheduleFrame();
      });
      return;
    }
    // A rebuild can change the focused row's height (its value grew): check
    // once after layout and reveal only when that height changed.
    if (!_checkScheduled) {
      _checkScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkScheduled = false;
        _revealIfFocusedRowResized();
      });
    }
  }

  FocusNode? get _focusedRowNode {
    final scope = FocusScope.of(context);
    final primary = FocusManager.instance.primaryFocus;
    return primary != null &&
            primary != scope &&
            primary.ancestors.contains(scope)
        ? primary
        : scope.focusedChild;
  }

  void _revealIfFocusedRowResized() {
    if (!mounted) {
      return;
    }
    final node = _focusedRowNode;
    final box = node?.context?.findRenderObject();
    final height = box is RenderBox && box.hasSize ? box.size.height : null;
    final resized =
        node != null &&
        identical(node, _trackedNode) &&
        height != null &&
        _trackedHeight != null &&
        height != _trackedHeight;
    _trackedNode = node;
    _trackedHeight = height;
    if (resized) {
      _reveal();
    }
  }

  BuildContext? _fallbackRow() {
    final key = widget.fallbackKey;
    if (key == null) {
      return null;
    }
    Element? found;
    void visit(Element element) {
      if (found != null) {
        return;
      }
      if (element.widget.key == key) {
        found = element;
        return;
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    if (_size != null && _size != size) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
    _size = size;
  }

  void _reveal({bool fallback = false}) {
    if (!mounted) {
      return;
    }
    final primary = FocusManager.instance.primaryFocus;
    final scope = FocusScope.of(context);
    final rowFocused =
        primary != null && primary != scope && primary.ancestors.contains(scope);
    final row = fallback && !rowFocused
        ? _fallbackRow()
        : _focusedRowNode?.context;
    if (row == null || !row.mounted) {
      return;
    }
    revealInSettingsViewport(row);
    final box = row.findRenderObject();
    _trackedNode = _focusedRowNode;
    _trackedHeight =
        box is RenderBox && box.hasSize ? box.size.height : null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Mirrors Settings open/closed and the autostart value into the runner's
/// native UIA peers (`settings-open` / `settings-autostart`).
class _SettingsPeerSync extends StatefulWidget {
  const _SettingsPeerSync({
    required this.startAtSignIn,
    required this.child,
    this.runSetup = false,
  });

  final bool startAtSignIn;
  final Widget child;

  /// Show the M69 `settings-run-setup` peer while Settings is open.
  final bool runSetup;

  @override
  State<_SettingsPeerSync> createState() => _SettingsPeerSyncState();
}

class _SettingsPeerSyncState extends State<_SettingsPeerSync> {
  /// Mounted instances. A remount runs the new initState before the old
  /// dispose, so a plain open/close pair would leave the peers "closed".
  static int _mounted = 0;

  @override
  void initState() {
    super.initState();
    _mounted++;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _SettingsPeerSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startAtSignIn != widget.startAtSignIn) {
      _sync();
    }
  }

  @override
  void dispose() {
    _mounted--;
    _sync();
    super.dispose();
  }

  void _sync() {
    if (!Platform.isWindows) {
      return;
    }
    unawaited(
      WindowsNativeBridge.setSettingsPeers(
        settingsOpen: _mounted > 0,
        autostart: widget.startAtSignIn,
      ),
    );
    if (widget.runSetup) {
      unawaited(
        WindowsNativeBridge.setRunSetupPeer(visible: _mounted > 0),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Key, Semantics identifier, and native UIA AutomationId of the M69
/// "Run setup again" row.
const String kSettingsRunSetupId = 'settings-run-setup';

class _RunSetupRow extends StatelessWidget {
  const _RunSetupRow({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    return Semantics(
      identifier: kSettingsRunSetupId,
      child: ListTile(
        key: const Key(kSettingsRunSetupId),
        contentPadding: EdgeInsets.zero,
        title: Text(
          'Run setup again',
          style: TextStyle(
            color: look.panelText,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        subtitle: Text(
          'Scan stores, pick Home pins and the sign-in option step by step',
          style: TextStyle(color: look.panelMuted),
        ),
        trailing: Icon(
          Icons.restart_alt_rounded,
          color: look.panelHeading,
        ),
        onTap: onPressed,
      ),
    );
  }
}

/// M98 "Download missing artwork now". Always focusable (stable D-pad
/// order); does nothing while Automatic artwork is off. The summary is one
/// line (ellipsized), so a new result never changes the row's height.
class _AutoArtRunRow extends StatelessWidget {
  const _AutoArtRunRow({
    required this.enabled,
    required this.summary,
    required this.onPressed,
  });

  final bool enabled;
  final String summary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    return Semantics(
      identifier: kSettingsAutoArtRunId,
      child: ListTile(
        key: const Key(kSettingsAutoArtRunId),
        contentPadding: EdgeInsets.zero,
        title: Text(
          'Download missing artwork now',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: enabled ? look.panelText : look.panelMuted,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        subtitle: Text(
          summary,
          key: const Key('$kSettingsAutoArtRunId-summary'),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: look.panelMuted),
        ),
        trailing: Icon(
          Icons.download_rounded,
          color: enabled ? look.panelHeading : look.panelMuted,
        ),
        onTap: onPressed,
      ),
    );
  }
}

/// M94 one linked ROM folder: its path and, below it, a Remove button (the
/// first press arms it and names the games that leave with it; the second
/// removes; focus leaving disarms). The button sits on its own line so the
/// longer armed label never squeezes the path.
///
/// Ally #126 a78b83d RF4: focus traversal revealed only the button's focus
/// box, and arming grew the row below the viewport. While its Remove has
/// focus (and after it is added, [reveal]), the whole row (path and button)
/// is kept inside the Settings viewport after every layout.
class _RomFolderRow extends StatefulWidget {
  const _RomFolderRow({
    super.key,
    required this.index,
    required this.path,
    required this.armed,
    required this.games,
    this.reveal,
    this.onRemove,
    this.onFocusLost,
  });

  final int index;
  final String path;
  final bool armed;
  final int games;

  /// Non-null when this row was just added: a new value reveals it.
  final Object? reveal;
  final ValueChanged<int>? onRemove;
  final ValueChanged<int>? onFocusLost;

  @override
  State<_RomFolderRow> createState() => _RomFolderRowState();
}

class _RomFolderRowState extends State<_RomFolderRow> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    if (widget.reveal != null) {
      _scheduleReveal();
    }
  }

  @override
  void didUpdateWidget(covariant _RomFolderRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reveal != null && widget.reveal != oldWidget.reveal) {
      _scheduleReveal();
    }
  }

  void _scheduleReveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        revealInSettingsViewport(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Every layout while focused (arming, wrapping, text scale, resize):
    // the whole row stays in view. It only scrolls when the row is clipped.
    if (_focused) {
      _scheduleReveal();
    }
    final look = AppearanceScope.of(context);
    final index = widget.index;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.folder_rounded, color: look.panelMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.path,
                  // The first path keeps the pre-M94 key (one ROM folder).
                  key: Key(
                    index == 0
                        ? 'settings-rom-root-path'
                        : 'settings-rom-folder-path-$index',
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: look.panelText,
                    fontSize: 16,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (widget.onRemove != null)
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                key: Key('settings-rom-folder-remove-$index'),
                style: widget.armed
                    ? OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: const Color(0xFFB3261E),
                      )
                    : null,
                onFocusChange: (focused) {
                  setState(() => _focused = focused);
                  if (!focused) {
                    widget.onFocusLost?.call(index);
                  }
                },
                onPressed: () => widget.onRemove!(index),
                child: Text(
                  romFolderRemoveLabel(
                    armed: widget.armed,
                    games: widget.games,
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Scrolls the nearest Settings scroll view so [context]'s whole box is
/// inside its viewport with an 8 px margin (a button's focus box sits inside
/// its 48 px tap target). Nothing moves when it already fits; a box taller
/// than the viewport is aligned to its top.
void revealInSettingsViewport(BuildContext context) {
  final box = context.findRenderObject();
  final scrollable = Scrollable.maybeOf(context);
  if (box is! RenderBox || !box.hasSize || scrollable == null) {
    return;
  }
  final viewport = scrollable.context.findRenderObject();
  if (viewport is! RenderBox || !viewport.hasSize) {
    return;
  }
  final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
  final bottom = top + box.size.height;
  final height = viewport.size.height;
  const margin = 8.0;
  if (top >= margin && bottom <= height - margin) {
    return;
  }
  final position = scrollable.position;
  final tooTall = bottom - top > height - 2 * margin;
  final delta = top < margin || tooTall
      ? top - margin
      : bottom - (height - margin);
  position.jumpTo(
    (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    ),
  );
}

/// Keys of the M95 Settings "Motion" rows (the native UIA peers of the
/// same AutomationIds are driven by HomeScreen).
const String kSettingsPageTransitionId = 'settings-page-transition';
const String kSettingsAnimateHeroesId = 'settings-animate-heroes';
const String kSettingsArtSettleId = 'settings-art-settle';

/// M95: a Settings row that cycles through a few named values (Page
/// transition, Art settle), laid out like "Start on". Its value text is
/// keyed `<id>-value` and sits in a slot as wide as the widest of
/// [values], with a description that never changes, so cycling never
/// changes the row's height (the focused row stays where it is, inside the
/// Settings viewport, on every frame).
class _CycleRow extends StatelessWidget {
  const _CycleRow({
    required this.id,
    required this.label,
    required this.hint,
    required this.value,
    required this.values,
    required this.onPressed,
  });

  final String id;
  final String label;
  final String hint;
  final String value;
  final List<String> values;
  final VoidCallback onPressed;

  static const _valueStyle = TextStyle(
    fontWeight: FontWeight.w800,
    fontSize: 20,
  );

  /// Width of the widest of [values] as painted here.
  double _slotWidth(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final style = DefaultTextStyle.of(context).style.merge(_valueStyle);
    var slot = 0.0;
    for (final text in values) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > slot) {
        slot = painter.width;
      }
      painter.dispose();
    }
    return slot.ceilToDouble() + 1;
  }

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    return Semantics(
      identifier: id,
      value: value,
      child: ListTile(
        key: Key(id),
        contentPadding: EdgeInsets.zero,
        title: Text(
          label,
          style: TextStyle(
            color: look.panelText,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        subtitle: Text(
          hint,
          key: Key('$id-hint'),
          style: TextStyle(color: look.panelMuted),
        ),
        // Measured where the value is painted, with the text style and
        // scale ListTile gives its trailing slot.
        trailing: Builder(
          builder: (context) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: _slotWidth(context),
                child: Text(
                  value,
                  key: Key('$id-value'),
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.visible,
                  style: _valueStyle.copyWith(color: look.panelHeading),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.swap_horiz_rounded, color: look.panelHeading),
            ],
          ),
        ),
        onTap: onPressed,
      ),
    );
  }
}

/// Keys of the M97 Settings "RetroAchievements" section: the row, and the
/// AutomationIds of its button (Sign in while signed out, Sign out while
/// signed in; the native peers of the same ids are driven by HomeScreen).
const String kSettingsRetroRowId = 'settings-retro';
const String kSettingsRetroButtonId = 'settings-retro-action';
const String kSettingsRetroSignInId = 'settings-retro-signin';
const String kSettingsRetroSignOutId = 'settings-retro-signout';

/// M97 Settings "RetroAchievements": heading, the optional / network line,
/// who is signed in, the last outcome and one button. The button keeps one
/// focus node across Sign in → Sign out → Sign in, and while it has focus
/// the whole section is kept inside the Settings viewport after every
/// layout (arming, a message appearing, text scale, resize).
class _RetroRow extends StatefulWidget {
  const _RetroRow({
    super.key,
    required this.scale,
    required this.signedIn,
    required this.userName,
    required this.busy,
    required this.armed,
    required this.message,
    required this.focusNode,
    required this.onPressed,
    required this.onFocusLost,
  });

  final double scale;
  final bool signedIn;
  final String? userName;
  final bool busy;
  final bool armed;
  final String? message;
  final FocusNode? focusNode;
  final VoidCallback onPressed;
  final VoidCallback? onFocusLost;

  @override
  State<_RetroRow> createState() => _RetroRowState();
}

class _RetroRowState extends State<_RetroRow> {
  bool _focused = false;

  void _scheduleReveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focused) {
        revealInSettingsViewport(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_focused) {
      _scheduleReveal();
    }
    final look = AppearanceScope.of(context);
    final signedIn = widget.signedIn;
    final label = retroButtonLabel(
      signedIn: signedIn,
      armed: widget.armed,
      busy: widget.busy,
    );
    final name = widget.userName;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'RetroAchievements',
            key: const Key('settings-retro-heading'),
            style: TextStyle(
              color: look.panelHeading,
              fontWeight: FontWeight.w800,
              fontSize: 18 * widget.scale,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            kRetroSettingsHint,
            style: TextStyle(color: look.panelText, fontSize: 18, height: 1.35),
          ),
          const SizedBox(height: 8),
          Semantics(
            // Never the user name in semantics (UIA Names).
            label: signedIn ? 'Signed in' : 'Not signed in',
            excludeSemantics: true,
            child: Text(
              signedIn && name != null ? 'Signed in as $name' : 'Not signed in',
              key: const Key('settings-retro-status'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: look.panelText,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ),
          if (widget.message != null) ...[
            const SizedBox(height: 4),
            Text(
              widget.message!,
              key: const Key('settings-retro-message'),
              style: TextStyle(
                color: look.panelMuted,
                fontSize: 16,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              identifier: signedIn
                  ? kSettingsRetroSignOutId
                  : kSettingsRetroSignInId,
              child: OutlinedButton(
                key: const Key(kSettingsRetroButtonId),
                focusNode: widget.focusNode,
                style: widget.armed
                    ? OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: const Color(0xFFB3261E),
                      )
                    : null,
                onFocusChange: (focused) {
                  setState(() => _focused = focused);
                  if (!focused) {
                    widget.onFocusLost?.call();
                  }
                },
                // Stays enabled while busy so it keeps focus; HomeScreen
                // ignores presses then.
                onPressed: widget.onPressed,
                child: Text(
                  label,
                  key: Key(
                    signedIn ? kSettingsRetroSignOutId : kSettingsRetroSignInId,
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The M97 Settings button label (also the native peer Names).
String retroButtonLabel({
  required bool signedIn,
  required bool armed,
  bool busy = false,
}) {
  if (busy) {
    return signedIn ? 'Signing out…' : 'Signing in…';
  }
  if (!signedIn) {
    return 'Sign in';
  }
  return armed ? 'Press again to sign out' : 'Sign out';
}

/// Keys of the M96 Settings "Display" rows (the native UIA peers of the
/// same AutomationIds are driven by HomeScreen).
const String kSettingsButtonHintsId = 'settings-button-hints';
const String kSettingsSystemStatusId = 'settings-system-status';

/// Key of the M93 Settings "Right stick pages" row (the native UIA peer of
/// the same AutomationId is driven by HomeScreen).
const String kSettingsRightStickId = 'settings-right-stick';

/// Key of the M91 Settings "Swap A/B and X/Y" row (the native UIA peer of
/// the same AutomationId is driven by HomeScreen).
const String kSettingsSwapButtonsId = 'settings-swap-buttons';

/// Key of the Settings "Start on" row (the native UIA peer of the same
/// AutomationId is driven by HomeScreen).
const String kSettingsStartPageId = 'settings-start-page';

class _StartPageRow extends StatelessWidget {
  const _StartPageRow({required this.page, required this.onPressed});

  final String page;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    return Semantics(
      identifier: kSettingsStartPageId,
      value: startPageLabel(page),
      child: ListTile(
        key: const Key(kSettingsStartPageId),
        contentPadding: EdgeInsets.zero,
        title: Text(
          'Start on',
          style: TextStyle(
            color: look.panelText,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        subtitle: Text(
          'Where HomeDeck opens when it starts or you sign in. '
          '${FaceButtonScope.of(context).select} switches between Home and '
          'Library',
          style: TextStyle(color: look.panelMuted),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              startPageLabel(page),
              key: const Key('settings-start-page-value'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: look.panelHeading,
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.swap_horiz_rounded, color: look.panelHeading),
          ],
        ),
        onTap: onPressed,
      ),
    );
  }
}

/// Key of the Settings "Home music" row (the native UIA peer of the same
/// AutomationId is driven by HomeScreen).
const String kSettingsHomeMusicId = 'settings-home-music';

class _HomeMusicRow extends StatelessWidget {
  const _HomeMusicRow({
    required this.pick,
    required this.onPressed,
    this.customPath,
  });

  final int pick;
  final VoidCallback onPressed;
  final String? customPath;

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    final label = homeMusicLabel(pick, customPath: customPath);
    return Semantics(
      identifier: kSettingsHomeMusicId,
      value: label,
      child: ListTile(
        key: const Key(kSettingsHomeMusicId),
        contentPadding: EdgeInsets.zero,
        title: Text(
          'Home music',
          style: TextStyle(
            color: look.panelText,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        subtitle: Text(
          'Shuffle the playlist or loop one track. '
          '${FaceButtonScope.of(context).select} picks the next one',
          style: TextStyle(color: look.panelMuted),
        ),
        // Track titles are long; the value takes what the title leaves and
        // ellipsizes rather than overflowing narrow windows.
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  key: const Key('settings-home-music-value'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: look.panelHeading,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.queue_music_rounded, color: look.panelHeading),
            ],
          ),
        ),
        onTap: onPressed,
      ),
    );
  }
}

/// Key of the M92 Settings "Custom music" row (the native UIA peer of the
/// same AutomationId is driven by HomeScreen).
const String kSettingsCustomMusicId = 'settings-custom-music';

class _CustomMusicRow extends StatelessWidget {
  const _CustomMusicRow({required this.path, required this.onPressed});

  final String? path;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final look = AppearanceScope.of(context);
    final label = customMusicValue(path);
    return Semantics(
      identifier: kSettingsCustomMusicId,
      value: label,
      child: ListTile(
        key: const Key(kSettingsCustomMusicId),
        contentPadding: EdgeInsets.zero,
        title: Text(
          'Custom music',
          style: TextStyle(
            color: look.panelText,
            fontWeight: FontWeight.w700,
            fontSize: 22,
          ),
        ),
        subtitle: Text(
          'Loop one of your own songs as home music. A picks a file',
          style: TextStyle(color: look.panelMuted),
        ),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  key: const Key('settings-custom-music-value'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: look.panelHeading,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.library_music_rounded, color: look.panelHeading),
            ],
          ),
        ),
        onTap: onPressed,
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    super.key,
    required this.label,
    required this.hint,
    required this.value,
    required this.onChanged,
    this.identifier,
  });

  final String label;
  final String hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Stable Semantics identifier (UIA AutomationId where the engine maps it).
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final tile = _buildTile(AppearanceScope.of(context));
    if (identifier == null) {
      return tile;
    }
    return Semantics(identifier: identifier, child: tile);
  }

  Widget _buildTile(HomeDeckAppearance look) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        label,
        style: TextStyle(
          color: look.panelText,
          fontWeight: FontWeight.w700,
          fontSize: 22,
        ),
      ),
      subtitle: Text(hint, style: TextStyle(color: look.panelMuted)),
      value: value,
      activeThumbColor: Colors.white,
      activeTrackColor: HomeDeckColors.cyan,
      onChanged: onChanged,
    );
  }
}

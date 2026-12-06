import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

class TileMenu extends StatelessWidget {
  const TileMenu({
    super.key,
    required this.scale,
    required this.onClose,
    required this.onAddGame,
    required this.onSettings,
    required this.onExit,
    this.title,
    this.app,
    this.onHome = false,
    this.pinned = false,
    this.onSearch,
    this.onRecents,
    this.onWidgets,
    this.onManageLibrary,
    this.onWifi,
    this.onBluetooth,
    this.onAddConsole,
    this.onRescanAll,
    this.onScanSteam,
    this.onScanStartMenu,
    this.onScanRoms,
    this.onScanEpic,
    this.onScanGog,
    this.onScanUbisoft,
    this.onScanEa,
    this.onScanBattlenet,
    this.onScanXbox,
    this.onReorder,
    this.onReorderConsoles,
    this.onHideEmptyPlatforms,
    this.hideEmptyPlatforms = true,
    this.onDynamicBorders,
    this.onManageMedia,
    this.onThemeEditor,
    this.onLayoutSelection,
    this.onFontSelection,
    this.onGlassBlur,
    this.onSelectionGradient,
    this.onHeroes,
    this.onPlatformIcons,
    this.onBackgroundOpacity,
    this.onRefreshHome,
    this.onNewPage,
    this.onNewCollection,
    this.onAddToCollection,
    this.onRemoveFromCollection,
    this.onRenameCollection,
    this.onDeleteCollection,
    this.onAddToHome,
    this.onRemoveFromHome,
    this.onMove,
    this.onDetails,
    this.onRemoveFromLibrary,
  });

  final double scale;
  final String? title;
  final AppRecord? app;
  final bool onHome;
  final bool pinned;
  final VoidCallback onClose;
  final VoidCallback onAddGame;
  final VoidCallback onSettings;
  final VoidCallback onExit;
  final VoidCallback? onSearch;
  /// Same path as bare **D** / `_openRecents` (closes menu first).
  final VoidCallback? onRecents;
  /// Home-only: close menu and open the empty Widgets panel.
  final VoidCallback? onWidgets;
  /// Library-only: close menu and open Settings (same path as Settings).
  final VoidCallback? onManageLibrary;
  /// Close menu and open Windows Settings Wi-Fi (`ms-settings:network-wifi`).
  final VoidCallback? onWifi;
  /// Close menu and open Windows Settings Bluetooth (`ms-settings:bluetooth`).
  final VoidCallback? onBluetooth;
  /// Library-only: close menu and open the Add game sheet (iiSU Add Console).
  final VoidCallback? onAddConsole;
  /// Library-only: run every storefront rescan in sequence (best-effort).
  final VoidCallback? onRescanAll;
  /// Library-only: same import path as Settings / harness **S**.
  final VoidCallback? onScanSteam;
  /// Library-only: same import path as Settings / harness **P**.
  final VoidCallback? onScanStartMenu;
  /// Library-only: same import path as Settings / harness **R**.
  final VoidCallback? onScanRoms;
  /// Library-only: same import path as Settings / harness **E**.
  final VoidCallback? onScanEpic;
  /// Library-only: same import path as Settings / harness **G**.
  final VoidCallback? onScanGog;
  /// Library-only: same import path as Settings / harness **U**.
  final VoidCallback? onScanUbisoft;
  /// Library-only: same import path as Settings / harness **O**.
  final VoidCallback? onScanEa;
  /// Library-only: same import path as Settings / harness **N**.
  final VoidCallback? onScanBattlenet;
  /// Library-only: same import path as Settings / harness **W**.
  final VoidCallback? onScanXbox;
  final VoidCallback? onReorder;
  /// Library root only: close menu and enter folder move mode.
  final VoidCallback? onReorderConsoles;
  /// Library-only: toggle persisted hide-empty-platforms preference.
  final VoidCallback? onHideEmptyPlatforms;
  /// Current hide-empty-platforms preference (checkmark when true).
  final bool hideEmptyPlatforms;
  /// Library-only: close menu and open the Dynamic Borders panel.
  final VoidCallback? onDynamicBorders;
  /// Library-only: close menu and open the Manage Media panel.
  final VoidCallback? onManageMedia;
  /// Home + Library: close menu and open the Theme editor panel.
  final VoidCallback? onThemeEditor;
  /// Home + Library: close menu and open the Layout selection panel.
  final VoidCallback? onLayoutSelection;

  /// Home + Library: close menu and open the Font selection panel.
  final VoidCallback? onFontSelection;
  /// Home + Library: close menu and open the Glass blur panel.
  final VoidCallback? onGlassBlur;
  /// Home + Library: close menu and open the Selection gradient panel.
  final VoidCallback? onSelectionGradient;
  /// Home + Library: close menu and open the Heroes panel.
  final VoidCallback? onHeroes;
  /// Home + Library: close menu and open the Platform icons panel.
  final VoidCallback? onPlatformIcons;
  /// Home + Library: close menu and open the Background opacity panel.
  final VoidCallback? onBackgroundOpacity;
  /// Home-only: jump to page 0 and clear move-mode (iiSU Customize Home).
  final VoidCallback? onRefreshHome;
  final VoidCallback? onNewPage;

  /// M73 named collections (Library folders).
  final VoidCallback? onNewCollection;
  final VoidCallback? onAddToCollection;
  final VoidCallback? onRemoveFromCollection;
  final VoidCallback? onRenameCollection;
  final VoidCallback? onDeleteCollection;
  final VoidCallback? onAddToHome;
  final VoidCallback? onRemoveFromHome;
  final VoidCallback? onMove;
  final VoidCallback? onDetails;
  final VoidCallback? onRemoveFromLibrary;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: {
        DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
          onInvoke: (_) {
            onClose();
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: Colors.black.withValues(alpha: 0.45),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Material(
                key: const Key('tile-menu'),
                color: const Color(0xFF1B2433),
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: const BorderSide(color: HomeDeckColors.cyan, width: 2),
                ),
                child: Padding(
                  padding: EdgeInsets.all(22 * scale),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            title ?? app?.displayName ?? 'Menu',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 22 * scale,
                            ),
                          ),
                          SizedBox(height: 12 * scale),
                          _row(
                            key: const Key('menu-add-game'),
                            label: 'Add game',
                            onTap: onAddGame,
                          ),
                          if (onAddConsole != null)
                            _row(
                              key: const Key('menu-add-console'),
                              label: 'Add Console',
                              onTap: onAddConsole!,
                            ),
                          if (onWidgets != null)
                            _row(
                              key: const Key('menu-widgets'),
                              label: 'Widgets',
                              onTap: onWidgets!,
                            ),
                          if (onSearch != null)
                            _row(
                              key: const Key('menu-search'),
                              label: 'Global Search',
                              onTap: onSearch!,
                            ),
                          if (onRecents != null)
                            _row(
                              key: const Key('menu-recents'),
                              label: 'Recents',
                              onTap: onRecents!,
                            ),
                          if (onReorder != null)
                            _row(
                              key: const Key('menu-reorder'),
                              label: 'Reorder home',
                              onTap: onReorder!,
                            ),
                          if (onReorderConsoles != null)
                            _row(
                              key: const Key('menu-reorder-consoles'),
                              label: 'Reorder consoles',
                              onTap: onReorderConsoles!,
                            ),
                          if (onHideEmptyPlatforms != null)
                            _row(
                              key: const Key('menu-hide-empty-platforms'),
                              label: 'Hide empty platforms',
                              onTap: onHideEmptyPlatforms!,
                              checked: hideEmptyPlatforms,
                            ),
                          if (onRefreshHome != null)
                            _row(
                              key: const Key('menu-refresh-home'),
                              label: 'Refresh Home',
                              onTap: onRefreshHome!,
                            ),
                          if (onNewCollection != null)
                            _row(
                              key: const Key('menu-new-collection'),
                              label: 'New collection',
                              onTap: onNewCollection!,
                            ),
                          if (onNewPage != null)
                            _row(
                              key: const Key('menu-new-page'),
                              label: 'New Home page',
                              onTap: onNewPage!,
                            ),
                          if (app != null && !pinned && onAddToHome != null)
                            _row(
                              key: const Key('menu-add-to-home'),
                              label: 'Add to Home',
                              onTap: onAddToHome!,
                            ),
                          if (app != null && pinned && onRemoveFromHome != null)
                            _row(
                              key: const Key('menu-remove-from-home'),
                              label: 'Remove from Home',
                              onTap: onRemoveFromHome!,
                            ),
                          if (onHome && app != null && onMove != null)
                            _row(
                              key: const Key('menu-move'),
                              label: 'Move',
                              onTap: onMove!,
                            ),
                          if (app != null && onDetails != null)
                            _row(
                              key: const Key('menu-details'),
                              label: 'Details',
                              onTap: onDetails!,
                            ),
                          if (app != null && onAddToCollection != null)
                            _row(
                              key: const Key('menu-add-to-collection'),
                              label: 'Add to collection',
                              onTap: onAddToCollection!,
                            ),
                          if (app != null && onRemoveFromCollection != null)
                            _row(
                              key: const Key('menu-remove-from-collection'),
                              label: 'Remove from collection',
                              onTap: onRemoveFromCollection!,
                            ),
                          if (onRenameCollection != null)
                            _row(
                              key: const Key('menu-rename-collection'),
                              label: 'Rename collection',
                              onTap: onRenameCollection!,
                            ),
                          if (onDeleteCollection != null)
                            _row(
                              key: const Key('menu-delete-collection'),
                              label: 'Delete collection',
                              onTap: onDeleteCollection!,
                            ),
                          if (onRemoveFromLibrary != null)
                            _row(
                              key: const Key('menu-remove-library'),
                              label: 'Remove from Library',
                              onTap: onRemoveFromLibrary!,
                            ),
                          // Library rescans after tile actions so Add to Home /
                          // Details stay on-screen when many storefront rows
                          // force the menu to scroll.
                          if (onRescanAll != null)
                            _row(
                              key: const Key('menu-rescan-all'),
                              label: 'Rescan all',
                              onTap: onRescanAll!,
                            ),
                          if (onScanSteam != null)
                            _row(
                              key: const Key('menu-scan-steam'),
                              label: 'Rescan Steam',
                              onTap: onScanSteam!,
                            ),
                          if (onScanStartMenu != null)
                            _row(
                              key: const Key('menu-scan-start-menu'),
                              label: 'Rescan Start Menu',
                              onTap: onScanStartMenu!,
                            ),
                          if (onScanRoms != null)
                            _row(
                              key: const Key('menu-scan-roms'),
                              label: 'Rescan ROM folder',
                              onTap: onScanRoms!,
                            ),
                          if (onScanEpic != null)
                            _row(
                              key: const Key('menu-scan-epic'),
                              label: 'Rescan Epic Games',
                              onTap: onScanEpic!,
                            ),
                          if (onScanGog != null)
                            _row(
                              key: const Key('menu-scan-gog'),
                              label: 'Rescan GOG',
                              onTap: onScanGog!,
                            ),
                          if (onScanUbisoft != null)
                            _row(
                              key: const Key('menu-scan-ubisoft'),
                              label: 'Rescan Ubisoft Connect',
                              onTap: onScanUbisoft!,
                            ),
                          if (onScanEa != null)
                            _row(
                              key: const Key('menu-scan-ea'),
                              label: 'Rescan EA App',
                              onTap: onScanEa!,
                            ),
                          if (onScanBattlenet != null)
                            _row(
                              key: const Key('menu-scan-battlenet'),
                              label: 'Rescan Battle.net',
                              onTap: onScanBattlenet!,
                            ),
                          if (onScanXbox != null)
                            _row(
                              key: const Key('menu-scan-xbox'),
                              label: 'Rescan Xbox / Microsoft Store',
                              onTap: onScanXbox!,
                            ),
                          _row(
                            key: const Key('menu-settings'),
                            label: 'Settings',
                            onTap: onSettings,
                          ),
                          if (onManageLibrary != null)
                            _row(
                              key: const Key('menu-manage-library'),
                              label: 'Manage Library',
                              onTap: onManageLibrary!,
                            ),
                          if (onThemeEditor != null)
                            _row(
                              key: const Key('menu-theme-editor'),
                              label: 'Theme editor',
                              onTap: onThemeEditor!,
                            ),
                          if (onLayoutSelection != null)
                            _row(
                              key: const Key('menu-layout-selection'),
                              label: 'Layout selection',
                              onTap: onLayoutSelection!,
                            ),
                          if (onFontSelection != null)
                            _row(
                              key: const Key('menu-font-selection'),
                              label: 'Font selection',
                              onTap: onFontSelection!,
                            ),
                          if (onGlassBlur != null)
                            _row(
                              key: const Key('menu-glass-blur'),
                              label: 'Glass blur',
                              onTap: onGlassBlur!,
                            ),
                          if (onSelectionGradient != null)
                            _row(
                              key: const Key('menu-selection-gradient'),
                              label: 'Selection gradient',
                              onTap: onSelectionGradient!,
                            ),
                          if (onHeroes != null)
                            _row(
                              key: const Key('menu-heroes'),
                              label: 'Heroes',
                              onTap: onHeroes!,
                            ),
                          if (onPlatformIcons != null)
                            _row(
                              key: const Key('menu-platform-icons'),
                              label: 'Platform icons',
                              onTap: onPlatformIcons!,
                            ),
                          if (onBackgroundOpacity != null)
                            _row(
                              key: const Key('menu-background-opacity'),
                              label: 'Background opacity',
                              onTap: onBackgroundOpacity!,
                            ),
                          if (onDynamicBorders != null)
                            _row(
                              key: const Key('menu-dynamic-borders'),
                              label: 'Dynamic Borders',
                              onTap: onDynamicBorders!,
                            ),
                          if (onManageMedia != null)
                            _row(
                              key: const Key('menu-manage-media'),
                              label: 'Manage Media',
                              onTap: onManageMedia!,
                            ),
                          if (onWifi != null)
                            _row(
                              key: const Key('menu-wifi'),
                              label: 'Wi-Fi',
                              onTap: onWifi!,
                            ),
                          if (onBluetooth != null)
                            _row(
                              key: const Key('menu-bluetooth'),
                              label: 'Bluetooth',
                              onTap: onBluetooth!,
                            ),
                          _row(
                            key: const Key('settings-exit'),
                            label: 'Exit  ·  Power',
                            onTap: onExit,
                            danger: true,
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: onClose,
                              child: const Text('Close  ·  B'),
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
    );
  }

  Widget _row({
    required Key key,
    required String label,
    required VoidCallback onTap,
    bool danger = false,
    bool checked = false,
  }) {
    // Ally UIA: expose AutomationId (identifier) + Name + Invoke. ListTile
    // Key alone is not a reliable Windows AutomationId.
    final String? id = key is ValueKey<String> ? key.value : null;
    return Semantics(
      key: key,
      identifier: id,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: ListTile(
        title: Text(
          label,
          style: TextStyle(
            color: danger ? HomeDeckColors.danger : Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        trailing: checked
            ? const Icon(Icons.check, color: HomeDeckColors.cyan)
            : null,
        onTap: onTap,
      ),
    );
  }
}

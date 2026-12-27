import 'dart:io';

import 'package:homedeck/ui/on_screen_keyboard.dart';

import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Selection is owned by HomeScreen's runner/gamepad route, just like detail.
class GameMediaPanel extends StatelessWidget {
  const GameMediaPanel({
    super.key,
    required this.session,
    required this.art,
    required this.onClose,
    this.icon,
  });
  final MediaSession session;
  final GameArt? art;
  final File? icon;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final s = session;
    return Material(
      key: const Key('game-media-panel'),
      color: HomeDeckColors.canvasDeep,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Manage Media · ${s.title}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: s.canGoBack ? onClose : null,
                    child: const Text('Back · B'),
                  ),
                ],
              ),
              Text(
                s.online
                    ? 'SteamGridDB · Optional online covers. Search sends this game title only when selected.'
                    : s.browser
                    ? s.path
                    : 'Choose an image or reset a slot to its resolved default.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: HomeDeckColors.muted),
              ),
              const SizedBox(height: 12),
              if (s.busy) const LinearProgressIndicator(),
              Expanded(
                child: s.online
                    ? _online()
                    : s.browser
                    ? _browser(context)
                    : _slots(),
              ),
              Text(
                s.message,
                key: const Key('media-feedback'),
                style: const TextStyle(
                  color: HomeDeckColors.cyan,
                  fontSize: 16,
                ),
              ),
              Text(
                s.browser
                    ? 'D-pad Move · A Choose · B Cancel · LB/RB Folders'
                    : 'D-pad Move · A Select · B Back',
                style: const TextStyle(color: HomeDeckColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _image(String? path, {double width = 100, double height = 76}) =>
      SizedBox(
        width: width,
        height: height,
        child: path == null
            ? const Icon(Icons.image_outlined, color: HomeDeckColors.muted)
            : Image(
                image: artImage(File(path), width: 240),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: HomeDeckColors.muted,
                ),
              ),
      );

  // These six controller rows must exist even when outside the viewport so
  // the selected row can reveal itself after layout at small logical sizes.
  Widget _slots() => LayoutBuilder(
    builder: (context, constraints) => ScrollConfiguration(
      // Stretch moves painted rows outside the controller reveal bounds.
      behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final slot in ArtSlot.values)
              _revealSelection(
                session.row == slot.index,
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: _slot(slot, compact: constraints.maxWidth < 720),
                ),
              ),
            _button('Close', 'media-close', session.row == 4, onClose),
            _button(
              'SteamGridDB covers…',
              'media-online',
              session.row == 5,
              session.openOnline,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _slot(ArtSlot slot, {required bool compact}) {
    final preview = _image(
      art?.pathFor(slot) ?? (slot == ArtSlot.icon ? icon?.path : null),
      width: compact ? 76 : 100,
      height: compact ? 56 : 76,
    );
    final label = Text(
      '${slot.name.toUpperCase()} · ${_source(slot)}',
      key: Key('media-slot-${slot.name}'),
      style: const TextStyle(color: Colors.white),
    );
    final choose = _button(
      'Choose image…',
      'media-choose-${slot.name}',
      session.row == slot.index && session.column == 0,
      () => session.choose(slot),
    );
    final reset = _button(
      'Reset to default',
      'media-reset-${slot.name}',
      session.row == slot.index && session.column == 1,
      () => session.reset(slot),
    );
    // Keep both controller actions on one line at narrow logical widths;
    // the preview and source move above them instead of squeezing the label.
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              preview,
              const SizedBox(width: 12),
              Expanded(child: label),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: choose),
              const SizedBox(width: 12),
              Expanded(child: reset),
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        preview,
        const SizedBox(width: 12),
        Expanded(child: label),
        choose,
        const SizedBox(width: 12),
        reset,
      ],
    );
  }

  Object get _selection => (
    session.online,
    session.browser,
    session.enteringKey,
    session.row,
    session.column,
    session.onlineRow,
    session.keyFocus,
  );

  Widget _revealSelection(bool selected, Widget child) => Builder(
    builder: (context) {
      if (selected) {
        final selection = _selection;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // A later controller move or leaving this screen supersedes the
          // queued reveal. Jump immediately, without competing animations.
          if (context.mounted && selection == _selection) {
            Scrollable.ensureVisible(context, alignment: 0.5);
          }
        });
      }
      return child;
    },
  );

  Widget _online() {
    final s = session;
    if (s.enteringKey) {
      return ListView(
        children: [
          const Text(
            'SteamGridDB API key · 32 hexadecimal characters',
            style: TextStyle(color: Colors.white),
          ),
          const Text(
            'Stored in Windows Credential Manager for this user. Type on your keyboard or use D-pad and A. B cancels.',
            style: TextStyle(color: HomeDeckColors.muted),
          ),
          Text(
            s.maskedKey,
            key: const Key('media-key-masked'),
            style: const TextStyle(color: Colors.white, fontSize: 24),
          ),
          OnScreenKeyboard(
            keyPrefix: 'media-key',
            row: s.keyFocus ~/ 8,
            col: s.keyFocus % 8,
            scale: 0.8,
            rows: MediaSession.keyRows,
            onTap: (r, c) => s.pressKey(r, c),
            selectedKeyBuilder: (child) => _revealSelection(true, child),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _button(
                  'Save cover',
                  'media-online-save',
                  s.onlineRow == 0,
                  s.saveOnline,
                ),
                _button(
                  'Search: ${s.title}',
                  'media-online-search',
                  s.onlineRow == 1,
                  s.searchOnline,
                ),
                _button(
                  'Add / replace API key',
                  'media-online-key',
                  s.onlineRow == 2,
                  s.editKey,
                ),
                _button(
                  'Remove API key',
                  'media-online-remove-key',
                  s.onlineRow == 3,
                  s.removeKey,
                ),
                for (var i = 0; i < s.onlineChoices.length; i++)
                  _button(
                    s.onlineChoices[i].label,
                    'media-online-choice-$i',
                    s.onlineRow == i + 4,
                    () => s.selectOnline(i),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: s.preview == null
              ? const Text(
                  'Create your own API key at steamgriddb.com/profile/preferences. Choose a matching game, then a cover. A downloads a preview. Save cover replaces the cover override; Reset to default removes it.',
                  style: TextStyle(color: HomeDeckColors.muted),
                )
              : Column(
                  children: [
                    Expanded(
                      child: Image.memory(s.preview!, fit: BoxFit.contain),
                    ),
                    Text(
                      s.previewChoice?.label ?? '',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  String _source(ArtSlot slot) {
    final source = art?.sourceFor(slot) ?? ArtSource.placeholder;
    return switch (source) {
      ArtSource.custom => 'user override',
      ArtSource.steam => 'Steam cache',
      ArtSource.gog => 'GOG cache',
      ArtSource.icon => 'exe icon',
      ArtSource.placeholder => 'placeholder',
      ArtSource.online => 'SteamGridDB (automatic)',
    };
  }

  Widget _button(
    String label,
    String key,
    bool selected,
    VoidCallback action,
  ) => Semantics(
    selected: selected,
    child: _revealSelection(
      selected &&
          !session.enteringKey &&
          (session.online || session.row >= ArtSlot.values.length),
      OutlinedButton(
        key: Key(key),
        onPressed: session.busy ? null : action,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: selected
              ? HomeDeckColors.deepIndigo
              : Colors.transparent,
          side: BorderSide(
            color: selected ? HomeDeckColors.cyan : HomeDeckColors.muted,
            width: selected ? 3 : 1,
          ),
        ),
        child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    ),
  );

  Widget _browser(BuildContext context) =>
      _MediaBrowser(session: session, image: _image);
}

class _MediaBrowser extends StatefulWidget {
  const _MediaBrowser({required this.session, required this.image});
  final MediaSession session;
  final Widget Function(String?, {double width, double height}) image;
  @override
  State<_MediaBrowser> createState() => _MediaBrowserState();
}

class _MediaBrowserState extends State<_MediaBrowser> {
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final session = widget.session;
      final extent = ((constraints.maxWidth - 36) / 4) / 1.6 + 12;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final top = (session.focus ~/ 4) * extent;
        final bottom = top + extent;
        final offset = _scroll.offset;
        final viewport = _scroll.position.viewportDimension;
        if (top < offset || bottom > offset + viewport) {
          _scroll.jumpTo(
            (top < offset ? top : bottom - viewport).clamp(
              0,
              _scroll.position.maxScrollExtent,
            ),
          );
        }
      });
      return GridView.builder(
        controller: _scroll,
        key: const Key('media-browser'),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          childAspectRatio: 1.6,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: session.entries.length,
        itemBuilder: (context, index) {
          final entry = session.entries[index];
          final selected = session.focus == index;
          return Semantics(
            selected: selected,
            button: true,
            label: entry.name,
            child: GestureDetector(
              key: Key('media-entry-$index'),
              onTap: session.busy
                  ? null
                  : () {
                      session.focus = index;
                      session.confirm();
                    },
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: selected
                        ? HomeDeckColors.cyan
                        : HomeDeckColors.muted,
                    width: selected ? 3 : 1,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: entry.folder
                          ? const Icon(
                              Icons.folder,
                              color: HomeDeckColors.cyan,
                              size: 42,
                            )
                          : widget.image(entry.path, width: double.infinity),
                    ),
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

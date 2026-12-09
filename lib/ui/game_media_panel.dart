import 'dart:io';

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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: s.busy ? null : onClose,
                    child: const Text('Back · B'),
                  ),
                ],
              ),
              Text(
                s.browser ? s.path : 'Choose an image or reset a slot to its resolved default.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: HomeDeckColors.muted),
              ),
              const SizedBox(height: 12),
              if (s.busy) const LinearProgressIndicator(),
              Expanded(child: s.browser ? _browser(context) : _slots()),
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
                image: ResizeImage(
                  ArtFileImage(File(path)),
                  width: 240,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: HomeDeckColors.muted,
                ),
              ),
      );

  Widget _slots() => ListView(
    children: [
      for (final slot in ArtSlot.values)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              _image(
                art?.pathFor(slot) ??
                    (slot == ArtSlot.icon ? icon?.path : null),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${slot.name.toUpperCase()} · ${_source(slot)}',
                  key: Key('media-slot-${slot.name}'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              _button(
                'Choose image…',
                'media-choose-${slot.name}',
                session.row == slot.index && session.column == 0,
                () => session.choose(slot),
              ),
              const SizedBox(width: 12),
              _button(
                'Reset to default',
                'media-reset-${slot.name}',
                session.row == slot.index && session.column == 1,
                () => session.reset(slot),
              ),
            ],
          ),
        ),
      _button('Close', 'media-close', session.row == 4, onClose),
    ],
  );

  String _source(ArtSlot slot) {
    final source = art?.sourceFor(slot) ?? ArtSource.placeholder;
    if (slot == ArtSlot.icon && source == ArtSource.placeholder && icon != null) {
      return 'exe icon';
    }
    return switch (source) {
      ArtSource.custom => 'user override',
      ArtSource.steam => 'Steam cache',
      ArtSource.gog => 'GOG cache',
      ArtSource.icon => 'exe icon',
      ArtSource.placeholder => 'placeholder',
    };
  }

  Widget _button(
    String label,
    String key,
    bool selected,
    VoidCallback action,
  ) => Semantics(
    selected: selected,
    child: OutlinedButton(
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
      child: Text(label),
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

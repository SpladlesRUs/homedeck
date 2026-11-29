import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';

class LibrarySection {
  const LibrarySection({required this.title, required this.apps});

  final String title;
  final List<AppRecord> apps;
}

List<LibrarySection> groupLibrary(
  List<AppRecord> apps, {
  required LibraryGroupMode mode,
}) {
  final buckets = <String, List<AppRecord>>{};
  for (final app in apps) {
    final title = SourceInference.groupTitle(
      kind: app.kind,
      mode: mode,
      console: app.console,
      store: app.store,
    );
    buckets.putIfAbsent(title, () => []).add(app);
  }
  for (final list in buckets.values) {
    list.sort(
      (a, b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
    );
  }
  final order = mode == LibraryGroupMode.console
      ? <String>[
          for (final console in ConsoleSystem.values) console.label,
          'Native',
        ]
      : <String>[
          for (final store in Storefront.values) store.label,
          'Emulated',
        ];
  return [
    for (final title in order)
      if (buckets[title] != null && buckets[title]!.isNotEmpty)
        LibrarySection(
          title: title,
          apps: List<AppRecord>.unmodifiable(buckets[title]!),
        ),
  ];
}

/// Reorders [sections] by [customOrder] titles. Unknown titles are skipped;
/// sections missing from [customOrder] append in their original order.
List<LibrarySection> applyFolderOrder(
  List<LibrarySection> sections,
  List<String> customOrder,
) {
  if (customOrder.isEmpty || sections.isEmpty) {
    return sections;
  }
  final byTitle = {for (final section in sections) section.title: section};
  final result = <LibrarySection>[];
  final used = <String>{};
  for (final title in customOrder) {
    final section = byTitle[title];
    if (section != null) {
      result.add(section);
      used.add(title);
    }
  }
  for (final section in sections) {
    if (!used.contains(section.title)) {
      result.add(section);
    }
  }
  return result;
}

String slugForGroupTitle(String title) {
  for (final console in ConsoleSystem.values) {
    if (console.label == title) {
      return console.slug;
    }
  }
  for (final store in Storefront.values) {
    if (store.label == title) {
      return store.slug;
    }
  }
  if (title == 'Native') {
    return 'native';
  }
  if (title == 'Emulated') {
    return 'emulated';
  }
  return title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
}

String folderFocusId(String title) =>
    '__homedeck_folder_${slugForGroupTitle(title)}';

bool isFolderFocusId(String id) => id.startsWith('__homedeck_folder_');

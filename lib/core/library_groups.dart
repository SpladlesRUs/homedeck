import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';

class LibrarySection {
  const LibrarySection({
    required this.title,
    required this.apps,
    this.collectionId,
  });

  final String title;
  final List<AppRecord> apps;

  /// Set for an M73 named collection (its [GameCollection.id]); null for a
  /// store / console folder.
  final String? collectionId;

  bool get isCollection => collectionId != null;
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
///
/// When [includeEmptyFromOrder] is true, known platform titles that appear in
/// [customOrder] but have no games become empty [LibrarySection]s (iiSU Hide
/// Empty Consoles off). Does not invent every enum label — only tracked order.
List<LibrarySection> applyFolderOrder(
  List<LibrarySection> sections,
  List<String> customOrder, {
  bool includeEmptyFromOrder = false,
}) {
  if (customOrder.isEmpty) {
    return sections;
  }
  if (sections.isEmpty && !includeEmptyFromOrder) {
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
    } else if (includeEmptyFromOrder && isKnownGroupTitle(title)) {
      result.add(LibrarySection(title: title, apps: const []));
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

/// True for console/store labels [groupLibrary] can emit (plus Native/Emulated).
bool isKnownGroupTitle(String title) {
  for (final console in ConsoleSystem.values) {
    if (console.label == title) {
      return true;
    }
  }
  for (final store in Storefront.values) {
    if (store.label == title) {
      return true;
    }
  }
  return title == 'Native' || title == 'Emulated';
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
  return folderSlugOf(title);
}

/// Generic folder slug: lowercase, every run of other characters one `-`.
String folderSlugOf(String title) =>
    title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

/// True when [slug] is a store / console folder's slug (or the generic slug
/// of its title), so a collection with that slug would share its focus id.
bool isReservedFolderSlug(String slug) {
  for (final console in ConsoleSystem.values) {
    if (console.slug == slug || folderSlugOf(console.label) == slug) {
      return true;
    }
  }
  for (final store in Storefront.values) {
    if (store.slug == slug || folderSlugOf(store.label) == slug) {
      return true;
    }
  }
  return slug == 'native' || slug == 'emulated';
}

String folderFocusId(String title) =>
    '__homedeck_folder_${slugForGroupTitle(title)}';

bool isFolderFocusId(String id) => id.startsWith('__homedeck_folder_');

/// Fixed-size grid pages for Library folders and the Library root.
///
/// The visible grid is `columns × rows`; the page shown is the one holding
/// the focused cell, so D-pad focus can never sit on a tile that is not on
/// screen.
class GridPager {
  const GridPager({
    required this.total,
    required this.columns,
    required this.rows,
  });

  final int total;
  final int columns;
  final int rows;

  int get pageSize => columns * rows;

  int get pageCount => total <= 0 ? 1 : (total + pageSize - 1) ~/ pageSize;

  /// Page holding [index]; a missing focus (`-1`) shows page 0.
  int pageOf(int index) {
    if (index < 0) {
      return 0;
    }
    return (index ~/ pageSize).clamp(0, pageCount - 1);
  }

  /// First cell index on [page].
  int firstOn(int page) => page.clamp(0, pageCount - 1) * pageSize;

  /// One past the last cell index on [page].
  int endOf(int page) {
    final end = firstOn(page) + pageSize;
    return end > total ? total : end;
  }

  bool hasPrevious(int page) => page > 0;

  bool hasNext(int page) => page < pageCount - 1;

  /// Index to focus after paging by [delta] pages from [index]: the same
  /// row/column on the target page, clamped to the last cell.
  int pageJump(int index, int delta) {
    if (total <= 0) {
      return -1;
    }
    final from = index < 0 ? 0 : index;
    final target = (pageOf(from) + delta).clamp(0, pageCount - 1);
    if (target == pageOf(from)) {
      return from;
    }
    final offset = from - firstOn(pageOf(from));
    final next = firstOn(target) + offset;
    return next >= total ? total - 1 : next;
  }
}

/// UIA Name of the `library-folder-page` peer and the on-screen indicator
/// source, e.g. `Steam: page 2 of 5, games 10-18 of 42, focused Portal 2`.
String folderPageStatus({
  required String title,
  required GridPager pager,
  required int page,
  String? focusedName,
}) {
  final first = pager.total == 0 ? 0 : pager.firstOn(page) + 1;
  final last = pager.endOf(page);
  final buffer = StringBuffer(
    '$title: page ${page + 1} of ${pager.pageCount}, '
    'games $first-$last of ${pager.total}',
  );
  if (focusedName != null && focusedName.isNotEmpty) {
    buffer.write(', focused $focusedName');
  }
  return buffer.toString();
}

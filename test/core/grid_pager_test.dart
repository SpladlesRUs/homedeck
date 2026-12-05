import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/grid_pager.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';

void main() {
  const pager = GridPager(total: 14, columns: 3, rows: 3);

  test('pages hold columns × rows cells; the last page is partial', () {
    expect(pager.pageSize, 9);
    expect(pager.pageCount, 2);
    expect(pager.firstOn(0), 0);
    expect(pager.endOf(0), 9);
    expect(pager.firstOn(1), 9);
    expect(pager.endOf(1), 14);
    expect(pager.hasPrevious(0), isFalse);
    expect(pager.hasNext(0), isTrue);
    expect(pager.hasNext(1), isFalse);
  });

  test('the page follows the focused index', () {
    expect(pager.pageOf(-1), 0);
    expect(pager.pageOf(0), 0);
    expect(pager.pageOf(8), 0);
    expect(pager.pageOf(9), 1);
    expect(pager.pageOf(13), 1);
    expect(pager.pageOf(99), 1);
  });

  test('empty and exact-fit grids', () {
    const empty = GridPager(total: 0, columns: 3, rows: 3);
    expect(empty.pageCount, 1);
    expect(empty.endOf(0), 0);
    expect(empty.pageJump(-1, 1), -1);
    const exact = GridPager(total: 9, columns: 3, rows: 3);
    expect(exact.pageCount, 1);
    expect(exact.pageJump(4, 1), 4);
  });

  test('pageJump keeps row/column and clamps to the last cell', () {
    expect(pager.pageJump(0, 1), 9);
    expect(pager.pageJump(4, 1), 13);
    expect(pager.pageJump(7, 1), 13);
    expect(pager.pageJump(13, -1), 4);
    expect(pager.pageJump(9, 1), 9);
    expect(pager.pageJump(2, -1), 2);
    expect(pager.pageJump(-1, 1), 9);
  });

  test('folderPageStatus is the library-folder-page UIA Name', () {
    expect(
      folderPageStatus(
        title: 'Epic Games',
        pager: pager,
        page: 1,
        focusedName: 'Paging Game 10',
      ),
      'Epic Games: page 2 of 2, games 10-14 of 14, focused Paging Game 10',
    );
    expect(
      folderPageStatus(title: 'Native', pager: pager, page: 0),
      'Native: page 1 of 2, games 1-9 of 14',
    );
  });

  test('LibraryPeerState sends empty strings for hidden peers', () {
    expect(const LibraryPeerState().toMap(), {
      'libraryTab': false,
      'openFolder': '',
      'folderStatus': '',
    });
    expect(
      const LibraryPeerState(openFolder: 'Steam'),
      const LibraryPeerState(openFolder: 'Steam'),
    );
    expect(
      const LibraryPeerState(libraryTab: true),
      isNot(const LibraryPeerState()),
    );
  });
}

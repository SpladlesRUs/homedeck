import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_groups.dart';

void main() {
  for (final replacement in ['Arcade Zulu', 'Zulu', null, 'replacement']) {
    testWidgets(
      'reindex retains collection identity or falls back: $replacement',
      (tester) async {
        String? name = 'Arcade Picks';
        final session = SearchSession(
          buildIndex: () => buildSearchIndex(
            const [],
            collections: [
              LibrarySection(
                title: 'Arcade Other',
                collectionId: 'other',
                apps: const [],
              ),
              if (name != null)
                LibrarySection(
                  title: name == 'replacement' ? 'Arcade Picks' : name,
                  collectionId: name == 'replacement' ? 'new-id' : 'held',
                  apps: const [],
                ),
            ],
          ),
        );
        addTearDown(session.dispose);
        session.type('arcade');
        session.flush();
        session.focusResult(1);
        expect(session.focusedHit?.collectionId, 'held');
        final focus = (
          session.filter,
          session.keyboardVisible,
          session.keyRow,
          session.keyCol,
          session.chipsFocused,
          session.chipIndex,
        );
        name = replacement;
        session.reindex();
        expect(session.query, 'arcade');
        expect((
          session.filter,
          session.keyboardVisible,
          session.keyRow,
          session.keyCol,
          session.chipsFocused,
          session.chipIndex,
        ), focus);
        if (replacement == 'Arcade Zulu') {
          expect(session.focusedHit?.collectionId, 'held');
          expect(session.focusedHit?.title, replacement);
          expect(session.resultIndex, 1);
        } else {
          expect(session.focusedHit?.collectionId, 'other');
          expect(session.resultIndex, 0);
          expect(
            session.results.any((hit) => hit.collectionId == 'held'),
            isFalse,
          );
        }
      },
    );
  }
}

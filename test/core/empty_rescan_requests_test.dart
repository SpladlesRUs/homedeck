import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/empty_rescan_requests.dart';

void main() {
  group('EmptyRescanRequests (M66 re-sent kicks)', () {
    test('first delivery of a seq is accepted, repeats are not', () {
      final requests = EmptyRescanRequests();
      expect(requests.accept(1), isTrue);
      expect(requests.accept(1), isFalse);
      expect(requests.accept(1), isFalse);
      expect(requests.lastSeq, 1);
    });

    test('a later Invoke in the same process is a new request', () {
      final requests = EmptyRescanRequests();
      expect(requests.accept(1), isTrue);
      expect(requests.accept(2), isTrue);
      expect(requests.accept(2), isFalse);
      expect(requests.lastSeq, 2);
    });

    test('a late kick for an older seq does not start another rescan', () {
      final requests = EmptyRescanRequests();
      expect(requests.accept(3), isTrue);
      expect(requests.accept(2), isFalse);
      expect(requests.lastSeq, 3);
    });

    test('seq 0 (no seq from the runner) is always accepted', () {
      final requests = EmptyRescanRequests();
      expect(requests.accept(0), isTrue);
      expect(requests.accept(0), isTrue);
      expect(requests.lastSeq, 0);
    });
  });
}

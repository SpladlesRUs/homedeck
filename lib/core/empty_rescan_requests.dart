/// M66: the Windows runner re-sends one empty-rescan request (same `seq`)
/// until Dart acks it, so a slow ack can deliver it more than once. Only
/// the first delivery of each `seq` starts Rescan all.
class EmptyRescanRequests {
  int _lastSeq = 0;

  /// Highest request seq accepted so far (0 before any).
  int get lastSeq => _lastSeq;

  /// True the first time [seq] arrives; repeats and older seqs are false.
  /// `seq <= 0` (no seq from the runner) is always treated as new.
  bool accept(int seq) {
    if (seq <= 0) {
      return true;
    }
    if (seq <= _lastSeq) {
      return false;
    }
    _lastSeq = seq;
    return true;
  }
}

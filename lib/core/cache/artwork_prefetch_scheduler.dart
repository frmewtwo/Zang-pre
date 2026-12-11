import 'dart:async';

/// One queued speculative artwork load.
class _PrefetchJob {
  _PrefetchJob(this.key, this.priority, this.generation, this.load);

  final String key;

  /// Lower runs first (visible/immediately-upcoming content wins).
  final int priority;
  final int generation;
  final Future<void> Function() load;
  final Completer<void> done = Completer<void>();
}

/// Bounded, deduplicating scheduler for speculative poster prefetches (P0.4).
///
/// Replaces ContentRow's unbounded `precacheImage` fan-out (every built item
/// queued up to six more, per row, with no cross-row dedup and no way to drop
/// stale work after a catalogue/profile/source switch):
///
///  * at most [maxConcurrent] loads/decodes run at once;
///  * duplicate keys (same resolved artwork identity) collapse to one job;
///  * [invalidate] bumps the generation — queued jobs from the old
///    catalogue/profile/poster settings are dropped, never started;
///  * queued jobs run lowest-[priority] first, so the posters about to
///    scroll in decode before far-off ones.
///
/// This bounds only speculative work. Actual rendering loads are untouched
/// (a card that scrolls in loads itself immediately, scheduler or not), and
/// playback/provider requests never go through here.
class ArtworkPrefetchScheduler {
  ArtworkPrefetchScheduler({this.maxConcurrent = 4});

  /// The shared scheduler ContentRow prefetches through.
  static final ArtworkPrefetchScheduler global = ArtworkPrefetchScheduler();

  final int maxConcurrent;

  int _generation = 0;
  int _active = 0;
  final Map<String, _PrefetchJob> _pending = <String, _PrefetchJob>{};
  final Set<String> _runningKeys = <String>{};

  // Observability for diagnostics/tests (not user-facing).
  int scheduledCount = 0;
  int dedupedCount = 0;
  int droppedStaleCount = 0;
  int completedCount = 0;
  int maxObservedConcurrency = 0;

  int get generation => _generation;
  int get pendingCount => _pending.length;
  int get activeCount => _active;
  bool get isIdle => _pending.isEmpty && _active == 0;

  /// Queue [load] for [key] unless an identical job is already pending or
  /// running. Returns whether the job was accepted. The returned future
  /// completes when the job runs (or is dropped as stale) — callers treat
  /// prefetch as fire-and-forget, so errors are swallowed inside [load]'s
  /// own handling; a throwing loader still completes (best effort).
  bool schedule(String key, int priority, Future<void> Function() load) {
    if (_runningKeys.contains(key) || _pending.containsKey(key)) {
      dedupedCount++;
      return false;
    }
    final job = _PrefetchJob(key, priority, _generation, load);
    _pending[key] = job;
    scheduledCount++;
    _pump();
    return true;
  }

  /// Drop everything queued and make already-queued work stale. Running
  /// loads are not cancellable (a decode in flight finishes into the image
  /// cache harmlessly); they simply stop counting against the new
  /// generation's dedup set once done. Call on catalogue, profile, source
  /// or poster-setting changes.
  void invalidate() {
    _generation++;
    final stale = _pending.values.toList(growable: false);
    _pending.clear();
    droppedStaleCount += stale.length;
    for (final job in stale) {
      if (!job.done.isCompleted) job.done.complete();
    }
  }

  /// Completes once nothing is pending or running (test/diagnostic aid).
  Future<void> whenIdle() async {
    while (!isIdle) {
      final pending = _pending.values.map((j) => j.done.future).toList();
      final running = _runningKeys.toList();
      if (pending.isEmpty && running.isEmpty) return;
      await Future.wait<void>([
        ...pending,
        // Running jobs surface through their own completion below; a
        // microtask yield keeps this from spinning if a loader never
        // registers a completer we can await.
        Future<void>.delayed(Duration.zero),
      ]);
      if (running.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }
  }

  void _pump() {
    while (_active < maxConcurrent && _pending.isNotEmpty) {
      _PrefetchJob? next;
      for (final job in _pending.values) {
        if (job.generation != _generation) continue;
        if (next == null || job.priority < next.priority) next = job;
      }
      if (next == null) return;
      _pending.remove(next.key);
      _run(next);
    }
  }

  Future<void> _run(_PrefetchJob job) async {
    _active++;
    _runningKeys.add(job.key);
    if (_active > maxObservedConcurrency) {
      maxObservedConcurrency = _active;
    }
    try {
      await job.load();
      completedCount++;
    } catch (_) {
      // Speculative by definition: a failed warm-up just means the card
      // loads itself when it scrolls in.
    } finally {
      _active--;
      _runningKeys.remove(job.key);
      if (!job.done.isCompleted) job.done.complete();
      _pump();
    }
  }

  /// Test/reset helper: returns the scheduler to a pristine state.
  void resetForTest() {
    invalidate();
    scheduledCount = 0;
    dedupedCount = 0;
    droppedStaleCount = 0;
    completedCount = 0;
    maxObservedConcurrency = 0;
  }
}

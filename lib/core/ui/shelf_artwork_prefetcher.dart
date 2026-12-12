import 'artwork_work_queue.dart';

/// A single speculative decode budget shared by all horizontal shelves.
/// Visible cards still load normally and are never blocked by this queue.
class ShelfArtworkPrefetcher {
  ShelfArtworkPrefetcher({int maxConcurrent = 3})
    : _work = ArtworkWorkQueue(maxConcurrent: maxConcurrent);

  final ArtworkWorkQueue _work;
  final Set<Object> _pending = {};

  Future<void> warm(
    Object key,
    Future<void> Function() load, {
    required bool Function() isCurrent,
  }) async {
    if (!_pending.add(key)) return;
    try {
      await _work.run(() async {
        if (isCurrent()) await load();
      });
    } finally {
      _pending.remove(key);
    }
  }
}

final shelfArtworkPrefetcher = ShelfArtworkPrefetcher();

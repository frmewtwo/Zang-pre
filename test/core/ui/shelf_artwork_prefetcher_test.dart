import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/ui/shelf_artwork_prefetcher.dart';

void main() {
  test('speculative work is bounded, deduplicated and skips stale rows', () async {
    final scheduler = ShelfArtworkPrefetcher(maxConcurrent: 1);
    final gate = Completer<void>();
    final started = <String>[];
    Future<void> warm(String key, {bool current = true}) => scheduler.warm(
      key,
      () async {
        started.add(key);
        if (key == 'a') await gate.future;
      },
      isCurrent: () => current,
    );
    final first = warm('a');
    final duplicate = warm('a');
    final stale = warm('b', current: false);
    final next = warm('c');
    expect(started, ['a']);
    gate.complete();
    await Future.wait([first, duplicate, stale, next]);
    expect(started, ['a', 'c']);
    await warm('b');
    expect(started, ['a', 'c', 'b']);
  });

  test('a failed warm releases the key and the worker slot', () async {
    final scheduler = ShelfArtworkPrefetcher(maxConcurrent: 1);
    await expectLater(
      scheduler.warm('a', () async => throw StateError('decode'), isCurrent: () => true),
      throwsStateError,
    );
    var loaded = false;
    await scheduler.warm('a', () async { loaded = true; }, isCurrent: () => true);
    expect(loaded, isTrue);
  });
}

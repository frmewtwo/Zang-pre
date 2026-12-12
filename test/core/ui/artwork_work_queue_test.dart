import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/ui/artwork_work_queue.dart';

void main() {
  test('shares the worker budget and starts queued tasks in order', () async {
    final queue = ArtworkWorkQueue(maxConcurrent: 2);
    final started = <int>[];
    final gates = List.generate(4, (_) => Completer<int>());
    final results = List.generate(
      4,
      (i) => queue.run(() {
        started.add(i);
        return gates[i].future;
      }),
    );
    expect(started, [0, 1]);
    gates[1].complete(11);
    expect(await results[1], 11);
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1, 2]);
    gates[0].complete(10);
    expect(await results[0], 10);
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1, 2, 3]);
    gates[2].complete(12);
    gates[3].complete(13);
    expect(await Future.wait(results), [10, 11, 12, 13]);
  });

  test('synchronous and asynchronous failures release the worker slot', () async {
    final queue = ArtworkWorkQueue(maxConcurrent: 1);
    final gate = Completer<int>();
    final first = queue.run(() => gate.future);
    final second = queue.run<int>(() => throw StateError('sync'));
    final third = queue.run(() async => 7);
    final firstCheck = expectLater(first, throwsStateError);
    final secondCheck = expectLater(second, throwsStateError);
    gate.completeError(StateError('async'));
    await firstCheck;
    await secondCheck;
    expect(await third, 7);
  });
}

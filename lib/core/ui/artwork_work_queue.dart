import 'dart:async';
import 'dart:collection';

/// Shares a small worker budget across artwork analysis tasks. A burst of
/// different posters must not create an unbounded number of compute isolates.
/// No jobs are dropped and callers retain their existing caching and errors.
class ArtworkWorkQueue {
  ArtworkWorkQueue({this.maxConcurrent = 2}) : assert(maxConcurrent > 0);

  final int maxConcurrent;
  final Queue<void Function()> _waiting = Queue<void Function()>();
  int _running = 0;

  Future<T> run<T>(Future<T> Function() work) {
    final result = Completer<T>();
    _waiting.add(() {
      _running++;
      unawaited(
        Future<T>.sync(work).then<void>(
          result.complete,
          onError: result.completeError,
        ).whenComplete(() {
          _running--;
          _drain();
        }),
      );
    });
    _drain();
    return result.future;
  }

  void _drain() {
    while (_running < maxConcurrent && _waiting.isNotEmpty) {
      _waiting.removeFirst()();
    }
  }
}

final artworkAnalysisQueue = ArtworkWorkQueue();

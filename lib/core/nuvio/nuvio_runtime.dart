import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_js/flutter_js.dart';

import '../provider/js_call_scheduler.dart';
import 'nuvio_models.dart';

/// HTTP request descriptor pushed from JS `fetch()` / `axios()` onto the outbox.
class NuvioHttpRequest {
  const NuvioHttpRequest({
    required this.id,
    required this.url,
    required this.method,
    required this.headers,
    this.body,
    this.followRedirects = true,
  });

  final int id;
  final String url;
  final String method;
  final Map<String, String> headers;
  final String? body;
  final bool followRedirects;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'url': url,
    'method': method,
    'headers': headers,
    'body': body,
    'followRedirects': followRedirects,
  };

  factory NuvioHttpRequest.fromMap(Map<String, dynamic> m) {
    final rawHeaders = m['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null) {
          headers[k.toString()] = v.toString();
        }
      });
    }
    return NuvioHttpRequest(
      id: (m['id'] as num).toInt(),
      url: (m['url'] ?? '').toString(),
      method: (m['method'] ?? 'GET').toString().toUpperCase(),
      headers: headers,
      body: m['body']?.toString(),
      followRedirects: m['followRedirects'] != false,
    );
  }
}

/// HTTP response payload returned back into JS `__nuvioResolveHttp`.
class NuvioHttpResponse {
  const NuvioHttpResponse({
    required this.status,
    required this.url,
    required this.body,
    this.statusText = '',
    this.redirected = false,
    this.headers = const {},
  });

  final int status;
  final String statusText;
  final String url;
  final bool redirected;
  final Map<String, String> headers;
  final String body;

  String toPayloadJson() => jsonEncode(<String, dynamic>{
    'status': status,
    'statusText': statusText,
    'url': url,
    'redirected': redirected,
    'headers': headers,
    'body': body,
  });
}

typedef NuvioHttpHandler = Future<NuvioHttpResponse> Function(
  NuvioHttpRequest request,
  CancelToken? cancelToken,
);

class _AsyncSemaphore {
  _AsyncSemaphore(int Function() maxConcurrent)
    : _maxConcurrent = maxConcurrent;

  final int Function() _maxConcurrent;
  int _active = 0;
  final List<Completer<void>> _waiters = [];

  int get _limit {
    final v = _maxConcurrent();
    return v < 1 ? 1 : v;
  }

  Future<T> run<T>(
    Future<T> Function() fn, {
    required CancelToken cancelToken,
    bool Function()? stale,
  }) async {
    bool abandoned() => cancelToken.isCancelled || (stale?.call() ?? false);
    if (abandoned()) {
      throw _NuvioCancelledException();
    }
    if (_active >= _limit) {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      void drop() {
        if (_waiters.remove(waiter)) {
          waiter.completeError(_NuvioCancelledException());
        }
      }
      unawaited(cancelToken.whenCancel.then((_) => drop()));
      // The existing provider caller is a predicate, so it has no signal to
      // subscribe to. Check only while queued and tear down the timer on exit.
      final timer = stale == null
          ? null
          : Timer.periodic(const Duration(milliseconds: 25), (_) {
              if (abandoned()) drop();
            });
      try {
        await waiter.future;
      } finally {
        timer?.cancel();
      }
    } else {
      _active++;
    }
    try {
      if (abandoned()) throw _NuvioCancelledException();
      return await fn();
    } finally {
      _active--;
      _releaseNext();
    }
  }

  void _releaseNext() {
    if (_active >= _limit) return;
    while (_waiters.isNotEmpty) {
      final next = _waiters.removeAt(0);
      if (!next.isCompleted) {
        _active++;
        next.complete();
        return;
      }
    }
  }
}

class _NuvioCancelledException implements Exception {}

/// Executes Nuvio JavaScript scrapers inside isolated `flutter_js` runtimes
/// with per-scraper timeouts, HTTP outbox bridging, console capture, and strict
/// exception containment.
class NuvioRuntime {
  NuvioRuntime({
    Dio? dio,
    NuvioHttpHandler? httpHandler,
    Future<String> Function(String assetPath)? assetLoader,
    JavascriptRuntime Function()? runtimeFactory,
    this.defaultTimeout = const Duration(seconds: 12),
    int maxConcurrentRuns = 3,
    int Function()? maxConcurrentProvider,
    bool? useBackgroundIsolate,
    this.workerIdleTtl = const Duration(seconds: 45),
  }) : _dio = dio ?? Dio(),
       _httpHandler = httpHandler,
       _assetLoader = assetLoader ?? rootBundle.loadString,
       _runtimeFactory = runtimeFactory,
       _useBackgroundIsolate = useBackgroundIsolate,
       _semaphore = _AsyncSemaphore(
         maxConcurrentProvider ?? () => maxConcurrentRuns,
       );

  static const String cheerioAssetPath = 'assets/js/lnreader_cheerio.js';
  static const String harnessAssetPath = 'assets/js/nuvio_harness.js';

  final Dio _dio;
  final NuvioHttpHandler? _httpHandler;
  final Future<String> Function(String assetPath) _assetLoader;
  final JavascriptRuntime Function()? _runtimeFactory;
  final Duration defaultTimeout;
  final Duration workerIdleTtl;
  final bool? _useBackgroundIsolate;
  final _AsyncSemaphore _semaphore;

  String? _cachedCheerioJs;
  String? _cachedHarnessJs;
  final Map<_NuvioPoolWorker, Timer> _idleWorkers = {};
  bool _disposed = false;

  @visibleForTesting
  int get idleWorkerCount => _idleWorkers.length;
  int _nextRunId = 1;

  /// Disposes any cached idle worker isolates.
  void dispose() {
    _disposed = true;
    for (final entry in _idleWorkers.entries) {
      entry.value.cancel();
      entry.key.dispose();
    }
    _idleWorkers.clear();
  }

  Future<(String, String)> _loadBundles() async {
    _cachedCheerioJs ??= await _assetLoader(cheerioAssetPath);
    _cachedHarnessJs ??= await _assetLoader(harnessAssetPath);
    return (_cachedCheerioJs!, _cachedHarnessJs!);
  }

  bool get _shouldUseIsolate {
    if (_runtimeFactory != null || _httpHandler != null) return false;
    return Platform.isAndroid || (_useBackgroundIsolate ?? false);
  }

  /// Executes [scriptCode] in a fresh isolated JS context and never throws.
  Future<NuvioExecutionResult> execute({
    String? scriptCode,
    Future<String?> Function(CancelToken)? loadScript,
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    Duration? timeout,
    CancelToken? cancelToken,
    bool captureLogs = true,
  }) async {
    final sw = Stopwatch()..start();
    final stale = staleProviderCaller();
    final effectiveTimeout = timeout ?? defaultTimeout;
    final normalizedType = normalizeNuvioMediaType(mediaType);

    final runCancel = CancelToken();
    if (cancelToken != null) {
      if (cancelToken.isCancelled) {
        return NuvioExecutionResult(
          rawStreams: const [],
          elapsed: sw.elapsed,
          cancelled: true,
          error: 'Cancelled',
        );
      }
      unawaited(
        cancelToken.whenCancel.then((_) {
          if (!runCancel.isCancelled) runCancel.cancel('cancelled');
        }),
      );
    }

    try {
      if (currentProviderLane() == CallLane.background) {
        throw _NuvioCancelledException();
      }
      return await _semaphore.run(() async {
        final code = scriptCode ?? await loadScript?.call(runCancel);
        if (code == null || code.isEmpty) {
          return NuvioExecutionResult(rawStreams: const [], elapsed: sw.elapsed);
        }
        if (runCancel.isCancelled || (stale?.call() ?? false)) {
          throw _NuvioCancelledException();
        }
        final (cheerioJs, harnessJs) = await _loadBundles();
        if (runCancel.isCancelled || (stale?.call() ?? false)) {
          return NuvioExecutionResult(
            rawStreams: const [],
            elapsed: sw.elapsed,
            cancelled: true,
            error: 'Cancelled',
          );
        }

        if (_shouldUseIsolate) {
          return _executeInIsolate(
            cheerioJs: cheerioJs,
            harnessJs: harnessJs,
            scriptCode: code,
            tmdbId: tmdbId,
            mediaType: normalizedType,
            season: season,
            episode: episode,
            timeout: effectiveTimeout,
            cancelToken: runCancel,
            captureLogs: captureLogs,
            stopwatch: sw,
          );
        }

        return _executeInProcess(
          cheerioJs: cheerioJs,
          harnessJs: harnessJs,
          scriptCode: code,
          tmdbId: tmdbId,
          mediaType: normalizedType,
          season: season,
          episode: episode,
          timeout: effectiveTimeout,
          cancelToken: runCancel,
          captureLogs: captureLogs,
          stopwatch: sw,
        );
      }, cancelToken: runCancel, stale: stale);
    } on _NuvioCancelledException {
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: sw.elapsed,
        cancelled: true,
        error: 'Cancelled',
      );
    } catch (e) {
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: sw.elapsed,
        error: e.toString(),
      );
    } finally {
      if (!runCancel.isCancelled) {
        runCancel.cancel('completed');
      }
    }
  }

  Future<NuvioExecutionResult> _executeInProcess({
    required String cheerioJs,
    required String harnessJs,
    required String scriptCode,
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    required Duration timeout,
    required CancelToken? cancelToken,
    required bool captureLogs,
    required Stopwatch stopwatch,
  }) async {
    final rt = (_runtimeFactory ?? () => getJavascriptRuntime(xhr: false))();
    try {
      return await _runDriverLoop(
        rt: rt,
        cheerioJs: cheerioJs,
        harnessJs: harnessJs,
        scriptCode: scriptCode,
        tmdbId: tmdbId,
        mediaType: mediaType,
        season: season,
        episode: episode,
        timeout: timeout,
        stopwatch: stopwatch,
        isCancelled: () => cancelToken?.isCancelled ?? false,
        cancelNotifier: cancelToken?.whenCancel,
        captureLogs: captureLogs,
        onHttp: (req) => _performHttp(req, cancelToken, timeout),
      );
    } finally {
      try {
        rt.dispose();
      } catch (_) {}
    }
  }

  Future<NuvioExecutionResult> _executeInIsolate({
    required String cheerioJs,
    required String harnessJs,
    required String scriptCode,
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    required Duration timeout,
    required CancelToken? cancelToken,
    required bool captureLogs,
    required Stopwatch stopwatch,
  }) async {
    _NuvioPoolWorker? worker;
    var tainted = false;
    try {
      if (_idleWorkers.isNotEmpty) {
        worker = _idleWorkers.keys.last;
        _idleWorkers.remove(worker)?.cancel();
      } else {
        worker = await _NuvioPoolWorker.spawn(
          cheerioJs: cheerioJs,
          harnessJs: harnessJs,
          cancelToken: cancelToken,
        );
      }

      final runId = _nextRunId++;
      final result = await worker.run(
        runId: runId,
        scriptCode: scriptCode,
        tmdbId: tmdbId,
        mediaType: mediaType,
        season: season,
        episode: episode,
        timeout: timeout,
        cancelToken: cancelToken,
        captureLogs: captureLogs,
        stopwatch: stopwatch,
        onHttp: (req) => _performHttp(req, cancelToken, timeout),
      );
      if (result.timedOut || result.cancelled) {
        tainted = true;
      }
      return result;
    } on _NuvioCancelledException {
      rethrow;
    } catch (e) {
      tainted = true;
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: stopwatch.elapsed,
        error: e.toString(),
      );
    } finally {
      if (worker != null) {
        if (_disposed ||
            tainted ||
            worker.isDisposed ||
            _idleWorkers.length >= _semaphore._limit) {
          worker.dispose();
        } else {
          final idleWorker = worker;
          _idleWorkers[idleWorker] = Timer(workerIdleTtl, () {
            _idleWorkers.remove(idleWorker);
            idleWorker.dispose();
          });
        }
      }
    }
  }

  Future<NuvioHttpResponse> _performHttp(
    NuvioHttpRequest req,
    CancelToken? cancelToken,
    Duration timeout,
  ) async {
    final custom = _httpHandler;
    if (custom != null) {
      return custom(req, cancelToken);
    }
    final perReqTimeout = timeout;
    final options = Options(
      method: req.method,
      headers: req.headers,
      responseType: ResponseType.plain,
      followRedirects: req.followRedirects,
      maxRedirects: req.followRedirects ? 5 : 0,
      validateStatus: (_) => true,
      receiveTimeout: perReqTimeout,
      sendTimeout: perReqTimeout,
    );
    final resp = await _dio.request<String>(
      req.url,
      data: req.body,
      options: options,
      cancelToken: cancelToken,
    );
    final flatHeaders = <String, String>{};
    resp.headers.map.forEach((key, values) {
      if (values.isNotEmpty) {
        flatHeaders[key.toLowerCase()] = values.join(', ');
      }
    });
    final realUrl = resp.realUri.toString();
    return NuvioHttpResponse(
      status: resp.statusCode ?? 0,
      statusText: resp.statusMessage ?? '',
      url: realUrl.isNotEmpty ? realUrl : req.url,
      redirected:
          resp.redirects.isNotEmpty ||
          (realUrl.isNotEmpty && realUrl != req.url),
      headers: flatHeaders,
      body: resp.data ?? '',
    );
  }
}

class _NuvioPoolWorker {
  _NuvioPoolWorker._(this._isolate, this._receivePort, this._cmdPort);

  final Isolate _isolate;
  final ReceivePort _receivePort;
  final SendPort _cmdPort;
  bool isDisposed = false;

  int? _activeRunId;
  Completer<NuvioExecutionResult>? _doneCompleter;
  List<NuvioLogEntry> _latestLogs = [];
  Stopwatch? _stopwatch;
  Future<NuvioHttpResponse> Function(NuvioHttpRequest req)? _onHttp;

  static Future<_NuvioPoolWorker> spawn({
    required String cheerioJs,
    required String harnessJs,
    required CancelToken? cancelToken,
  }) async {
    final receivePort = ReceivePort();
    final readyCompleter = Completer<SendPort>();
    Isolate? isolate;
    _NuvioPoolWorker? worker;
    try {
      isolate = await Isolate.spawn(
        _nuvioPoolWorkerEntry,
        <String, dynamic>{
          'replyPort': receivePort.sendPort,
          'cheerioJs': cheerioJs,
          'harnessJs': harnessJs,
        },
        onError: receivePort.sendPort,
        onExit: receivePort.sendPort,
      );
      receivePort.listen((dynamic msg) {
        if (msg is Map && msg['type'] == 'ready') {
          if (!readyCompleter.isCompleted) {
            readyCompleter.complete(msg['sendPort'] as SendPort);
          }
        } else if ((msg == null || msg is List) &&
            !readyCompleter.isCompleted) {
          readyCompleter.completeError(
            StateError('Nuvio worker exited during startup: $msg'),
          );
        } else {
          worker?._onMessage(msg);
        }
      });

      final cmdPort = await Future.any([
        readyCompleter.future.timeout(const Duration(seconds: 5)),
        if (cancelToken != null)
          cancelToken.whenCancel.then<SendPort>(
            (_) => throw _NuvioCancelledException(),
          ),
      ]);
      worker = _NuvioPoolWorker._(isolate, receivePort, cmdPort);
      return worker;
    } catch (_) {
      isolate?.kill(priority: Isolate.immediate);
      receivePort.close();
      rethrow;
    }
  }

  void _onMessage(dynamic message) {
    if (message is! Map) return;
    final msgRunId = (message['runId'] as num?)?.toInt();
    if (_activeRunId == null || msgRunId != _activeRunId) return;

    final type = message['type'];
    if (type == 'http') {
      final reqMap = Map<String, dynamic>.from(message['request'] as Map);
      final req = NuvioHttpRequest.fromMap(reqMap);
      final handler = _onHttp;
      if (handler == null) return;
      unawaited(
        handler(req)
            .then((resp) {
              if (_activeRunId != msgRunId) return;
              _cmdPort.send(<String, dynamic>{
                'type': 'httpResult',
                'runId': msgRunId,
                'id': req.id,
                'ok': true,
                'response': resp,
              });
            })
            .catchError((Object err) {
              if (_activeRunId != msgRunId) return;
              _cmdPort.send(<String, dynamic>{
                'type': 'httpResult',
                'runId': msgRunId,
                'id': req.id,
                'ok': false,
                'error': err.toString(),
              });
            }),
      );
      return;
    }
    if (type == 'logs') {
      final rawLogs = message['logs'];
      if (rawLogs is List) {
        for (final l in rawLogs) {
          if (l is Map) {
            _latestLogs.add(
              NuvioLogEntry.fromMap(Map<String, dynamic>.from(l)),
            );
          }
        }
      }
      return;
    }
    if (type == 'done') {
      final rawStreams = (message['streams'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final logs = (message['logs'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => NuvioLogEntry.fromMap(Map<String, dynamic>.from(m)))
          .toList();
      _finish(
        NuvioExecutionResult(
          rawStreams: rawStreams,
          elapsed: _stopwatch?.elapsed ?? Duration.zero,
          logs: logs.isNotEmpty ? logs : _latestLogs,
          error: message['error'] as String?,
          timedOut: message['timedOut'] == true,
          cancelled: message['cancelled'] == true,
        ),
      );
    }
  }

  void _finish(NuvioExecutionResult result) {
    final c = _doneCompleter;
    _activeRunId = null;
    _doneCompleter = null;
    _onHttp = null;
    if (c != null && !c.isCompleted) {
      c.complete(result);
    }
  }

  Future<NuvioExecutionResult> run({
    required int runId,
    required String scriptCode,
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    required Duration timeout,
    required CancelToken? cancelToken,
    required bool captureLogs,
    required Stopwatch stopwatch,
    required Future<NuvioHttpResponse> Function(NuvioHttpRequest req) onHttp,
  }) async {
    _activeRunId = runId;
    _latestLogs = [];
    _stopwatch = stopwatch;
    _onHttp = onHttp;
    final completer = Completer<NuvioExecutionResult>();
    _doneCompleter = completer;

    _cmdPort.send(<String, dynamic>{
      'type': 'run',
      'runId': runId,
      'scriptCode': scriptCode,
      'tmdbId': tmdbId,
      'mediaType': mediaType,
      'season': season,
      'episode': episode,
      'timeoutMs': timeout.inMilliseconds,
      'captureLogs': captureLogs,
    });

    if (cancelToken != null) {
      unawaited(
        cancelToken.whenCancel.then((_) {
          if (_activeRunId != runId) return;
          _cmdPort.send(<String, dynamic>{'type': 'abort', 'runId': runId});
          _finish(
            NuvioExecutionResult(
              rawStreams: const [],
              elapsed: stopwatch.elapsed,
              logs: _latestLogs,
              cancelled: true,
              error: 'Cancelled',
            ),
          );
        }),
      );
    }

    final timer = Timer(timeout + const Duration(milliseconds: 250), () {
      if (_activeRunId != runId) return;
      _cmdPort.send(<String, dynamic>{'type': 'abort', 'runId': runId});
      _finish(
        NuvioExecutionResult(
          rawStreams: const [],
          elapsed: stopwatch.elapsed,
          logs: _latestLogs,
          timedOut: true,
          error: 'Timed out after ${timeout.inSeconds}s',
        ),
      );
    });

    try {
      return await completer.future;
    } finally {
      timer.cancel();
    }
  }

  void dispose() {
    if (isDisposed) return;
    isDisposed = true;
    _activeRunId = null;
    _receivePort.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

void _nuvioPoolWorkerEntry(Map<String, dynamic> args) {
  final replyPort = args['replyPort'] as SendPort;
  final cheerioJs = args['cheerioJs'] as String;
  final harnessJs = args['harnessJs'] as String;
  final cmdPort = ReceivePort();

  final rt = getJavascriptRuntime(xhr: false);
  final cheerioRes = rt.evaluate(cheerioJs);
  final harnessRes = rt.evaluate(harnessJs);
  final initError = cheerioRes.isError
      ? 'JS runtime cheerio init failed: ${cheerioRes.stringResult}'
      : (harnessRes.isError
            ? 'JS runtime harness init failed: ${harnessRes.stringResult}'
            : null);

  replyPort.send(<String, dynamic>{
    'type': 'ready',
    'sendPort': cmdPort.sendPort,
  });

  final pendingHttp = <int, Completer<String>>{};
  int? activeRunId;
  var aborted = false;

  cmdPort.listen((dynamic message) {
    if (message is! Map) return;
    final type = message['type'];
    if (type == 'abort') {
      if (message['runId'] == activeRunId) {
        aborted = true;
        for (final c in pendingHttp.values) {
          if (!c.isCompleted) c.completeError('Aborted');
        }
        pendingHttp.clear();
      }
      return;
    }
    if (type == 'httpResult') {
      if (message['runId'] != activeRunId) return;
      final id = (message['id'] as num).toInt();
      final completer = pendingHttp.remove(id);
      if (completer == null || completer.isCompleted) return;
      if (message['ok'] == true) {
        completer.complete((message['response'] as NuvioHttpResponse).toPayloadJson());
      } else {
        completer.completeError((message['error'] ?? 'HTTP error').toString());
      }
      return;
    }
    if (type == 'run') {
      final runId = (message['runId'] as num).toInt();
      activeRunId = runId;
      aborted = false;
      pendingHttp.clear();
      final sw = Stopwatch()..start();

      if (initError != null) {
        replyPort.send(<String, dynamic>{
          'type': 'done',
          'runId': runId,
          'streams': const <Map<String, dynamic>>[],
          'logs': const <Map<String, dynamic>>[],
          'error': initError,
        });
        return;
      }

      unawaited(
        _runDriverLoop(
          rt: rt,
          cheerioJs: cheerioJs,
          harnessJs: harnessJs,
          skipBundleEval: true,
          scriptCode: message['scriptCode'] as String,
          tmdbId: message['tmdbId'] as String,
          mediaType: message['mediaType'] as String,
          season: message['season'] as int?,
          episode: message['episode'] as int?,
          timeout: Duration(milliseconds: message['timeoutMs'] as int),
          stopwatch: sw,
          isCancelled: () => aborted,
          cancelNotifier: null,
          captureLogs: message['captureLogs'] == true,
          onHttp: (req) {
            final c = Completer<String>();
            pendingHttp[req.id] = c;
            replyPort.send(<String, dynamic>{
              'type': 'http',
              'runId': runId,
              'request': req.toMap(),
            });
            return c.future;
          },
          onLogsFlushed: (logs) {
            if (logs.isEmpty) return;
            replyPort.send(<String, dynamic>{
              'type': 'logs',
              'runId': runId,
              'logs': logs
                  .map(
                    (l) => <String, dynamic>{
                      'level': l.level,
                      'ts': l.timestampMs,
                      'message': l.message,
                    },
                  )
                  .toList(),
            });
          },
        ).then((res) {
          replyPort.send(<String, dynamic>{
            'type': 'done',
            'runId': runId,
            'streams': res.rawStreams,
            'logs': res.logs
                .map(
                  (l) => <String, dynamic>{
                    'level': l.level,
                    'ts': l.timestampMs,
                    'message': l.message,
                  },
                )
                .toList(),
            'error': res.error,
            'timedOut': res.timedOut,
            'cancelled': res.cancelled,
          });
        }),
      );
    }
  });
}

class _DriverEvent {
  _DriverEvent.httpOk(this.id, this.payload) : kind = 'http', error = null;
  _DriverEvent.httpErr(this.id, this.error) : kind = 'http', payload = null;
  _DriverEvent.timer(this.id) : kind = 'timer', payload = null, error = null;

  final String kind;
  final int id;
  final String? payload;
  final String? error;
}

Future<NuvioExecutionResult> _runDriverLoop({
  required JavascriptRuntime rt,
  required String cheerioJs,
  required String harnessJs,
  bool skipBundleEval = false,
  required String scriptCode,
  required String tmdbId,
  required String mediaType,
  int? season,
  int? episode,
  required Duration timeout,
  required Stopwatch stopwatch,
  required bool Function() isCancelled,
  required Future<dynamic>? cancelNotifier,
  required Future<dynamic> Function(NuvioHttpRequest req) onHttp,
  bool captureLogs = true,
  void Function(List<NuvioLogEntry>)? onLogsFlushed,
}) async {
  final capturedLogs = <NuvioLogEntry>[];

  void drainLogs() {
    try {
      final raw = rt.evaluate('globalThis.__nuvioDrainLogs()').stringResult;
      if (!captureLogs || raw.isEmpty || raw == '[]') return;
      final list = jsonDecode(raw);
      if (list is List) {
        final batch = <NuvioLogEntry>[];
        for (final item in list) {
          if (item is Map) {
            final entry = NuvioLogEntry.fromMap(
              Map<String, dynamic>.from(item),
            );
            capturedLogs.add(entry);
            batch.add(entry);
          }
        }
        onLogsFlushed?.call(batch);
      }
    } catch (_) {}
  }

  // Evaluate bundled cheerio + Nuvio harness once per runtime.
  if (!skipBundleEval) {
    final cheerioRes = rt.evaluate(cheerioJs);
    if (cheerioRes.isError) {
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: stopwatch.elapsed,
        error: 'JS runtime cheerio init failed: ${cheerioRes.stringResult}',
      );
    }
    final harnessRes = rt.evaluate(harnessJs);
    if (harnessRes.isError) {
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: stopwatch.elapsed,
        error: 'JS runtime harness init failed: ${harnessRes.stringResult}',
      );
    }
  }

  // Load scraper module safely.
  final loadRes = rt.evaluate(
    'globalThis.__nuvioLoadModule(${jsonEncode(scriptCode)})',
  );
  drainLogs();
  if (loadRes.isError || loadRes.stringResult != 'ok') {
    return NuvioExecutionResult(
      rawStreams: const [],
      elapsed: stopwatch.elapsed,
      logs: capturedLogs,
      error: loadRes.stringResult.isEmpty
          ? 'Failed to load scraper JS'
          : loadRes.stringResult,
    );
  }

  final invokeRes = rt.evaluate(
    'globalThis.__nuvioInvoke('
    '${jsonEncode(tmdbId)},'
    '${jsonEncode(mediaType)},'
    '${jsonEncode(season)},'
    '${jsonEncode(episode)})',
  );
  drainLogs();
  if (invokeRes.isError) {
    return NuvioExecutionResult(
      rawStreams: const [],
      elapsed: stopwatch.elapsed,
      logs: capturedLogs,
      error: invokeRes.stringResult,
    );
  }

  final deadline = DateTime.now().add(timeout);
  final completedEvents = <_DriverEvent>[];
  final inFlightIds = <int>{};
  Completer<void>? wakeCompleter;

  void wake() {
    final c = wakeCompleter;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  if (cancelNotifier != null) {
    unawaited(cancelNotifier.then((_) => wake()));
  }

  Map<String, dynamic>? pollState() {
    final raw = rt.evaluate('globalThis.__nuvioPollResult()').stringResult;
    if (raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  }

  while (true) {
    if (isCancelled()) {
      drainLogs();
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: stopwatch.elapsed,
        logs: capturedLogs,
        cancelled: true,
        error: 'Cancelled',
      );
    }

    // Apply any finished HTTP or timer callbacks before pumping jobs.
    if (completedEvents.isNotEmpty) {
      final batch = List<_DriverEvent>.from(completedEvents);
      completedEvents.clear();
      for (final ev in batch) {
        if (ev.kind == 'http') {
          if (ev.error != null) {
            rt.evaluate(
              'globalThis.__nuvioRejectHttp(${ev.id}, ${jsonEncode(ev.error!)})',
            );
          } else {
            rt.evaluate(
              'globalThis.__nuvioResolveHttp(${ev.id}, ${jsonEncode(ev.payload!)})',
            );
          }
        } else if (ev.kind == 'timer') {
          rt.evaluate('globalThis.__nuvioResolveTimer(${ev.id})');
        }
      }
    }

    // Pump microtasks safely.
    for (var i = 0; i < 32; i++) {
      rt.executePendingJob();
    }
    drainLogs();

    final state = pollState();
    if (state != null && state['done'] == true) {
      drainLogs();
      if (state['ok'] == true) {
        final streamsRaw = state['streamsJson'] as String? ?? '[]';
        final list = jsonDecode(streamsRaw);
        final rawStreams = list is List
            ? list
                  .whereType<Map>()
                  .map((m) => Map<String, dynamic>.from(m))
                  .toList()
            : const <Map<String, dynamic>>[];
        return NuvioExecutionResult(
          rawStreams: rawStreams,
          elapsed: stopwatch.elapsed,
          logs: capturedLogs,
        );
      }
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: stopwatch.elapsed,
        logs: capturedLogs,
        error: (state['error'] ?? 'Plugin execution failed').toString(),
      );
    }

    // Drain outbox HTTP/timer requests and dispatch them asynchronously.
    var dispatchedAny = false;
    final outboxRaw = rt
        .evaluate('globalThis.__nuvioDrainOutbox()')
        .stringResult;
    if (outboxRaw.isNotEmpty && outboxRaw != '[]') {
      final outbox = jsonDecode(outboxRaw);
      if (outbox is List && outbox.isNotEmpty) {
        dispatchedAny = true;
        for (final item in outbox) {
          if (item is! Map) continue;
          final m = Map<String, dynamic>.from(item);
          final kind = m['kind']?.toString();
          final id = (m['id'] as num?)?.toInt();
          if (id == null) continue;
          if (kind == 'http') {
            final req = NuvioHttpRequest.fromMap(m);
            inFlightIds.add(id);
            unawaited(
              Future<dynamic>.sync(() => onHttp(req))
                  .then((result) {
                    inFlightIds.remove(id);
                    final payload = result is NuvioHttpResponse
                        ? result.toPayloadJson()
                        : result.toString();
                    completedEvents.add(_DriverEvent.httpOk(id, payload));
                    wake();
                  })
                  .catchError((Object err) {
                    inFlightIds.remove(id);
                    completedEvents.add(
                      _DriverEvent.httpErr(id, err.toString()),
                    );
                    wake();
                  }),
            );
          } else if (kind == 'timer') {
            final delayMs = (m['delayMs'] as num?)?.toInt() ?? 0;
            inFlightIds.add(id);
            unawaited(
              Future<void>.delayed(Duration(milliseconds: delayMs)).then((_) {
                inFlightIds.remove(id);
                completedEvents.add(_DriverEvent.timer(id));
                wake();
              }),
            );
          }
        }
      }
    }

    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      drainLogs();
      return NuvioExecutionResult(
        rawStreams: const [],
        elapsed: stopwatch.elapsed,
        logs: capturedLogs,
        timedOut: true,
        error: 'Timed out after ${timeout.inSeconds}s',
      );
    }

    if (completedEvents.isNotEmpty) {
      continue;
    }

    if (dispatchedAny || inFlightIds.isNotEmpty) {
      wakeCompleter = Completer<void>();
      await Future.any([wakeCompleter.future, Future<void>.delayed(remaining)]);
      wakeCompleter = null;
    } else {
      // Microtasks didn't finish synchronously and nothing was queued on outbox;
      // yield briefly until remaining timeout in case of an unresolved Promise.
      final step = remaining < const Duration(milliseconds: 10)
          ? remaining
          : const Duration(milliseconds: 10);
      await Future<void>.delayed(step);
    }
  }
}

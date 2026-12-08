import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:watch_app/core/provider/js_call_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watch_app/core/logging/app_logger.dart';
import 'package:watch_app/core/metadata/tmdb.dart';
import 'package:watch_app/core/nuvio/nuvio_manager.dart';
import 'package:watch_app/core/nuvio/nuvio_models.dart';
import 'package:watch_app/core/nuvio/nuvio_provider.dart';
import 'package:watch_app/core/nuvio/nuvio_runtime.dart';
import 'package:watch_app/core/nuvio/nuvio_script_store.dart';

Future<String> _readAssetFile(String path) => File(path).readAsString();

class _RecordingManager extends NuvioManager {
  _RecordingManager(NuvioScriptStore store) : super(scriptStore: store);

  final loaded = <String>[];

  @override
  Future<String?> loadScript(NuvioScraper scraper, {CancelToken? cancelToken}) {
    loaded.add(scraper.uid);
    return super.loadScript(scraper, cancelToken: cancelToken);
  }
}

class _BlockedTmdbAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.uri.host == 'api.themoviedb.org') {
      throw DioException.connectionError(requestOptions: options, reason: 'offline');
    }
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('NuvioRuntime', () {
    test('drops a stale queued call before opening its script', () async {
      final runtime = NuvioRuntime(maxConcurrentRuns: 1, assetLoader: _readAssetFile);
      addTearDown(runtime.dispose);
      final entered = Completer<void>();
      final release = Completer<String?>();
      final running = runtime.execute(
        loadScript: (_) {
          entered.complete();
          return release.future;
        },
        tmdbId: '550',
        mediaType: 'movie',
      );
      await entered.future;

      var alive = true;
      var openedScript = false;
      final queued = inProviderCaller(() => runtime.execute(
        loadScript: (_) async {
          openedScript = true;
          return null;
        },
        tmdbId: '551',
        mediaType: 'movie',
      ), () => alive);

      alive = false;
      try {
        expect((await queued.timeout(const Duration(seconds: 2))).cancelled, isTrue);
        expect(openedScript, isFalse);
      } finally {
        release.complete(null);
        await running;
      }
    });

    test('worker transport retries blocked TMDB without a GET send timeout', () async {
      final adapter = _BlockedTmdbAdapter();
      final dio = NuvioRuntime.createWorkerDio('Fixture Android')
        ..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final runtime = NuvioRuntime(dio: dio, assetLoader: _readAssetFile);
      addTearDown(runtime.dispose);
      final result = await runtime.execute(
        scriptCode: """
          module.exports = { async getStreams() {
            const result = await fetch('https://api.themoviedb.org/3/movie/1');
            return [{url: result.url}];
          }};
        """,
        tmdbId: '1',
        mediaType: 'movie',
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(adapter.requests.map((request) => request.uri.host),
          ['api.themoviedb.org', 'api.tmdb.org']);
      expect(adapter.requests.map((request) => request.sendTimeout), everyElement(isNull));
    });

    test('releases an idle worker after its TTL', () async {
      const ttl = Duration(milliseconds: 80);
      final runtime = NuvioRuntime(
        assetLoader: _readAssetFile,
        useBackgroundIsolate: true,
        workerIdleTtl: ttl,
      );
      addTearDown(runtime.dispose);

      final result = await runtime.execute(
        scriptCode: 'module.exports = { getStreams: () => [] };',
        tmdbId: '550',
        mediaType: 'movie',
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(runtime.idleWorkerCount, 1);
      await Future<void>.delayed(ttl + const Duration(milliseconds: 50));
      expect(runtime.idleWorkerCount, 0);
    });

    test('isolated fetch and axios bypass the caller Dio and cap decoded bodies', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      final compressed = gzip.encode(List<int>.filled(2 * 1024 * 1024 + 1, 65));
      server.listen((request) async {
        final response = request.response;
        if (request.uri.path == '/redirect') {
          await response.redirect(Uri.parse('$base/ok'));
        } else if (request.uri.path == '/oversized') {
          response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
          response.add(compressed);
          await response.close();
        } else {
          response.headers.set('x-fixture', 'worker');
          response.headers.set('x-agent', request.headers.value('user-agent') ?? 'missing');
          response.write('ok');
          await response.close();
        }
      });
      final dio = Dio(BaseOptions(headers: {'User-Agent': 'Configured UA'}));
      addTearDown(() => dio.close(force: true));
      var callerRequests = 0;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        callerRequests++;
        handler.next(options);
      }));
      final runtime = NuvioRuntime(
        dio: dio,
        assetLoader: _readAssetFile,
        useBackgroundIsolate: true,
      );
      addTearDown(runtime.dispose);

      final result = await runtime.execute(
        scriptCode: '''
          module.exports = { getStreams: async () => {
            const response = await fetch('$base/redirect');
            const second = await require('axios').get('$base/ok');
            if (!response.redirected || response.url !== '$base/ok' ||
                response.headers.get('x-fixture') !== 'worker' ||
                await response.text() !== 'ok' || second.data !== 'ok') {
              throw new Error('Invalid HTTP response');
            }
            if (second.headers['x-agent'] !== 'Configured UA') {
              throw new Error('Worker did not send the configured user agent');
            }
            try {
              await fetch('$base/oversized');
            } catch (error) {
              if (String(error).includes('2 MiB')) return [{url: '$base/capped'}];
              throw error;
            }
            throw new Error('Oversized body was accepted');
          }};
        ''',
        tmdbId: '550',
        mediaType: 'movie',
      );

      expect(result.ok, isTrue, reason: result.error);
      expect(result.rawStreams.single['url'], '$base/capped');
      expect(callerRequests, 0);
    });

    for (final cancel in [true, false]) {
      test('${cancel ? 'cancelling' : 'timing out'} closes worker HTTP', () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        final started = Completer<void>();
        final disconnected = Completer<void>();
        server.listen((socket) {
          addTearDown(socket.destroy);
          socket.listen(
            (data) {
              if (started.isCompleted) return;
              // Leave the body open and observe TCP EOF directly. HttpResponse
              // may accept writes even after its HTTP sink has detached.
              socket.write('HTTP/1.1 200 OK\r\n'
                  'Content-Length: 4096\r\nConnection: close\r\n\r\nchunk');
              started.complete();
            },
            onDone: () {
              if (!disconnected.isCompleted) disconnected.complete();
            },
            onError: (Object _) {
              if (!disconnected.isCompleted) disconnected.complete();
            },
          );
        });
        final runtime = NuvioRuntime(
          assetLoader: _readAssetFile,
          useBackgroundIsolate: true,
        );
        addTearDown(runtime.dispose);
        final token = CancelToken();
        final running = runtime.execute(
          scriptCode: '''
            module.exports = { getStreams: async () => {
              await fetch('http://127.0.0.1:${server.port}/slow');
              return [];
            }};
          ''',
          tmdbId: '550',
          mediaType: 'movie',
          timeout: cancel ? const Duration(seconds: 8) : const Duration(seconds: 2),
          cancelToken: token,
        );
        await started.future.timeout(const Duration(seconds: 8));
        if (cancel) token.cancel('test');
        final result = await running;

        expect(result.cancelled, cancel);
        expect(result.timedOut, !cancel);
        await disconnected.future.timeout(const Duration(seconds: 2));
        expect(runtime.idleWorkerCount, 0);
      });
    }

    test('loads asynchronous onSettings from a default export in the worker', () async {
      final runtime = NuvioRuntime(assetLoader: _readAssetFile);
      addTearDown(runtime.dispose);
      final scraper = NuvioManifestParser.parse(
        '{"scrapers":[{"id":"sample","filename":"sample.js","hasSettings":true}]}',
        manifestUrl: 'https://repo.test/manifest.json',
      ).scrapers.single;

      final fields = await runtime.loadScraperSettings(
        scraper,
        loadScript: (_) async => '''
          module.exports.default = {
            onSettings: async () => {
              await new Promise(resolve => setTimeout(resolve, 5));
              return [{type: 'info', label: 'Worker note'}];
            }
          };
        ''',
      );
      expect(fields.single.type, NuvioSettingType.info);
      expect(fields.single.label, 'Worker note');
      expect(runtime.idleWorkerCount, 1);

      await runtime.loadScraperSettings(
        scraper,
        loadScript: (_) async => 'globalThis.onSettings = () => [{type: "info", label: "Global"}];',
      );
      final missing = await runtime.loadScraperSettings(
        scraper,
        loadScript: (_) async => 'module.exports = {};',
      );
      expect(missing, isEmpty);
    });

    for (final useWorker in [false, true]) {
      test('passes settings as the fifth argument (worker: $useWorker)', () async {
        final runtime = NuvioRuntime(
          assetLoader: _readAssetFile,
          useBackgroundIsolate: useWorker,
        );
        addTearDown(runtime.dispose);
        final result = await runtime.execute(
          scriptCode: '''
            module.exports.getStreams = (id, type, s, e, config) => [{
              ...config,
              sameConfig: config === globalThis.SCRAPER_SETTINGS,
              tmdbKey: globalThis.TMDB_API_KEY
            }];
          ''',
          userConfig: {'region': 'gb', 'enabled': true},
          tmdbId: '550',
          mediaType: 'movie',
        );
        expect(result.ok, isTrue, reason: result.error);
        expect(result.rawStreams.single, {
          'region': 'gb',
          'enabled': true,
          'sameConfig': true,
          'tmdbKey': Tmdb.apiKey,
        });
      });
    }

    test('concurrent workers retain at most two idle isolates', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final release = Completer<void>();
      var requests = 0;
      server.listen((request) async {
        if (++requests == 3) release.complete();
        await release.future.timeout(const Duration(seconds: 4));
        await request.response.close();
      });
      final runtime = NuvioRuntime(
        assetLoader: _readAssetFile,
        useBackgroundIsolate: true,
        maxConcurrentRuns: 3,
      );
      addTearDown(runtime.dispose);
      expect(runtime.workerIdleTtl, const Duration(seconds: 25));

      final results = await Future.wait([
        for (var i = 0; i < 3; i++)
          runtime.execute(
            scriptCode: '''
              module.exports = { getStreams: async () => {
                await fetch('http://127.0.0.1:${server.port}/ready');
                return [];
              }};
            ''',
            tmdbId: '$i',
            mediaType: 'movie',
          ),
      ]);

      expect(results.map((result) => result.error), everyElement(isNull));
      expect(requests, 3);
      expect(runtime.idleWorkerCount, 2);
    });

    test('executes Promise .then() module.exports scraper with fetch, headers, redirect, console & crypto/cheerio', () async {
      final runtime = NuvioRuntime(
        assetLoader: _readAssetFile,
        useBackgroundIsolate: false,
        httpHandler: (req, _) async {
          if (req.url == 'https://api.test/tv/1399/2/5') {
            return const NuvioHttpResponse(
              status: 302,
              url: 'https://cdn.test/embed',
              redirected: true,
              headers: {'x-request-check': 'ok'},
              body: '<div id="s" data-url="https://video.test/master.m3u8">1080p</div>',
            );
          }
          return NuvioHttpResponse(
            status: 404,
            url: req.url,
            body: 'not found',
          );
        },
      );

      const script = r'''
const cheerio = require('cheerio');
const CryptoJS = require('crypto-js');

module.exports = {
  getStreams: function (tmdbId, mediaType, season, episode) {
    console.log('fetching', tmdbId, mediaType, season, episode);
    const sig = CryptoJS.MD5(tmdbId).toString(CryptoJS.enc.Hex);
    const encoded = btoa(mediaType + ':' + season + ':' + episode);
    const u = new URL('https://api.test/' + mediaType + '/' + tmdbId + '/' + season + '/' + episode);
    return fetch(u.toString(), {
      headers: { 'X-Custom': atob(encoded) }
    })
      .then(function (resp) {
        console.warn('redirected', resp.redirected, resp.url);
        return resp.text().then(function (html) {
          const $ = cheerio.load(html);
          const url = $('#s').attr('data-url');
          return [{
            name: 'Fixture',
            title: $('#s').text() + ' ' + sig.slice(0, 4),
            url: url,
            quality: '1080p',
            headers: {
              'Referer': resp.url,
              'User-Agent': 'FixtureUA/1.0'
            }
          }];
        });
      });
  }
};
''';

      final res = await runtime.execute(
        scriptCode: script,
        tmdbId: '1399',
        mediaType: 'series',
        season: 2,
        episode: 5,
      );

      expect(res.ok, isTrue, reason: res.error);
      expect(res.rawStreams, hasLength(1));
      expect(res.rawStreams.single['url'], 'https://video.test/master.m3u8');
      expect(res.rawStreams.single['headers'], {
        'Referer': 'https://cdn.test/embed',
        'User-Agent': 'FixtureUA/1.0',
      });
      expect(
        res.logs.map((l) => '${l.level}:${l.message}'),
        containsAll([
          'log:fetching 1399 tv 2 5',
          'warn:redirected true https://cdn.test/embed',
        ]),
      );
    });

    test(
      'supports global getStreams fallback without module.exports',
      () async {
        final runtime = NuvioRuntime(
          assetLoader: _readAssetFile,
          useBackgroundIsolate: false,
        );

        const script = '''
function getStreams(tmdbId, mediaType) {
  return [{ name: 'Global', url: 'https://cdn.test/' + mediaType + '/' + tmdbId + '.mp4' }];
}
''';

        final res = await runtime.execute(
          scriptCode: script,
          tmdbId: '550',
          mediaType: 'movie',
        );
        expect(res.ok, isTrue, reason: res.error);
        expect(res.rawStreams.single['url'], 'https://cdn.test/movie/550.mp4');
      },
    );

    test(
      'contains syntax errors, thrown exceptions, and timeouts cleanly',
      () async {
        final runtime = NuvioRuntime(
          assetLoader: _readAssetFile,
          useBackgroundIsolate: false,
        );

        final syntaxRes = await runtime.execute(
          scriptCode: 'function broken( {',
          tmdbId: '550',
          mediaType: 'movie',
        );
        expect(syntaxRes.ok, isFalse);
        expect(syntaxRes.rawStreams, isEmpty);
        expect(syntaxRes.error, isNotEmpty);

        final throwRes = await runtime.execute(
          scriptCode: '''
        module.exports = {
          getStreams() {
            console.error('about to fail');
            throw new Error('boom!');
          }
        };
        ''',
          tmdbId: '550',
          mediaType: 'movie',
        );
        expect(throwRes.ok, isFalse);
        expect(throwRes.rawStreams, isEmpty);
        expect(throwRes.error, contains('boom!'));
        expect(throwRes.logs.map((l) => l.message), contains('about to fail'));

        final timeoutRes = await runtime.execute(
          scriptCode: '''
        module.exports = {
          getStreams() {
            return new Promise(function () {});
          }
        };
        ''',
          tmdbId: '550',
          mediaType: 'movie',
          timeout: const Duration(milliseconds: 80),
        );
        expect(timeoutRes.ok, isFalse);
        expect(timeoutRes.timedOut, isFalse);
        expect(timeoutRes.error, contains('without pending work'));
        expect(timeoutRes.rawStreams, isEmpty);
      },
    );
  });

  group('NuvioProvider parallel execution', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('nuvio_prov_test_');
      Hive.init(tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('executes enabled scrapers in parallel without blocking on slow or failing scraper', () async {
      final store = NuvioScriptStore(directoryProvider: () async => tempDir);
      final mgr = _RecordingManager(store);
      await mgr.init();

      const repoId = 'repo1';
      final slow = NuvioScraper(
        uid: '$repoId:slow',
        repoId: repoId,
        manifestId: 'slow',
        name: 'SlowHang',
        scriptUrl: 'https://repo.test/slow.js',
        filename: 'slow.js',
        supportedTypes: const ['movie'],
        updatedAtMs: 1,
      );
      final crashing = NuvioScraper(
        uid: '$repoId:crash',
        repoId: repoId,
        manifestId: 'crash',
        name: 'Crasher',
        scriptUrl: 'https://repo.test/crash.js',
        filename: 'crash.js',
        supportedTypes: const ['movie'],
        updatedAtMs: 1,
      );
      final fast = NuvioScraper(
        uid: '$repoId:fast',
        repoId: repoId,
        manifestId: 'fast',
        name: 'FastOK',
        scriptUrl: 'https://repo.test/fast.js',
        filename: 'fast.js',
        supportedTypes: const ['movie'],
        updatedAtMs: 1,
      );

      await Hive.box<Map>(NuvioManager.scrapersBoxName).putAll({
        slow.uid: slow.toMap(),
        crashing.uid: crashing.toMap(),
        fast.uid: fast.toMap(),
      });
      await store.writeScript(
        slow.uid,
        'module.exports = { getStreams: () => new Promise(() => {}) };',
      );
      await store.writeScript(
        crashing.uid,
        'module.exports = { getStreams: () => { throw new Error("fail"); } };',
      );
      await store.writeScript(fast.uid, '''
          module.exports = {
            getStreams: () => [{
              name: "FastMirror",
              url: "https://cdn.example.com/ok.m3u8",
              quality: "1080p",
              headers: { "Origin": "https://cdn.example.com" }
            }]
          };
          ''');
      await mgr.init();

      final runtime = NuvioRuntime(
        assetLoader: _readAssetFile,
        useBackgroundIsolate: false,
        defaultTimeout: const Duration(milliseconds: 120),
      );
      final provider = NuvioProvider(manager: mgr, runtime: runtime);

      final firstPartialSw = Stopwatch()..start();
      Duration? partialAt;
      final streams = await provider.fetchStreamsForTmdb(
        const NuvioTmdbQuery(tmdbId: '550', mediaType: 'movie'),
        perScraperTimeout: const Duration(milliseconds: 150),
        onPartialStreams: (batch) {
          partialAt ??= firstPartialSw.elapsed;
        },
      );

      expect(partialAt, isNotNull);
      expect(streams, hasLength(1));
      expect(streams.single.url, 'https://cdn.example.com/ok.m3u8');
      expect(streams.single.headers, {'Origin': 'https://cdn.example.com'});
      expect(AppLogger.instance.contents, contains('[nuvio] ${crashing.uid}:'));
      expect(AppLogger.instance.contents, contains('without pending work'));

      await mgr.setMaxConcurrentPlugins(1);
      mgr.loaded.clear();
      final firstWave = await provider.fetchStreamsForTmdb(
        const NuvioTmdbQuery(tmdbId: '550', mediaType: 'movie'),
        specificRepoId: repoId,
        stopAfterFirstStreams: true,
      );
      expect(firstWave.single.url, 'https://cdn.example.com/ok.m3u8');
      expect(mgr.loaded, [fast.uid]);

      mgr.loaded.clear();
      final continuation = await provider.fetchStreamsForTmdb(
        const NuvioTmdbQuery(tmdbId: '550', mediaType: 'movie'),
        specificRepoId: repoId,
        scraperOrder: [slow.uid, fast.uid, crashing.uid],
        offset: 1,
        limit: 1,
      );
      expect(continuation.single.url, 'https://cdn.example.com/ok.m3u8');
      expect(mgr.loaded, [fast.uid]);

    });

    test('honors dynamic maxConcurrentProvider changes across parallel runs', () async {
      var limit = 2;
      var entered = 0;
      var maxSimultaneous = 0;
      final inFlightGates = List.generate(4, (_) => Completer<void>());
      final gatedRuntime = NuvioRuntime(
        assetLoader: _readAssetFile,
        useBackgroundIsolate: false,
        maxConcurrentProvider: () => limit,
        httpHandler: (req, _) async {
          final idx = int.parse(req.url.split('/').last);
          entered++;
          if (entered > maxSimultaneous) maxSimultaneous = entered;
          await inFlightGates[idx].future;
          entered--;
          return const NuvioHttpResponse(
            status: 200,
            url: 'https://ok.test',
            body: 'https://cdn.test/s.m3u8',
          );
        },
      );

      final runs = List.generate(
        4,
        (i) => gatedRuntime.execute(
          scriptCode: '''
            module.exports = {
              getStreams: function() {
                return fetch('https://gate2.test/$i').then(function(r) { return r.text(); }).then(function(u) {
                  return [{ name: 'G$i', url: u }];
                });
              }
            };
          ''',
          tmdbId: '550',
          mediaType: 'movie',
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(entered, 2);
      expect(maxSimultaneous, 2);

      for (final g in inFlightGates) {
        g.complete();
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      final results = await Future.wait(runs);
      expect(results.every((r) => r.ok && r.rawStreams.length == 1), isTrue);
      expect(maxSimultaneous, 2);

      // Increasing limit dynamically allows more concurrent runs without recreating NuvioRuntime.
      limit = 4;
      entered = 0;
      maxSimultaneous = 0;
      for (var i = 0; i < inFlightGates.length; i++) {
        inFlightGates[i] = Completer<void>();
      }
      final expandedRuns = List.generate(
        4,
        (i) => gatedRuntime.execute(
          scriptCode: '''
            module.exports = {
              getStreams: function() {
                return fetch('https://gate3.test/$i').then(function(r) { return r.text(); }).then(function(u) {
                  return [{ name: 'E$i', url: u }];
                });
              }
            };
          ''',
          tmdbId: '550',
          mediaType: 'movie',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(entered, 4);
      expect(maxSimultaneous, 4);
      for (final g in inFlightGates) {
        g.complete();
      }
      await Future.wait(expandedRuns);
    });
  });
}

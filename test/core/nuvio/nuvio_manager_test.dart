import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watch_app/core/zmode/match_store.dart';
import 'package:watch_app/core/zmode/zmode_ids.dart';
import 'package:watch_app/core/zmode/zmode_source_prefs.dart';
import 'package:watch_app/core/nuvio/nuvio_manager.dart';
import 'package:watch_app/core/nuvio/nuvio_models.dart';
import 'package:watch_app/core/nuvio/nuvio_runtime.dart';
import 'package:watch_app/core/nuvio/nuvio_script_store.dart';
import 'package:watch_app/core/playback/pinned_sources.dart';
import 'package:watch_app/core/profiles/profile_sources.dart';

class _MapHttpAdapter implements HttpClientAdapter {
  _MapHttpAdapter(this.routes);

  final Map<String, ({int status, String body})> routes;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final hit = routes[options.uri.toString()];
    if (hit == null) {
      return ResponseBody.fromString('Not Found', 404);
    }
    return ResponseBody.fromString(hit.body, hit.status);
  }
}

class _BatchRecordingBox implements Box<Map> {
  _BatchRecordingBox(this.box);

  final Box<Map> box;
  final List<int> batchSizes = [];

  @override
  Iterable<Map> get values => box.values;

  @override
  Future<void> putAll(Map<dynamic, Map> entries) {
    batchSizes.add(entries.length);
    return box.putAll(entries);
  }

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) => box.deleteAll(keys);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SettingsRuntime extends NuvioRuntime {
  int loads = 0;

  @override
  Future<List<NuvioSetting>> loadScraperSettings(
    NuvioScraper scraper, {
    required Future<String?> Function(CancelToken) loadScript,
  }) async {
    loads++;
    expect(await loadScript(CancelToken()), '/* cached script */');
    return const [
      NuvioSetting(key: '', label: 'Note', type: NuvioSettingType.info),
      NuvioSetting(
        key: 'enabled',
        label: 'Enabled',
        type: NuvioSettingType.toggle,
        defaultValue: false,
      ),
    ];
  }
}

void main() {
  late Directory tempDir;
  late Directory scriptDir;
  late NuvioScriptStore scriptStore;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('nuvio_mgr_test_');
    scriptDir = Directory('${tempDir.path}${Platform.pathSeparator}scripts');
    await scriptDir.create(recursive: true);
    Hive.init(tempDir.path);
    scriptStore = NuvioScriptStore(directoryProvider: () async => scriptDir);
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('caches schemas and preserves overrides through refresh', () async {
    const manifestUrl = 'https://repo.test/manifest.json';
    final dio = Dio()..httpClientAdapter = _MapHttpAdapter({
      manifestUrl: (
        status: 200,
        body: '{"scrapers":[{"id":"sample","filename":"sample.js","hasSettings":true}]}',
      ),
      'https://repo.test/sample.js': (status: 200, body: '/* cached script */'),
    });
    final runtime = _SettingsRuntime();
    addTearDown(runtime.dispose);
    final manager = NuvioManager(
      dio: dio,
      scriptStore: scriptStore,
      runtimeFactory: () => runtime,
    );
    await manager.init();
    final scraper = (await manager.addRepo(manifestUrl)).scrapers.single;
    expect(runtime.loads, 0);
    final results = await Future.wait([
      manager.resolveSettings(scraper),
      manager.resolveSettings(scraper),
    ]);
    expect(results.first, hasLength(2));
    expect(results.last, results.first);
    expect(runtime.loads, 1);
    expect(manager.scraperConfig(scraper), {'enabled': false});
    await manager.setScraperConfig(scraper.uid, {'': 'ignored', 'enabled': true});
    expect(manager.scraperConfig(scraper), {'enabled': true});

    final refreshed = (await manager.refreshRepo(scraper.repoId)).scrapers.single;
    expect(refreshed.settings, results.first);
    expect(refreshed.settingsResolved, isFalse);
    expect(manager.scraperConfig(refreshed), {'enabled': true});
    expect(runtime.loads, 1);

    await Future.wait([
      manager.resolveSettings(refreshed),
      manager.resolveSettings(refreshed),
    ]);
    expect(runtime.loads, 2);
    expect(manager.scrapers.single.settingsResolved, isTrue);
    expect(manager.scraperConfig(refreshed), {'enabled': true});

    final reopened = NuvioManager(
      scriptStore: scriptStore,
      runtimeFactory: () => runtime,
    );
    await reopened.init();
    expect(await reopened.resolveSettings(scraper), results.first);
    expect(reopened.scraperConfig(scraper), {'enabled': true});
    expect(runtime.loads, 2);
  });

  test('restores overrides before a dynamic schema is available', () async {
    final manager = NuvioManager(scriptStore: scriptStore);
    final parsed = NuvioManifestParser.parse(
      '{"scrapers":[{"id":"sample","filename":"sample.js","hasSettings":true}]}',
      manifestUrl: 'https://repo.test/manifest.json',
    );
    final scraper = parsed.scrapers.single;
    await manager.restoreBackupState({
      'repos': [parsed.repo.toMap()],
      'scrapers': [scraper.toMap()],
      'scraperSettings': {
        scraper.uid: {'region': 'gb', 'enabled': true},
      },
    });
    expect(manager.scrapers.single.settings, isEmpty);
    final config = manager.scraperConfig(scraper);
    expect(config, {'region': 'gb', 'enabled': true});
    config.clear();
    expect(manager.scraperConfig(scraper), {'region': 'gb', 'enabled': true});
  });

  test(
    'addRepo, toggle persistence, refresh preservation, and removeRepo',
    () async {
      const manifestUrl = 'https://repo.test/manifest.json';
      final routes = <String, ({int status, String body})>{
        manifestUrl: (
          status: 200,
          body: jsonEncode({
            'name': 'Test Repo',
            'version': '1.0.0',
            'scrapers': [
              {
                'id': 'alpha',
                'name': 'Alpha',
                'filename': 'alpha.js',
                'version': '1.0.0',
                'supportedTypes': ['movie', 'series'],
                'settings': [
                  {'key': 'region', 'type': 'select', 'options': ['us', 'gb'], 'default': 'us'},
                  {'id': 'account', 'type': 'text', 'defaultValue': 'guest'},
                  {'name': 'secret', 'type': 'password'},
                  {'key': 'enabled', 'type': 'toggle', 'default': true},
                ],
              },
              {
                'id': 'beta',
                'name': 'Beta',
                'filename': 'beta.js',
                'version': '1.0.0',
                'supportedTypes': ['tv'],
              },
            ],
          }),
        ),
        'https://repo.test/alpha.js': (
          status: 200,
          body: 'module.exports = { getStreams: () => [] };',
        ),
        'https://repo.test/beta.js': (
          status: 200,
          body: 'module.exports = { getStreams: () => [] };',
        ),
      };

      final dio = Dio()..httpClientAdapter = _MapHttpAdapter(routes);
      final mgr = NuvioManager(dio: dio, scriptStore: scriptStore);
      await mgr.init();

      final added = await mgr.addRepo(manifestUrl);
      expect(added.repo.name, 'Test Repo');
      expect(mgr.repos, hasLength(1));
      expect(mgr.scrapers, hasLength(2));

      final alpha = mgr.scrapers.firstWhere((s) => s.manifestId == 'alpha');
      final beta = mgr.scrapers.firstWhere((s) => s.manifestId == 'beta');
      expect(await scriptStore.hasScript(alpha.uid), isTrue);
      expect(await scriptStore.readScript(alpha.uid), contains('getStreams'));
      expect(mgr.scraperConfig(alpha), {'region': 'us', 'account': 'guest', 'enabled': true});
      await mgr.setScraperConfig(alpha.uid, {
        'region': 'gb', 'account': 'viewer', 'secret': 'fixture', 'enabled': false,
      });

      // Disable beta and flip global toggle off then back on across restart.
      await mgr.setScraperEnabled(beta.uid, false);
      await mgr.setGlobalEnabled(false);
      expect(mgr.enabledScrapers, isEmpty);

      await Hive.close();
      Hive.init(tempDir.path);
      final reloaded = NuvioManager(dio: dio, scriptStore: scriptStore);
      await reloaded.init();
      expect(reloaded.globalEnabled, isFalse);
      expect(reloaded.scraperByUid(beta.uid)?.enabled, isFalse);

      await reloaded.setGlobalEnabled(true);
      expect(reloaded.enabledScrapersFor('tv').map((s) => s.uid), [alpha.uid]);
      expect(reloaded.enabledScrapersFor('movie').map((s) => s.uid), [
        alpha.uid,
      ]);

      // Refresh updates alpha, keeps beta disabled state, removes gamma, drops beta? No:
      // keep beta disabled & replace alpha v2 + drop beta? Test removing beta cleanly!
      routes[manifestUrl] = (
        status: 200,
        body: jsonEncode({
          'name': 'Test Repo',
          'version': '1.1.0',
          'scrapers': [
            {
              'id': 'alpha',
              'name': 'Alpha Updated',
              'filename': 'alpha.js',
              'version': '2.0.0',
              'supportedTypes': ['movie'],
              'config': {
                'region': {'type': 'dropdown', 'options': {'us': 'US', 'gb': 'UK'}, 'default': 'us'},
                'account': {'type': 'text'},
                'secret': {'type': 'password'},
                'enabled': {'type': 'boolean', 'default': true},
                'limit': {'type': 'number', 'defaultValue': 3},
              },
            },
            {
              'id': 'gamma',
              'name': 'Gamma New',
              'filename': 'gamma.js',
              'version': '1.0.0',
              'supportedTypes': ['tv'],
            },
          ],
        }),
      );
      routes['https://repo.test/alpha.js'] = (
        status: 200,
        body: '/* v2 */ module.exports = { getStreams: () => [] };',
      );
      routes['https://repo.test/gamma.js'] = (
        status: 200,
        body: 'module.exports = { getStreams: () => [] };',
      );

      // Disable alpha before refresh to prove existing per-scraper toggle stays false.
      await reloaded.setScraperEnabled(alpha.uid, false);
      final refreshed = await reloaded.refreshRepo(added.repo.id);
      expect(refreshed.repo.version, '1.1.0');
      expect(reloaded.scraperByUid(alpha.uid)?.enabled, isFalse);
      expect(reloaded.scraperByUid(alpha.uid)?.version, '2.0.0');
      expect(await scriptStore.readScript(alpha.uid), contains('/* v2 */'));
      expect(reloaded.scraperByUid(beta.uid), isNull);
      expect(await scriptStore.hasScript(beta.uid), isFalse);
      expect(reloaded.scrapers.map((s) => s.manifestId), contains('gamma'));

      // Backup round-trip & lazy re-download when script deleted from disk.
      final updated = reloaded.scraperByUid(alpha.uid)!;
      final settings = {
        'region': 'gb', 'account': 'viewer', 'secret': 'fixture', 'enabled': false, 'limit': 3,
      };
      expect(reloaded.scraperConfig(updated), settings);
      final snapshot = reloaded.exportBackupState();
      await reloaded.removeRepo(added.repo.id);
      expect(reloaded.repos, isEmpty);
      expect(reloaded.scrapers, isEmpty);
      expect(await scriptStore.hasScript(alpha.uid), isFalse);

      expect(reloaded.exportBackupState()['scraperSettings'], isEmpty);
      expect(reloaded.scraperConfig(updated), {'region': 'us', 'enabled': true, 'limit': 3});
      await reloaded.restoreBackupState(snapshot);
      expect(reloaded.scraperConfig(reloaded.scraperByUid(alpha.uid)!), settings);
      expect(reloaded.repos, hasLength(1));
      expect(reloaded.scraperByUid(alpha.uid)?.enabled, isFalse);
      final lazyLoaded = await reloaded.loadScript(
        reloaded.scraperByUid(alpha.uid)!,
      );
      expect(lazyLoaded, contains('/* v2 */'));
    },
  );

  test(
    'groupByRepo and enableInStremioMode persist across restarts, profiles, and backup',
    () async {
      await ProfileSources.init();
      var currentProfile = 'default';
      final profiles = ProfileSources(activeProfileId: () => currentProfile);
      await profiles.setUsesPrimary('kid', false);

      final dio = Dio();
      final mgr = NuvioManager(
        dio: dio,
        scriptStore: scriptStore,
        profiles: profiles,
      );
      await mgr.init();

      // Defaults on fresh install.
      expect(mgr.groupByRepo, isTrue);
      expect(mgr.enableInStremioMode, isFalse);
      expect(mgr.maxConcurrentPlugins, NuvioManager.defaultConcurrentPlugins);

      await mgr.setGroupByRepo(false);
      await mgr.setEnableInStremioMode(true);
      await mgr.setMaxConcurrentPlugins(6);
      expect(mgr.groupByRepo, isFalse);
      expect(mgr.enableInStremioMode, isTrue);
      expect(mgr.maxConcurrentPlugins, 6);

      // Concurrency clamps cleanly to 1..10.
      await mgr.setMaxConcurrentPlugins(0);
      expect(mgr.maxConcurrentPlugins, NuvioManager.minConcurrentPlugins);
      await mgr.setMaxConcurrentPlugins(99);
      expect(mgr.maxConcurrentPlugins, NuvioManager.maxConcurrentPluginsLimit);
      await mgr.setMaxConcurrentPlugins(5);

      // Independent profile keeps its own settings.
      currentProfile = 'kid';
      profiles.profileChanged();
      expect(mgr.groupByRepo, isTrue);
      expect(mgr.enableInStremioMode, isFalse);
      await mgr.setGroupByRepo(false);
      expect(mgr.groupByRepo, isFalse);
      expect(mgr.enableInStremioMode, isFalse);

      // Persist across Hive.close() + re-init.
      currentProfile = 'default';
      profiles.profileChanged();
      final backup = mgr.exportBackupState();

      await Hive.close();
      Hive.init(tempDir.path);
      await ProfileSources.init();
      final profiles2 = ProfileSources(activeProfileId: () => currentProfile);
      final reloaded = NuvioManager(
        dio: dio,
        scriptStore: scriptStore,
        profiles: profiles2,
      );
      await reloaded.init();
      expect(reloaded.groupByRepo, isFalse);
      expect(reloaded.enableInStremioMode, isTrue);
      expect(reloaded.maxConcurrentPlugins, 5);

      currentProfile = 'kid';
      profiles2.profileChanged();
      expect(reloaded.groupByRepo, isFalse);
      expect(reloaded.enableInStremioMode, isFalse);

      // Wiping & restoring from backup restores both flags and profile maps.
      await reloaded.restoreBackupState(null, replaceExisting: true);
      currentProfile = 'default';
      profiles2.profileChanged();
      expect(reloaded.groupByRepo, isTrue);
      expect(reloaded.enableInStremioMode, isFalse);
      expect(
        reloaded.maxConcurrentPlugins,
        NuvioManager.defaultConcurrentPlugins,
      );

      await reloaded.restoreBackupState(backup);
      expect(reloaded.groupByRepo, isFalse);
      expect(reloaded.enableInStremioMode, isTrue);
      expect(reloaded.maxConcurrentPlugins, 5);
      currentProfile = 'kid';
      profiles2.profileChanged();
      expect(reloaded.groupByRepo, isFalse);
      expect(reloaded.enableInStremioMode, isFalse);

      reloaded.dispose();
      mgr.dispose();
    },
  );

  test(
    'removeRepo followed immediately by addRepo succeeds and tolerates individual script failures on 40+ plugin repos',
    () async {
      final plugins = List.generate(
        42,
        (i) => {
          'id': 'p$i',
          'name': 'Plugin $i',
          'version': '1.0.0',
          'description': 'X' * 350,
          'types': ['movie', 'tv'],
          'scriptUrl': 'https://repo.test/p$i.js',
        },
      );
      var concurrentDownloads = 0;
      var peakDownloads = 0;

      final dio = Dio()
        ..httpClientAdapter = _AsyncHttpAdapter((options) async {
          if (options.uri.path == '/manifest.json') {
            return ResponseBody.fromString(
              jsonEncode({
                'name': 'Large Repo',
                'version': '1.0.0',
                'scrapers': plugins,
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          concurrentDownloads++;
          if (concurrentDownloads > peakDownloads) {
            peakDownloads = concurrentDownloads;
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
          concurrentDownloads--;
          if (options.uri.path == '/p0.js') {
            return ResponseBody.fromString('error', 500);
          }
          return ResponseBody.fromString(
            'module.exports = { getStreams: () => [] };',
            200,
          );
        });

      final scraperBox = _BatchRecordingBox(
        await Hive.openBox<Map>(NuvioManager.scrapersBoxName),
      );
      final mgr = NuvioManager(
        dio: dio,
        scriptStore: scriptStore,
        scrapersBox: scraperBox,
      );
      await mgr.init();

      final first = await mgr.addRepo('https://repo.test/manifest.json');
      expect(first.scrapers.length, 41);
      expect(scraperBox.batchSizes, [41]);
      expect(first.failedScrapers, ['Plugin 0']);
      expect(peakDownloads, lessThanOrEqualTo(4));

      await mgr.removeRepo(first.repo.id);
      expect(mgr.repos, isEmpty);
      expect(mgr.scrapers, isEmpty);

      // Pinned references for removed repos are cleared when PinnedSources is open.
      await PinnedSources.init();
      await PinnedSources.toggle('nuvio_repo:${first.repo.id}');
      expect(PinnedSources.isPinned('nuvio_repo:${first.repo.id}'), isTrue);

      // Immediately re-add the same repo URL cleanly (>16KB manifest exercises Isolate.run).
      final second = await mgr.addRepo('https://repo.test/manifest.json');
      expect(second.scrapers.length, 41);
      expect(scraperBox.batchSizes, [41, 41]);
      expect(mgr.repos, hasLength(1));
      final matchStore = await MatchStore.open();
      final prefs = await ZSourcePrefs.open();
      const title = ZCanonical(ZKind.anime, 'mal:61987');
      final repoSource = 'nuvio_repo:${second.repo.id}';
      final staleScraper = 'nuvio:${second.repo.id}:previously-removed';
      await PinnedSources.toggle(staleScraper);
      await matchStore.pin(title, SourceMatch(
        sourceId: staleScraper,
        showUrl: 'example',
        showId: 'example',
        showTitle: 'Example',
        pinned: true,
      ));
      await matchStore.rememberLastPlayed(title, repoSource);
      await prefs.set(ZKind.anime, repoSource);

      await mgr.removeRepo(second.repo.id);
      expect(PinnedSources.isPinned(repoSource), isFalse);
      expect(PinnedSources.isPinned(staleScraper), isFalse);
      expect(matchStore.get(title, staleScraper), isNull);
      expect(matchStore.lastPlayed(title), isNull);
      expect(prefs.get(ZKind.anime), isNull);
      mgr.dispose();
    },
  );
}

class _AsyncHttpAdapter implements HttpClientAdapter {
  _AsyncHttpAdapter(this._onFetch);
  final Future<ResponseBody> Function(RequestOptions options) _onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _onFetch(options);

  @override
  void close({bool force = false}) {}
}

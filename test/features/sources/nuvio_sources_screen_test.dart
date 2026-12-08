import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/app_mode.dart';
import 'package:watch_app/core/di/injector.dart' show sl;
import 'package:watch_app/core/mihon/mihon_manager.dart';
import 'package:watch_app/core/nuvio/nuvio_manager.dart';
import 'package:watch_app/core/nuvio/nuvio_models.dart';
import 'package:watch_app/core/nuvio/nuvio_provider.dart';
import 'package:watch_app/core/nuvio/nuvio_runtime.dart';
import 'package:watch_app/core/provider/cloudstream_provider.dart';
import 'package:watch_app/core/provider/provider_manager.dart';
import 'package:watch_app/core/provider/provider_registry.dart';
import 'package:watch_app/core/provider/provider_repo_registry.dart';
import 'package:watch_app/core/state/active_source_cubit.dart';
import 'package:watch_app/features/sources/nuvio_sources_screen.dart';
import 'package:watch_app/features/sources/providers_hub_screen.dart';
import 'package:watch_app/l10n/app_localizations.dart';

class _MemNuvioManager extends NuvioManager {
  List<NuvioSetting> declaredSettings = const [];
  Completer<List<NuvioSetting>>? pendingSettings;
  int settingsLoads = 0;
  String scraperAuthor = 'sample nuvio repo';

  @override
  Future<List<NuvioSetting>> resolveSettings(NuvioScraper scraper) {
    settingsLoads++;
    return pendingSettings!.future;
  }

  Map<String, dynamic> savedSettings = {};

  @override
  Map<String, dynamic> scraperConfig(NuvioScraper scraper) => savedSettings;

  @override
  Future<void> setScraperConfig(String uid, Map<String, dynamic> values) async {
    savedSettings = Map.of(values);
  }

  bool _global = true;
  bool _stremio = false;
  bool _groupByRepo = true;
  int _maxConcurrent = 3;
  final List<NuvioRepo> _repos = [];
  final List<NuvioScraper> _scrapers = [];
  bool failNextAdd = false;
  int refreshCalls = 0;

  @override
  bool get isInitialized => true;

  @override
  bool get globalEnabled => _global;

  @override
  bool get enableInStremioMode => _stremio;

  @override
  bool get groupByRepo => _groupByRepo;

  @override
  int get maxConcurrentPlugins => _maxConcurrent;

  @override
  List<NuvioRepo> get repos => List.unmodifiable(_repos);

  @override
  List<NuvioScraper> get scrapers => List.unmodifiable(_scrapers);

  @override
  List<NuvioScraper> scrapersForRepo(String repoId) =>
      _scrapers.where((s) => s.repoId == repoId).toList();

  @override
  List<NuvioScraper> get enabledScrapers =>
      _global ? _scrapers.where((s) => s.enabled).toList() : const [];

  @override
  Future<void> setGlobalEnabled(bool enabled) async {
    _global = enabled;
    notifyListeners();
  }

  @override
  Future<void> setEnableInStremioMode(bool enabled) async {
    _stremio = enabled;
    notifyListeners();
  }

  @override
  Future<void> setGroupByRepo(bool enabled) async {
    _groupByRepo = enabled;
    notifyListeners();
  }

  @override
  Future<void> setMaxConcurrentPlugins(int count) async {
    _maxConcurrent = count.clamp(
      NuvioManager.minConcurrentPlugins,
      NuvioManager.maxConcurrentPluginsLimit,
    );
    notifyListeners();
  }

  @override
  Future<void> setScraperEnabled(String uid, bool enabled) async {
    final i = _scrapers.indexWhere((s) => s.uid == uid);
    if (i >= 0) {
      _scrapers[i] = _scrapers[i].copyWith(enabled: enabled);
      notifyListeners();
    }
  }

  @override
  Future<NuvioRepoSyncResult> addRepo(
    String manifestUrl, {
    CancelToken? cancelToken,
  }) async {
    if (failNextAdd) {
      throw const NuvioManifestException('Bad manifest');
    }
    final repo = NuvioRepo(
      id: 'repo_1',
      name: 'Sample Nuvio Repo',
      author: 'Repo Maintainer',
      description: 'An example repository',
      manifestUrl: manifestUrl,
      version: '1.0.0',
      addedAtMs: 1,
      updatedAtMs: 1,
    );
    final scraper = NuvioScraper(
      uid: 'repo_1:vid',
      settings: declaredSettings,
      hasSettings: pendingSettings != null,
      repoId: 'repo_1',
      manifestId: 'vid',
      name: 'VidPlugin',
      author: scraperAuthor,
      description: 'Finds movie and TV links',
      contentLanguage: 'en',
      scriptUrl: 'https://repo.test/vid.js',
      filename: 'vid.js',
      version: '2.1.0',
      supportedTypes: const ['movie', 'tv'],
      enabled: true,
      updatedAtMs: 1,
    );
    _repos
      ..clear()
      ..add(repo);
    _scrapers
      ..clear()
      ..add(scraper);
    notifyListeners();
    return NuvioRepoSyncResult(repo: repo, scrapers: [scraper]);
  }

  @override
  Future<NuvioRepoSyncResult> refreshRepo(
    String repoId, {
    CancelToken? cancelToken,
  }) async {
    refreshCalls++;
    notifyListeners();
    return NuvioRepoSyncResult(
      repo: _repos.firstWhere((r) => r.id == repoId),
      scrapers: scrapersForRepo(repoId),
    );
  }

  @override
  Future<void> removeRepo(String repoId) async {
    _repos.removeWhere((r) => r.id == repoId);
    _scrapers.removeWhere((s) => s.repoId == repoId);
    notifyListeners();
  }
}

void main() {
  Widget wrap(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: child,
  );

  testWidgets('plugin settings gear edits and saves masked fields', (tester) async {
    final manager = _MemNuvioManager()
      ..scraperAuthor = 'Plugin Author'
      ..declaredSettings = const [
        NuvioSetting(key: 'secret', label: 'API token', type: NuvioSettingType.password),
      ];
    await manager.addRepo('https://repo.test/manifest.json');
    await tester.pumpWidget(wrap(NuvioSourcesScreen(
      manager: manager,
      provider: NuvioProvider(manager: manager, runtime: NuvioRuntime()),
    )));
    final expand = find.byKey(const Key('nuvio_expand_repo_1'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final gear = find.byKey(const Key('nuvio_settings_repo_1:vid'));
    await tester.ensureVisible(gear);
    await tester.pumpAndSettle();
    expect(find.text('An example repository'), findsOneWidget);
    expect(find.text('Repo Maintainer'), findsOneWidget);
    expect(find.text('Plugin Author'), findsOneWidget);
    expect(find.text('Finds movie and TV links'), findsOneWidget);
    expect(find.text('EN'), findsOneWidget);
    expect(find.byIcon(Icons.extension_rounded), findsOneWidget);
    expect(
      find.descendant(of: gear, matching: find.byIcon(Icons.settings_outlined)),
      findsOneWidget,
    );
    await tester.tap(gear);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('nuvio_config_secret'));
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.enterText(field, 'fixture-token');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(manager.savedSettings, {'secret': 'fixture-token'});
  });

  testWidgets('hasSettings shows a gear and loads the schema on tap', (
    tester,
  ) async {
    final pending = Completer<List<NuvioSetting>>();
    final manager = _MemNuvioManager()..pendingSettings = pending;
    await manager.addRepo('https://repo.test/manifest.json');
    await tester.pumpWidget(wrap(NuvioSourcesScreen(
      manager: manager,
      provider: NuvioProvider(manager: manager, runtime: NuvioRuntime()),
    )));
    final expand = find.byKey(const Key('nuvio_expand_repo_1'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();

    final gear = find.byKey(const Key('nuvio_settings_repo_1:vid'));
    expect(gear, findsOneWidget);
    expect(manager.settingsLoads, 0);
    await tester.ensureVisible(gear);
    await tester.pumpAndSettle();
    await tester.tap(gear);
    await tester.pump();
    expect(manager.settingsLoads, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.complete(const [
      NuvioSetting(key: '', label: 'Read this note', type: NuvioSettingType.info),
      NuvioSetting(key: 'region', label: 'Region', type: NuvioSettingType.text),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Read this note'), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    expect(find.byKey(const ValueKey('nuvio_config_region')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('retries a failed schema load and shows the field hint', (
    tester,
  ) async {
    final failed = Completer<List<NuvioSetting>>();
    final manager = _MemNuvioManager()..pendingSettings = failed;
    await manager.addRepo('https://repo.test/manifest.json');
    await tester.pumpWidget(wrap(NuvioSourcesScreen(
      manager: manager,
      provider: NuvioProvider(manager: manager, runtime: NuvioRuntime()),
    )));
    final expand = find.byKey(const Key('nuvio_expand_repo_1'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final gear = find.byKey(const Key('nuvio_settings_repo_1:vid'));
    await tester.ensureVisible(gear);
    await tester.pumpAndSettle();
    await tester.tap(gear);
    await tester.pump();

    failed.completeError(StateError('failed to load schema'));
    await tester.pumpAndSettle();
    final retry = find.widgetWithText(TextButton, 'Retry');
    expect(retry, findsOneWidget);
    final pending = Completer<List<NuvioSetting>>();
    manager.pendingSettings = pending;
    await tester.tap(retry);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.complete(const [
      NuvioSetting(
        key: 'region',
        label: 'Region',
        type: NuvioSettingType.text,
        placeholder: 'Example region',
      ),
    ]);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('nuvio_config_region'));
    expect(tester.widget<TextField>(field).decoration?.hintText, 'Example region');
    expect(manager.settingsLoads, 2);
    expect(retry, findsNothing);
  });

  for (final edit in [false, true]) {
    testWidgets('shows cached fields during refresh (edited: $edit)', (
      tester,
    ) async {
      final pending = Completer<List<NuvioSetting>>();
      final manager = _MemNuvioManager()
        ..pendingSettings = pending
        ..savedSettings = {'region': 'cached'}
        ..declaredSettings = const [
          NuvioSetting(
            key: 'region',
            label: 'Cached region',
            type: NuvioSettingType.text,
          ),
        ];
      await manager.addRepo('https://repo.test/manifest.json');
      await tester.pumpWidget(wrap(NuvioSourcesScreen(
        manager: manager,
        provider: NuvioProvider(manager: manager, runtime: NuvioRuntime()),
      )));
      final expand = find.byKey(const Key('nuvio_expand_repo_1'));
      await tester.ensureVisible(expand);
      await tester.pumpAndSettle();
      await tester.tap(expand);
      await tester.pumpAndSettle();
      final gear = find.byKey(const Key('nuvio_settings_repo_1:vid'));
      await tester.ensureVisible(gear);
      await tester.pumpAndSettle();
      await tester.tap(gear);
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('nuvio_config_region'));
      expect(manager.settingsLoads, 1);
      expect(tester.widget<TextField>(field).controller?.text, 'cached');
      if (edit) await tester.enterText(field, 'draft');

      manager.savedSettings = {'region': 'updated'};
      pending.complete(const [
        NuvioSetting(
          key: 'region',
          label: 'Updated region',
          type: NuvioSettingType.text,
        ),
      ]);
      await tester.pumpAndSettle();
      final input = tester.widget<TextField>(field);
      expect(input.controller?.text, edit ? 'draft' : 'updated');
      expect(input.decoration?.labelText, edit ? 'Cached region' : 'Updated region');
    });
  }

  testWidgets('adds, toggles, refreshes, shows errors, and removes repo', (
    tester,
  ) async {
    final mgr = _MemNuvioManager();
    final provider = NuvioProvider(
      manager: mgr,
      runtime: NuvioRuntime(useBackgroundIsolate: false),
    );

    await tester.pumpWidget(
      wrap(NuvioSourcesScreen(manager: mgr, provider: provider)),
    );
    await tester.pump();

    expect(find.text('No Nuvio repositories added yet.'), findsOneWidget);

    // Failed add shows error banner cleanly.
    mgr.failNextAdd = true;
    await tester.tap(find.byKey(const Key('nuvio_add_repo_btn')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('nuvio_add_repo_input')),
      'https://broken.test/manifest.json',
    );
    await tester.tap(find.byKey(const Key('nuvio_add_repo_submit')));
    await tester.pump();
    expect(find.byKey(const Key('nuvio_error_banner')), findsOneWidget);

    // Successful add renders repo, version & supportedTypes badges.
    mgr.failNextAdd = false;
    await tester.tap(find.byKey(const Key('nuvio_add_repo_btn')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('nuvio_add_repo_input')),
      'https://repo.test/manifest.json',
    );
    await tester.tap(find.byKey(const Key('nuvio_add_repo_submit')));
    await tester.pump();

    expect(find.text('Sample Nuvio Repo'), findsOneWidget);
    expect(find.text('VidPlugin'), findsNothing);
    expect(find.text('1/1 enabled'), findsOneWidget);

    // Beta badge & new toggles render on the screen.
    expect(find.byKey(const Key('nuvio_beta_badge')), findsOneWidget);
    expect(find.text('BETA'), findsOneWidget);
    expect(find.byKey(const Key('nuvio_stremio_mode_switch')), findsOneWidget);
    expect(find.byKey(const Key('nuvio_group_by_repo_switch')), findsOneWidget);
    expect(find.byKey(const Key('nuvio_concurrency_value')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    // Toggle global, Stremio Mode, groupByRepo, concurrency stepper, and per-scraper switches.
    await tester.tap(find.byKey(const Key('nuvio_global_switch')));
    await tester.pump();
    expect(mgr.globalEnabled, isFalse);

    await tester.tap(find.byKey(const Key('nuvio_stremio_mode_switch')));
    await tester.pump();
    expect(mgr.enableInStremioMode, isTrue);

    await tester.tap(find.byKey(const Key('nuvio_group_by_repo_switch')));
    await tester.pump();
    expect(mgr.groupByRepo, isFalse);

    await tester.tap(find.byKey(const Key('nuvio_concurrency_inc_btn')));
    await tester.pump();
    expect(mgr.maxConcurrentPlugins, 4);
    await tester.tap(find.byKey(const Key('nuvio_concurrency_dec_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('nuvio_concurrency_dec_btn')));
    await tester.pump();
    expect(mgr.maxConcurrentPlugins, 2);

    final expand = find.byKey(const Key('nuvio_expand_repo_1'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.text('VidPlugin'), findsOneWidget);
    expect(find.text('sample nuvio repo'), findsNothing);
    expect(find.byKey(const Key('nuvio_settings_repo_1:vid')), findsNothing);
    expect(find.text('v2.1.0'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('nuvio_switch_repo_1:vid')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nuvio_switch_repo_1:vid')));
    await tester.pump();
    expect(mgr.scrapers.single.enabled, isFalse);

    // Refresh repo.
    await tester.ensureVisible(find.byKey(const Key('nuvio_refresh_repo_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nuvio_refresh_repo_1')));
    await tester.pump();
    expect(mgr.refreshCalls, 1);

    // Remove repo via confirm dialog.
    await tester.ensureVisible(find.byKey(const Key('nuvio_remove_repo_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nuvio_remove_repo_1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('nuvio_confirm_remove_btn')));
    await tester.pump();

    expect(find.text('Sample Nuvio Repo'), findsNothing);
    expect(find.text('No Nuvio repositories added yet.'), findsOneWidget);
  });

  testWidgets('ProvidersHubScreen displays BETA badge on Nuvio Plugins entry', (
    tester,
  ) async {
    await sl.reset();
    addTearDown(sl.reset);
    sl
      ..registerSingleton<AppMode>(const AppMode(isTv: false))
      ..registerSingleton<ProviderRegistry>(_HubFakeProviderRegistry())
      ..registerSingleton<ProviderReposRegistry>(_HubFakeReposRegistry())
      ..registerSingleton<CloudStreamManager>(CloudStreamManager())
      ..registerSingleton<AniyomiManager>(AniyomiManager())
      ..registerSingleton<MihonManager>(MihonManager())
      ..registerSingleton<ActiveSourceCubit>(ActiveSourceCubit(fallback: ''))
      ..registerSingleton<NuvioManager>(_MemNuvioManager());

    await tester.pumpWidget(wrap(const ProvidersHubScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Nuvio Plugins'), findsOneWidget);
    expect(find.text('BETA'), findsOneWidget);
  });
}

class _HubFakeProviderRegistry implements ProviderRegistry {
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);

  @override
  List<ProviderRegistryEntry> getAll() => const [];

  @override
  ProviderRegistryEntry? entryFor(String sourceId) => null;

  @override
  Set<String> nsfwSourceIds() => const {};

  @override
  String? typeOf(String sourceId) => null;
}

class _HubFakeReposRegistry implements ProviderReposRegistry {
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);

  @override
  List<ProviderRepo> getAll() => const [];
}

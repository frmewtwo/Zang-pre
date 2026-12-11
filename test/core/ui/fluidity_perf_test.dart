import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/app_mode.dart';
import 'package:watch_app/core/cache/artwork_prefetch_scheduler.dart';
import 'package:watch_app/core/di/injector.dart';
import 'package:watch_app/core/models/media_item.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/poster_source/custom_poster_prefs.dart';
import 'package:watch_app/core/ui/animation_prefs.dart';
import 'package:watch_app/core/ui/artwork_resolution.dart';
import 'package:watch_app/core/ui/content_row.dart';
import 'package:watch_app/core/ui/frame_diagnostics.dart';
import 'package:watch_app/core/ui/performance_prefs.dart';
import 'package:watch_app/core/ui/placement_slide.dart';
import 'package:watch_app/core/ui/reveal_item.dart';
import 'package:visibility_detector/visibility_detector.dart'
    show VisibilityDetector;
import 'package:watch_app/core/mihon/mihon_image_provider.dart';

/// Project Fluidity Phase 1 regression tests (mocked/deterministic only —
/// no live providers, no network). Emulator timing is never asserted here;
/// frame statistics are tested as pure math over injected samples.
void main() {
  MediaItem item({
    String id = 'tt1',
    String? cover = 'https://img.example/poster.jpg',
    String? banner = 'https://img.example/banner.jpg',
    Map<String, String>? coverHeaders,
    String sourceId = 'some-source',
    String? landscapePoster,
  }) => MediaItem(
    id: id,
    title: 'Title $id',
    cover: cover,
    banner: banner,
    coverHeaders: coverHeaders,
    landscapePoster: landscapePoster,
    url: '',
    type: ProviderType.movie,
    sourceId: sourceId,
  );

  group('PerformancePrefs defaults (experiments stay opt-in)', () {
    test('both experiments default off', () {
      expect(PerformancePrefs.touchResamplingEnabled, isFalse);
      expect(PerformancePrefs.frameDiagnosticsEnabled, isFalse);
      expect(FrameDiagnostics.isRunning, isFalse);
    });
  });

  group('FrameTimingStats', () {
    test('percentiles and budgets', () {
      final s = FrameTimingStats();
      for (var i = 1; i <= 100; i++) {
        s.add(i.toDouble());
      }
      expect(s.count, 100);
      // Nearest-rank: rank = round(0.50 * 99) = 50 (0-based) -> sample 51.
      expect(s.p50, 51);
      expect(s.p95, 95);
      expect(s.p99, 99);
      // 60Hz budget 16.67ms: samples 17..100 are over.
      expect(s.overBudget(60), 84);
      // 120Hz budget 8.33ms: samples 9..100 are over.
      expect(s.overBudget(120), 92);
      expect(FrameTimingStats.budgetMs(120), closeTo(8.33, 0.01));
      expect(s.summary(), contains('p95=95.00ms'));
    });

    test('empty stats are zero, garbage samples ignored', () {
      final s = FrameTimingStats();
      s.add(double.nan);
      s.add(-1);
      expect(s.isEmpty, isTrue);
      expect(s.p95, 0);
      expect(s.summary(), 'no samples');
    });

    test('ring buffer caps memory', () {
      final s = FrameTimingStats(capacity: 3);
      s.add(1);
      s.add(2);
      s.add(3);
      s.add(4);
      expect(s.count, 3);
      expect(s.p50, 3);
    });
  });

  group('ArtworkResolution (prefetch == render)', () {
    test('portrait uses cover; wide (no override) uses banner', () {
      final it = item();
      final portrait = resolveArtworkForItem(
        it,
        landscapeMode: false,
        cellWidth: 116,
        devicePixelRatio: 3,
      );
      expect(portrait.url, it.cover);
      expect(portrait.wide, isFalse);

      final wide = resolveArtworkForItem(
        it,
        landscapeMode: true,
        cellWidth: 184,
        devicePixelRatio: 3,
      );
      expect(wide.url, it.banner);
      expect(wide.wide, isTrue);
      expect(wide.memCacheWidth, 552);
    });

    test('per-item wide override suppresses banner selection', () {
      final it = item();
      final r = resolveArtworkForItem(
        it,
        landscapeMode: true,
        wideOverride: false,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      expect(r.url, it.cover);
    });

    test('Stremio landscape art wins over banner/cover', () {
      final it = item(
        sourceId: 'stremio',
        landscapePoster: 'https://img.example/landscape.jpg',
      );
      final r = resolveArtworkForItem(
        it,
        landscapeMode: true,
        cellWidth: 184,
        devicePixelRatio: 2,
      );
      expect(r.isStremio, isTrue);
      expect(r.url, 'https://img.example/landscape.jpg');
    });

    test('native headers route only the original cover, markers stripped', () {
      final it = item(
        coverHeaders: {'x-ani-src': '42', 'Authorization': 'Bearer x'},
      );
      final portrait = resolveArtworkForItem(
        it,
        landscapeMode: false,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      expect(portrait.isNative, isTrue);
      expect(portrait.nativeSource?.kind, 'ani');
      expect(portrait.nativeSource?.id, 42);
      // Internal marker never travels as a network header.
      expect(portrait.networkHeaders, {'Authorization': 'Bearer x'});

      // Wide banner is NOT the original cover: no native routing, no headers.
      final wide = resolveArtworkForItem(
        it,
        landscapeMode: true,
        cellWidth: 184,
        devicePixelRatio: 2,
      );
      expect(wide.url, it.banner);
      expect(wide.isNative, isFalse);
      expect(wide.networkHeaders, isNull);
    });

    test('malformed native marker falls back to network, never throws', () {
      final it = item(coverHeaders: {'x-mihon-src': 'not-a-number'});
      final r = resolveArtworkForItem(
        it,
        landscapeMode: false,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      expect(r.isNative, isFalse);
      expect(r.networkHeaders, isNull);
    });

    test('cache keys: identical art dedups, different art never collides', () {
      final a = resolveArtworkForItem(
        item(),
        landscapeMode: false,
        surface: CustomPosterSurface.home,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      final b = resolveArtworkForItem(
        item(),
        landscapeMode: false,
        surface: CustomPosterSurface.home,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      expect(a.cacheKey, b.cacheKey);
      final wide = resolveArtworkForItem(
        item(),
        landscapeMode: true,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      expect(wide.cacheKey, isNot(a.cacheKey));
      final bigger = resolveArtworkForItem(
        item(),
        landscapeMode: false,
        cellWidth: 232,
        devicePixelRatio: 2,
      );
      expect(bigger.cacheKey, isNot(a.cacheKey));
    });

    test('customArtFailed keeps original art (fallback identity)', () {
      final it = item();
      final r = ArtworkResolution.resolve(
        imageUrl: it.cover,
        landscapeMode: false,
        logoItem: it,
        surface: CustomPosterSurface.home,
        customArtFailed: true,
        cellWidth: 116,
        devicePixelRatio: 2,
      );
      expect(r.customUrl, isNull);
      expect(r.url, it.cover);
      expect(r.originalUrl, it.cover);
    });

    test('providerFor matches resolution kind and decode width', () {
      final r = resolveArtworkForItem(
        item(coverHeaders: {'x-mihon-src': '7'}),
        landscapeMode: false,
        cellWidth: 100,
        devicePixelRatio: 3,
      );
      final provider = r.provider!;
      expect(provider, isA<ResizeImage>());
      expect((provider as ResizeImage).imageProvider, isA<MihonImage>());
      expect(r.memCacheWidth, 300);
    });
  });

  group('ArtworkPrefetchScheduler', () {
    test('bounded concurrency and priority order', () async {
      final sched = ArtworkPrefetchScheduler(maxConcurrent: 2);
      final gates = <String, Completer<void>>{};
      final started = <String>[];
      Future<void> gated(String key) {
        started.add(key);
        gates[key] = Completer<void>();
        return gates[key]!.future;
      }

      // Queue out of priority order while slots are busy.
      sched.schedule('first', 0, () => gated('first'));
      sched.schedule('second', 1, () => gated('second'));
      sched.schedule('far', 50, () => gated('far'));
      sched.schedule('near', 5, () => gated('near'));
      expect(started, ['first', 'second']);
      expect(sched.maxObservedConcurrency, 2);

      gates['first']!.complete();
      await Future<void>.delayed(Duration.zero);
      // The near job (priority 5) must start before the far one (50).
      expect(started, contains('near'));
      expect(started, isNot(contains('far')));

      gates['second']!.complete();
      gates['near']!.complete();
      await Future<void>.delayed(Duration.zero);
      gates['far']!.complete();
      await sched.whenIdle();
      expect(sched.completedCount, 4);
      expect(sched.maxObservedConcurrency, lessThanOrEqualTo(2));
    });

    test('duplicate keys dedup to a single load', () async {
      final sched = ArtworkPrefetchScheduler(maxConcurrent: 1);
      var loads = 0;
      final gate = Completer<void>();
      expect(
        sched.schedule('k', 0, () {
          loads++;
          return gate.future;
        }),
        isTrue,
      );
      expect(sched.schedule('k', 0, () async => loads++), isFalse);
      gate.complete();
      await sched.whenIdle();
      expect(loads, 1);
      expect(sched.dedupedCount, 1);
    });

    test('invalidate drops queued stale work, running work finishes', () async {
      final sched = ArtworkPrefetchScheduler(maxConcurrent: 1);
      final gate = Completer<void>();
      var staleLoads = 0;
      sched.schedule('running', 0, () => gate.future);
      sched.schedule('queued', 1, () async => staleLoads++);
      sched.invalidate();
      expect(sched.generation, greaterThan(0));
      expect(sched.droppedStaleCount, 1);
      gate.complete();
      await sched.whenIdle();
      expect(staleLoads, 0);

      // New generation schedules normally.
      var fresh = 0;
      sched.schedule('fresh', 0, () async => fresh++);
      await sched.whenIdle();
      expect(fresh, 1);
    });

    test('a throwing loader does not jam the queue', () async {
      final sched = ArtworkPrefetchScheduler(maxConcurrent: 1);
      sched.schedule('bad', 0, () async => throw StateError('boom'));
      var after = 0;
      sched.schedule('after', 1, () async => after++);
      await sched.whenIdle();
      expect(after, 1);
    });
  });

  group('Animation lifecycle', () {
    setUp(() async {
      await sl.reset();
      sl.registerSingleton<AppMode>(const AppMode(isTv: false));
      AnimationPrefs.listAnimations = true;
      AnimationPrefs.style = ListAnimStyle.rise;
    });

    tearDown(() async {
      await sl.reset();
    });

    testWidgets('PlacementSlide at zero offset renders bare child, no ticker '
        'wrapper', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: PlacementSlide(
            from: Offset.zero,
            duration: const Duration(milliseconds: 300),
            onDone: () {},
            child: const Text('card'),
          ),
        ),
      );
      expect(find.text('card'), findsOneWidget);
      // Scoped: MaterialApp ancestors own their own Transform/AnimatedBuilder.
      final slide = find.byType(PlacementSlide);
      expect(
        find.descendant(of: slide, matching: find.byType(Transform)),
        findsNothing,
      );
      expect(
        find.descendant(of: slide, matching: find.byType(AnimatedBuilder)),
        findsNothing,
      );
    });

    testWidgets('PlacementSlide glides, then unwraps and calls onDone', (
      t,
    ) async {
      var done = 0;
      await t.pumpWidget(
        MaterialApp(
          home: PlacementSlide(
            from: const Offset(120, 0),
            duration: const Duration(milliseconds: 300),
            onDone: () => done++,
            child: const Text('card'),
          ),
        ),
      );
      // Mid-glide: a live translate exists.
      await t.pump(const Duration(milliseconds: 100));
      final mid = t
          .widgetList<Transform>(find.byType(Transform))
          .map((w) => w.transform.getTranslation().x)
          .where((x) => x != 0);
      expect(mid, isNotEmpty);
      await t.pump(const Duration(milliseconds: 400));
      expect(done, 1);
      // Settled: wrapper gone, child intact (same element, no remount).
      expect(
        find.descendant(
          of: find.byType(PlacementSlide),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      expect(find.text('card'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('RevealItem drops its detector after completing', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: RevealItem(index: 0, child: const Text('leaf'))),
        ),
      );
      expect(find.text('leaf'), findsOneWidget);
      await t.pumpAndSettle();
      // Entrance finished: fully revealed cards carry no visibility
      // monitoring and no lingering opacity wrapper.
      expect(find.byType(VisibilityDetector), findsNothing);
      final opacities = t
          .widgetList<Opacity>(find.byType(Opacity))
          .map((o) => o.opacity);
      expect(opacities.every((o) => o == 1.0), isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('RevealItem with animations off renders child untouched', (
      t,
    ) async {
      AnimationPrefs.listAnimations = false;
      addTearDown(() => AnimationPrefs.listAnimations = true);
      await t.pumpWidget(
        MaterialApp(home: RevealItem(index: 3, child: const Text('plain'))),
      );
      expect(find.text('plain'), findsOneWidget);
      expect(find.byType(VisibilityDetector), findsNothing);
      expect(find.byType(Opacity), findsNothing);
    });
  });

  testWidgets('ContentRow still builds lazily and keeps see-all semantics', (
    t,
  ) async {
    await sl.reset();
    sl.registerSingleton<AppMode>(const AppMode(isTv: false));
    addTearDown(() async => sl.reset());
    var taps = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContentRow(
            title: 'Row',
            onSeeAll: () => taps++,
            itemCount: 50,
            itemBuilder: (context, i) => Text('item-$i'),
          ),
        ),
      ),
    );
    expect(find.text('item-0'), findsOneWidget);
    // Lazy window: the 50th item is not built upfront.
    expect(find.text('item-49'), findsNothing);
    final link = find.widgetWithText(TextButton, 'See All');
    await t.tap(link);
    expect(taps, 1);
    expect(t.takeException(), isNull);
  });
}

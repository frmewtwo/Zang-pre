import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive/hive.dart';
import 'package:watch_app/core/models/media_item.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/models/watch_status.dart';
import 'package:watch_app/core/playback/playback_prefs.dart';
import 'package:watch_app/core/poster_source/custom_poster_prefs.dart';
import 'package:watch_app/core/ui/list_status_badge.dart';
import 'package:watch_app/core/ui/poster_card.dart';
import 'package:watch_app/core/ui/tracker_badge.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  const cases = [
    (WatchStatus.planning, 'Planning', 0xFFC7E4FF, 0xFF0C2540),
    (WatchStatus.watching, 'Watching', 0xFFD9D2FF, 0xFF1E1348),
    (WatchStatus.completed, 'Completed', 0xFFCBECC4, 0xFF0F2E14),
    (WatchStatus.paused, 'Paused', 0xFFFDE3A7, 0xFF3B2505),
    (WatchStatus.dropped, 'Dropped', 0xFFFFD2D6, 0xFF410E16),
  ];
  for (final (status, label, fill, ink) in cases) {
    testWidgets('$label uses its pastel palette in both modes', (tester) async {
      for (final reading in [false, true]) {
        await tester.pumpWidget(
          _wrap(ListStatusBadge(status: status, reading: reading)),
        );

        final badge = find.byType(ListStatusBadge);
        final container = tester.widget<Container>(
          find.descendant(of: badge, matching: find.byType(Container)),
        );
        final text = tester.widget<Text>(
          find.descendant(of: badge, matching: find.byType(Text)),
        );
        expect(
          text.data,
          reading && status == WatchStatus.watching ? 'Reading' : label,
        );
        expect(text.style?.color, Color(ink));
        expect((container.decoration as BoxDecoration).color, Color(fill));
      }
    });
  }

  group('PosterCard status overlay', () {
    const statusBadge = ListStatusBadge(status: WatchStatus.watching);
    late Directory temp;
    late PlaybackPrefs prefs;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('list_status_badge');
      Hive.init(temp.path);
      await Hive.openBox(PlaybackPrefs.boxName);
      prefs = GetIt.I.registerSingleton(PlaybackPrefs());
      CustomPosterPrefs.resetMemoryForTest();
    });

    tearDown(() async {
      CustomPosterPrefs.resetMemoryForTest();
      await GetIt.I.reset();
      await Hive.close();
      await temp.delete(recursive: true);
    });

    testWidgets('visibility follows the default and the live preference', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const SizedBox(
            width: 110,
            height: 165,
            child: PosterCard(title: 'Title', statusBadge: statusBadge),
          ),
        ),
      );
      expect(prefs.posterStatusBadge, isTrue);
      expect(find.byType(ListStatusBadge), findsOneWidget);

      await tester.runAsync(() => prefs.setPosterStatusBadge(false));
      await tester.pump();
      expect(find.byType(ListStatusBadge), findsNothing);

      await tester.runAsync(() => prefs.setPosterStatusBadge(true));
      await tester.pump();
      expect(find.byType(ListStatusBadge), findsOneWidget);
    });

    testWidgets('custom artwork can hide the status badge', (tester) async {
      const item = MediaItem(
        id: 'tt0137523',
        imdbId: 'tt0137523',
        title: 'Test title',
        url: 'test:item',
        type: ProviderType.movie,
        sourceId: 'test',
      );
      await CustomPosterPrefs.setPattern('https://example.com/{imdb_id}.jpg');
      await tester.pumpWidget(
        _wrap(
          const SizedBox(
            width: 180,
            height: 270,
            child: PosterCard(
              title: 'Test title',
              logoItem: item,
              surface: CustomPosterSurface.library,
              statusBadge: statusBadge,
            ),
          ),
        ),
      );
      expect(find.byType(ListStatusBadge), findsNothing);

      await CustomPosterPrefs.setHideLabelsOnCustom(false);
      await tester.pump();
      expect(find.byType(ListStatusBadge), findsOneWidget);
    });

    for (final (width, height, wide) in [
      (110.0, 165.0, false),
      (180.0, 101.25, true),
    ]) {
      testWidgets('corner badges fit at ${width.toInt()} px', (tester) async {
        await tester.runAsync(() async {
          await prefs.setPosterTitlePlacement(PosterTitlePlacement.inside);
          await prefs.setPosterProgressBadge(true);
        });
        await tester.pumpWidget(
          _wrap(
            SizedBox(
              width: width,
              height: height,
              child: PosterCard(
                title: 'Title',
                cellWidth: width,
                wideOverride: wide,
                topLeftBadge: '12/13',
                topRightBadge: const PrivateTrackerBadge(),
                statusBadge: const ListStatusBadge(
                  status: WatchStatus.completed,
                ),
                progressBadge: 'EP 1',
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        final status = tester.getRect(find.byType(ListStatusBadge));
        final source = tester.getRect(find.byType(PrivateTrackerBadge));
        final art = tester.getRect(find.byType(ClipRSuperellipse));
        expect(source.top, art.top + 6);
        expect(source.right, art.right - 6);
        expect(source.left - status.right, closeTo(4, 0.01));
        expect(status.left, greaterThanOrEqualTo(art.left + 6));
        for (final label in ['12/13', 'EP 1', 'Title']) {
          expect(status.overlaps(tester.getRect(find.text(label))), isFalse);
        }
      });
    }
  });
}

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:watch_app/core/cache/app_image_cache.dart';
import 'package:watch_app/core/di/injector.dart';
import 'package:watch_app/core/models/media_item.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/playback/playback_prefs.dart';
import 'package:watch_app/core/poster_source/custom_poster_prefs.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/ui/continue_card.dart';
import 'package:watch_app/core/ui/poster_card.dart';

class _ReadyImage extends ImageStreamCompleter {
  _ReadyImage(ui.Image image) {
    setImage(ImageInfo(image: image.clone()));
  }
}

MediaItem _item() => MediaItem(
  id: 'tt0137523',
  title: 'Test Title',
  cover: 'https://example.com/original.jpg',
  url: 'test:item',
  type: ProviderType.movie,
  sourceId: 'test',
  imdbId: 'tt0137523',
);

Widget _card({required bool showQuality}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 180,
      height: 270,
      child: PosterCard(
        title: 'Test Title',
        imageUrl: _item().cover,
        logoItem: _item(),
        surface: CustomPosterSurface.home,
        cellWidth: 180,
        qualityBadge: showQuality ? 'HD' : null,
        tags: showQuality ? const ['SUB'] : const [],
      ),
    ),
  ),
);

void main() {
  setUp(() {
    CustomPosterPrefs.resetMemoryForTest();
  });

  testWidgets('custom poster hides overlay labels by default', (tester) async {
    CustomPosterPrefs.setPattern('https://example.com/{imdb_id}.jpg');
    await tester.pumpWidget(_card(showQuality: true));
    await tester.pump();

    expect(find.text('HD'), findsNothing);
    expect(find.text('SUB'), findsNothing);
  });

  testWidgets('labels return when the option is turned off', (tester) async {
    CustomPosterPrefs.setPattern('https://example.com/{imdb_id}.jpg');
    CustomPosterPrefs.setHideLabelsOnCustom(false);
    await tester.pumpWidget(_card(showQuality: true));
    await tester.pump();

    expect(find.text('HD'), findsOneWidget);
    expect(find.text('SUB'), findsOneWidget);
  });

  testWidgets('labels stay visible without a custom poster', (tester) async {
    await tester.pumpWidget(_card(showQuality: true));
    await tester.pump();

    expect(find.text('HD'), findsOneWidget);
    expect(find.text('SUB'), findsOneWidget);
  });

  testWidgets('tinted artwork keeps one resized display image on rebuilds', (
    tester,
  ) async {
    const url = 'https://example.com/ready-artwork.jpg';
    const headers = {'X-Artwork-Test': 'poster'};
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(ContinueCard.clearPaletteCache);
    final cache = PaintingBinding.instance.imageCache;
    final provider = CachedNetworkImageProvider(
      url,
      cacheManager: AppImageCache.manager,
      headers: headers,
    );
    final artworkKey = await ResizeImage(
      provider,
      width: 180,
    ).obtainKey(ImageConfiguration.empty);
    final paletteKey = await ResizeImage(
      provider,
      width: 96,
      height: 96,
      policy: ResizeImagePolicy.fit,
    ).obtainKey(ImageConfiguration.empty);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.red, BlendMode.src);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(8, 8);
    picture.dispose();
    addTearDown(image.dispose);
    addTearDown(() {
      cache.evict(artworkKey);
      cache.evict(paletteKey);
    });
    cache.putIfAbsent(artworkKey, () => _ReadyImage(image));
    late Completer<ImageInfo> paletteFrame;
    late Future<Color?> palette;
    await tester.runAsync(() async {
      paletteFrame = Completer<ImageInfo>();
      cache.putIfAbsent(
        paletteKey,
        () => OneFrameImageStreamCompleter(paletteFrame.future),
      );
      palette = PosterPaletteCache.load(url, headers);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 180,
            height: 270,
            child: PosterCard(
              title: 'Tinted artwork',
              imageUrl: url,
              headers: headers,
              cellWidth: 180,
              qualityBadge: 'HD',
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    final card = find.byType(PosterCard);
    final artwork = find.descendant(of: card, matching: find.byType(Image));
    final raw = find.descendant(of: card, matching: find.byType(RawImage));
    final placeholder = find.descendant(
      of: card,
      matching: find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == AppColors.surface2,
      ),
    );
    expect(artwork, findsOneWidget);
    final displayImage = tester.widget<Image>(artwork);
    expect(displayImage.image, isA<ResizeImage>());
    expect(
      await displayImage.image.obtainKey(ImageConfiguration.empty),
      artworkKey,
    );
    expect(displayImage.gaplessPlayback, isTrue);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(cache.statusForKey(provider).untracked, isTrue);

    void expectReadyArtwork() {
      expect(tester.widget<RawImage>(raw).image, isNotNull);
      expect(placeholder, findsNothing);
    }

    Color scrimColor() {
      final scrim = find.descendant(
        of: card,
        matching: find.byWidgetPredicate((widget) {
          return widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).gradient is LinearGradient;
        }),
      );
      final decoration =
          tester.widget<DecoratedBox>(scrim).decoration as BoxDecoration;
      return (decoration.gradient! as LinearGradient).colors.first;
    }

    expectReadyArtwork();
    final initialScrim = scrimColor();
    final gesture = await tester.startGesture(tester.getCenter(artwork));
    await tester.pump(const Duration(milliseconds: 120));
    expectReadyArtwork();
    await gesture.up();
    await tester.pump();
    expectReadyArtwork();

    final color = await tester.runAsync(() async {
      paletteFrame.complete(ImageInfo(image: image.clone()));
      return palette;
    });
    expect(color, isNotNull);
    await tester.pump();
    await tester.pump();
    expect(scrimColor(), isNot(initialScrim));
    expectReadyArtwork();
  });

  testWidgets('adaptive Stremio banner renders only the inside logo', (
    tester,
  ) async {
    late Directory temp;
    addTearDown(() async {
      await sl.unregister<PlaybackPrefs>();
      await Hive.close();
      await temp.delete(recursive: true);
    });
    final prefs = PlaybackPrefs();
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('poster_card_labels');
      Hive.init(temp.path);
      await PlaybackPrefs.init();
      sl.registerSingleton<PlaybackPrefs>(prefs);
      await prefs.setPosterCardLayout(PosterCardLayout.wide);
      await prefs.setPosterTitlePlacement(PosterTitlePlacement.adaptive);
    });
    const item = MediaItem(
      id: 'stremio-banner',
      title: 'Addon title',
      url: 'test:stremio',
      type: ProviderType.movie,
      sourceId: 'stremio',
      banner: 'https://example.com/banner.jpg',
      titleLogo: 'https://example.com/logo.png',
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 184,
            height: 160,
            child: PosterCard(
              title: 'Addon title',
              logoItem: item,
              cellWidth: 184,
              wideOverride: true,
            ),
          ),
        ),
      ),
    );

    final title = find.byType(PosterCardTitle);
    expect(title, findsOneWidget);
    expect(tester.widget<PosterCardTitle>(title).inside, isTrue);
    expect(tester.widget<PosterCardTitle>(title).addonOverlay, isTrue);
    expect(
      tester
          .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .imageUrl,
      item.titleLogo,
    );
  });
}

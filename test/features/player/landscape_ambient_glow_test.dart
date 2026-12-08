import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/features/player/landscape_ambient_glow.dart';
import 'package:watch_app/features/player/watch_page_info.dart';

void main() {
  final samplePng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  group('shouldShowLandscapeAmbient', () {
    bool eval({
      bool ambientEnabled = true,
      bool isTv = false,
      bool isWatchPage = false,
      bool portraitMode = false,
      bool isLandscape = true,
      bool inPip = false,
      bool docked = false,
      bool appResumed = true,
      BoxFit fit = BoxFit.contain,
    }) => shouldShowLandscapeAmbient(
      ambientEnabled: ambientEnabled,
      isTv: isTv,
      isWatchPage: isWatchPage,
      portraitMode: portraitMode,
      isLandscape: isLandscape,
      inPip: inPip,
      docked: docked,
      appResumed: appResumed,
      fit: fit,
    );

    test('returns true only when landscape fullscreen contain ambient is active', () {
      expect(eval(), isTrue);
      expect(eval(ambientEnabled: false), isFalse);
      expect(eval(isTv: true), isFalse);
      expect(eval(isWatchPage: true), isFalse);
      expect(eval(portraitMode: true), isFalse);
      expect(eval(isLandscape: false), isFalse);
      expect(eval(inPip: true), isFalse);
      expect(eval(docked: true), isFalse);
      expect(eval(appResumed: false), isFalse);
      expect(eval(fit: BoxFit.cover), isFalse);
      expect(eval(fit: BoxFit.fill), isFalse);
    });
  });

  group('LandscapeAmbientGlow widget', () {
    testWidgets('renders full-bleed multi-zone glow on live frame and hides when deactivated', (
      tester,
    ) async {
      final frames = StreamController<Uint8List?>.broadcast();
      var active = true;
      late StateSetter hostSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              hostSetState = setState;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: LandscapeAmbientGlow(
                      active: active,
                      frameStream: frames.stream,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );

      // Hidden before the first frame arrives.
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsNothing);

      frames.add(samplePng);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      final glowFinder = find.byKey(const ValueKey('landscape-ambient-glow'));
      expect(glowFinder, findsOneWidget);
      for (final edgeKey in const [
        'landscape-ambient-left',
        'landscape-ambient-right',
        'landscape-ambient-top',
        'landscape-ambient-bottom',
      ]) {
        final box = tester.widget<DecoratedBox>(find.byKey(ValueKey(edgeKey)));
        final gradient = (box.decoration as BoxDecoration).gradient! as RadialGradient;
        expect(gradient.colors.first.a, closeTo(0.63, 0.02));
        expect(gradient.colors.last, Colors.transparent);
      }

      final wash = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('landscape-ambient-base-wash')),
      );
      final linear = (wash.decoration as BoxDecoration).gradient! as LinearGradient;
      expect(linear.colors.first.a, closeTo(0.15, 0.02));

      final switcher = tester.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher));
      expect(switcher.duration, const Duration(milliseconds: 1000));

      // Toggling active off (ambientPlayer=false / cover / PiP / background) hides immediately.
      hostSetState(() => active = false);
      await tester.pump();
      expect(glowFinder, findsNothing);
      expect(frames.hasListener, isFalse);

      // Toggling active back on restores glow and re-subscribes.
      hostSetState(() => active = true);
      await tester.pump();
      expect(glowFinder, findsOneWidget);
      expect(frames.hasListener, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(frames.hasListener, isFalse);
      await frames.close();
    });

    testWidgets('paints distinct edge-matched left/right/top/bottom colors', (
      tester,
    ) async {
      final frames = StreamController<Uint8List?>.broadcast();
      AmbientEdgeColors? reported;
      const expectedEdges = (
        left: Color(0xFFFF3333),
        right: Color(0xFF3333FF),
        top: Color(0xFF33FF33),
        bottom: Color(0xFFFFFF33),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: LandscapeAmbientGlow(
                  active: true,
                  frameStream: frames.stream,
                  decodeColors: (_) async => expectedEdges,
                  onColorsChanged: (c) => reported = c,
                ),
              ),
            ],
          ),
        ),
      );

      frames.add(Uint8List.fromList([1, 2, 3, 4]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(reported, expectedEdges);

      Color edgeBaseColor(String key) {
        final box = tester.widget<DecoratedBox>(find.byKey(ValueKey(key)));
        final g = (box.decoration as BoxDecoration).gradient! as RadialGradient;
        return g.colors.first.withValues(alpha: 1.0);
      }

      expect(edgeBaseColor('landscape-ambient-left'), expectedEdges.left);
      expect(edgeBaseColor('landscape-ambient-right'), expectedEdges.right);
      expect(edgeBaseColor('landscape-ambient-top'), expectedEdges.top);
      expect(edgeBaseColor('landscape-ambient-bottom'), expectedEdges.bottom);

      await tester.pumpWidget(const SizedBox.shrink());
      await frames.close();
    });

    testWidgets('responds to portrait <-> landscape rotation and fit mode changes', (
      tester,
    ) async {
      final frames = StreamController<Uint8List?>.broadcast();
      var ambientEnabled = true;
      var fit = BoxFit.contain;
      late StateSetter hostSetState;

      Widget buildHarness(Size size) {
        return MediaQuery(
          data: MediaQueryData(size: size),
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                hostSetState = setState;
                final isLandscape =
                    MediaQuery.orientationOf(context) == Orientation.landscape;
                final active = shouldShowLandscapeAmbient(
                  ambientEnabled: ambientEnabled,
                  isTv: false,
                  isWatchPage: !isLandscape,
                  portraitMode: !isLandscape,
                  isLandscape: isLandscape,
                  inPip: false,
                  docked: false,
                  appResumed: true,
                  fit: fit,
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: LandscapeAmbientGlow(
                        active: active,
                        frameStream: frames.stream,
                        initialColors: const (
                          left: Color(0xFFCC4422),
                          right: Color(0xFF2244CC),
                          top: Color(0xFFCC4422),
                          bottom: Color(0xFF702512),
                        ),
                      ),
                    ),
                    ColoredBox(
                      key: const ValueKey('video-fill'),
                      color: active ? Colors.transparent : Colors.black,
                    ),
                  ],
                );
              },
            ),
          ),
        );
      }

      // Start in portrait -> landscape ambient is inactive and video fill is black.
      await tester.pumpWidget(buildHarness(const Size(400, 800)));
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsNothing);
      expect(
        tester.widget<ColoredBox>(find.byKey(const ValueKey('video-fill'))).color,
        Colors.black,
      );

      // Rotate to landscape -> landscape ambient activates and video fill becomes transparent.
      await tester.pumpWidget(buildHarness(const Size(800, 400)));
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsOneWidget);
      expect(
        tester.widget<ColoredBox>(find.byKey(const ValueKey('video-fill'))).color,
        Colors.transparent,
      );

      // Switch fit to cover -> landscape ambient hides and video fill reverts to black.
      hostSetState(() => fit = BoxFit.cover);
      await tester.pump();
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsNothing);
      expect(
        tester.widget<ColoredBox>(find.byKey(const ValueKey('video-fill'))).color,
        Colors.black,
      );

      // Back to contain -> landscape ambient restores; toggling ambient off hides again.
      hostSetState(() => fit = BoxFit.contain);
      await tester.pump();
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsOneWidget);

      hostSetState(() => ambientEnabled = false);
      await tester.pump();
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsNothing);
      expect(
        tester.widget<ColoredBox>(find.byKey(const ValueKey('video-fill'))).color,
        Colors.black,
      );

      // Rotate back to portrait and dispose.
      await tester.pumpWidget(buildHarness(const Size(400, 800)));
      expect(find.byKey(const ValueKey('landscape-ambient-glow')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(frames.hasListener, isFalse);
      await frames.close();
    });
  });
}

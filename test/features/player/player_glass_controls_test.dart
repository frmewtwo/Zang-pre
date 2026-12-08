import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/playback/playback_prefs.dart';
import 'package:watch_app/features/player/player_glass_controls.dart';

void main() {
  const pill = Key('pill');
  const transport = Key('transport');

  Future<void> showHud(
    WidgetTester tester,
    PlayerGlassStyle style, {
    bool visible = true,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: PlayerGlassControls(
        style: style,
        visible: visible,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayerGlassControls.surface(
                child: const SizedBox(key: pill, width: 180, height: 48),
              ),
              PlayerGlassControls.surface(
                circle: true,
                child: const SizedBox.square(key: transport, dimension: 58),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('Off keeps the original controls and fade without glass', (
    tester,
  ) async {
    await showHud(tester, PlayerGlassStyle.off);
    expect(find.byKey(pill), findsOneWidget);
    expect(find.byKey(transport), findsOneWidget);
    expect(find.byType(AnimatedOpacity), findsOneWidget);
    expect(find.byType(DecoratedBox), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Lite renders glass surfaces without backdrop filters', (
    tester,
  ) async {
    await showHud(tester, PlayerGlassStyle.lite);
    expect(find.byType(DecoratedBox), findsNWidgets(2));
    expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);
    expect(find.byType(AnimatedOpacity), findsNothing);
  });

  testWidgets('Live Blur removes its filters as soon as the HUD hides', (
    tester,
  ) async {
    await showHud(tester, PlayerGlassStyle.liveBlur);
    expect(find.byType(BackdropFilter), findsNWidgets(2));

    await showHud(tester, PlayerGlassStyle.liveBlur, visible: false);
    expect(find.byKey(pill), findsNothing);
    expect(find.byType(BackdropFilter, skipOffstage: false), findsNothing);

    await showHud(tester, PlayerGlassStyle.liveBlur);
    expect(find.byType(BackdropFilter), findsNWidgets(2));
  });
}

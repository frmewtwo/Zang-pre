import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:watch_app/core/app_mode.dart';
import 'package:watch_app/core/di/injector.dart';
import 'package:watch_app/core/playback/playback_prefs.dart';
import 'package:watch_app/core/ui/floating_glass_header.dart';
import 'package:watch_app/core/ui/glass_prefs.dart';
import 'package:watch_app/core/ui/settings_widgets.dart';
import 'package:watch_app/features/player/player_screen.dart';
import 'package:watch_app/features/settings/settings_controls.dart';
import 'package:watch_app/l10n/app_localizations.dart';

void main() {
  testWidgets('glass preference only changes standalone settings buttons', (
    tester,
  ) async {
    final previous = GlassPrefs.glass;
    addTearDown(() => GlassPrefs.glass = previous);
    GlassPrefs.glass = false;
    const cardKey = ValueKey('opaque settings card');
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                FloatingGlassCircleButton(
                  opaqueFallback: true,
                  icon: Icons.close,
                  size: 48,
                  onPressed: () {},
                ),
                const SettingsCard(key: cardKey, children: [Text('Tracks')]),
              ],
            ),
          ),
        ),
      );
      final card = find.byKey(cardKey);
      final surface = find.descendant(
        of: card,
        matching: find.byType(Material),
      );
      expect(tester.widget<Material>(surface).color!.a, 1);
      expect(find.byType(GlassButton), findsNothing);
      GlassPrefs.glass = true;
      GlassPrefs.revision.value++;
      await tester.pump();
      expect(find.byType(GlassButton), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.byType(GlassButton)),
        findsNothing,
      );
      expect(tester.widget<Material>(surface).color!.a, 1);
      GlassPrefs.glass = false;
      GlassPrefs.revision.value++;
      await tester.pump();
      expect(find.byType(GlassButton), findsNothing);
    }
  });

  testWidgets('subtitle editor stays scrollable on small screens', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('subtitle_editor');
    await tester.runAsync(() async {
      Hive.init(dir.path);
      await PlaybackPrefs.init();
      sl.registerSingleton(PlaybackPrefs());
      sl.registerSingleton(const AppMode(isTv: false));
      await sl<PlaybackPrefs>().setSubtitleScale(1.5);
    });
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathChannel, (_) async => dir.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathChannel, null);
      await sl.reset();
      await Hive.close();
      dir.deleteSync(recursive: true);
    });
    final reset = find.byIcon(Icons.restart_alt_rounded);
    final resetApplied = Completer<void>();
    for (final size in [const Size(300, 520), const Size(320, 240)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SettingsPresentation(
              child: SettingsControls(
                child: SubtitleStyleEditor(
                  key: ValueKey(size),
                  controller: null,
                  onInteract: () {
                    if (!resetApplied.isCompleted) resetApplied.complete();
                  },
                  inPlayerPanel: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scrollable = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scrollable).position;
      if (size.width > size.height) expect(position.pixels, greaterThan(0));
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('The quick brown fox'), findsOneWidget);
      expect(find.byType(SettingsSlider), findsWidgets);
      await tester.scrollUntilVisible(
        reset,
        220,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(reset.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.runAsync(() async {
      await tester.tap(reset);
      await resetApplied.future.timeout(const Duration(seconds: 5));
    });
    await tester.pump();
    expect(sl<PlaybackPrefs>().subtitleScale, 1);
    await tester.binding.setSurfaceSize(null);
  });
}

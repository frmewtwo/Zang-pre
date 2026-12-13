import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
    final prefs = _SubtitleStylePrefs();
    sl.registerSingleton<PlaybackPrefs>(prefs);
    sl.registerSingleton(const AppMode(isTv: false));
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathChannel, (_) async => dir.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(pathChannel, null);
      await sl.reset();
      dir.deleteSync(recursive: true);
    });
    final reset = find.byIcon(Icons.restart_alt_rounded);
    for (final size in [const Size(300, 520), const Size(320, 240)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(size),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SettingsPresentation(
              child: SettingsControls(
                child: SubtitleStyleEditor(
                  key: ValueKey(size),
                  controller: null,
                  onInteract: () {},
                  inPlayerPanel: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scrollable = find.byType(Scrollable).first;
      expect(find.text('The quick brown fox'), findsOneWidget);
      expect(find.byType(SettingsSlider), findsWidgets);
      await tester.scrollUntilVisible(reset, 220, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(reset.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(prefs.subtitleScale, 1);
    expect(prefs.subtitlePosition, 95);
    expect(prefs.subtitleFont, '');
    expect(prefs.subtitleTextOpacity, 1);
    expect(prefs.subtitleBgOpacity, 0);
    expect(prefs.subtitleOutlineWidth, 2);
    expect(prefs.subtitleOutlineType, 'soft');
    expect(prefs.subtitleColorHex, '#FFFFFFFF');
    expect(prefs.subtitleOutlineColorHex, '#000000FF');
    await tester.binding.setSurfaceSize(null);
  });
}

class _SubtitleStylePrefs extends PlaybackPrefs {
  @override
  String subtitleFont = 'Inter';
  @override
  String subtitleColorHex = '#FFFF00FF';
  @override
  double subtitleScale = 1.5;
  @override
  int subtitlePosition = 60;
  @override
  double subtitleTextOpacity = .6;
  @override
  double subtitleBgOpacity = .3;
  @override
  double subtitleOutlineWidth = 4;
  @override
  String subtitleOutlineType = 'bold';
  @override
  String subtitleOutlineColorHex = '#FFFFFFFF';

  @override
  bool get styledSubtitles => false;

  @override
  Map<String, String> get customSubtitleFonts => const {};

  @override
  Future<void> setSubtitleFont(String value) async {
    subtitleFont = value;
  }

  @override
  Future<void> setSubtitleColorHex(String value) async {
    subtitleColorHex = value;
  }

  @override
  Future<void> setSubtitleScale(double value) async {
    subtitleScale = value;
  }

  @override
  Future<void> setSubtitlePosition(int value) async {
    subtitlePosition = value;
  }

  @override
  Future<void> setSubtitleTextOpacity(double value) async {
    subtitleTextOpacity = value;
  }

  @override
  Future<void> setSubtitleBgOpacity(double value) async {
    subtitleBgOpacity = value;
  }

  @override
  Future<void> setSubtitleOutlineWidth(double value) async {
    subtitleOutlineWidth = value;
  }

  @override
  Future<void> setSubtitleOutlineType(String value) async {
    subtitleOutlineType = value;
  }

  @override
  Future<void> setSubtitleOutlineColorHex(String value) async {
    subtitleOutlineColorHex = value;
  }
}

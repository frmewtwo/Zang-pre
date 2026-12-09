import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/ui/settings_search_target.dart';
import 'package:watch_app/core/ui/settings_widgets.dart';
import 'package:watch_app/features/settings/settings_controls.dart';
import 'package:watch_app/features/settings/settings_scaffold.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('mobile controls maintain contrast in ${brightness.name}', (
      tester,
    ) async {
      final surface = brightness == Brightness.dark
          ? Colors.black
          : Colors.white;
      final theme = ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blueGrey,
          brightness: brightness,
          surface: surface,
        ),
      );
      final oldAccent = AppColors.accent;
      AppColors.accent = surface;
      addTearDown(() => AppColors.accent = oldAccent);
      late Color activeTrack;

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: SettingsScaffold(
            title: 'Settings',
            body: SettingsSearchList(
              children: [
                Builder(
                  builder: (context) {
                    activeTrack = SliderTheme.of(context).activeTrackColor!;
                    return const SettingsTile(
                      title: 'Cache',
                      subtitle: 'Using device storage',
                      icon: Icons.storage,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final values = [
        surface.computeLuminance(),
        activeTrack.computeLuminance(),
      ]..sort();
      expect(
        (values.last + .05) / (values.first + .05),
        greaterThanOrEqualTo(4.5),
      );
      expect(AppColors.accent, surface);
    });
  }

  testWidgets('a precision step updates the control and commits exactly once', (
    tester,
  ) async {
    final changes = <double>[];
    final commits = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScaffold(
          title: 'Settings',
          body: SettingsSearchList(
            children: [
              SettingsSlider(
                title: 'Buffer length',
                value: 15,
                min: 5,
                max: 30,
                divisions: 5,
                step: 5,
                format: (seconds) => '${seconds.toInt()} s',
                onChanged: changes.add,
                onChangeEnd: commits.add,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.add_rounded));
    expect(changes, [20]);
    expect(commits, [20]);
  });
}

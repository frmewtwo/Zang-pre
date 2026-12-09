import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/ui/settings_widgets.dart';
import 'package:watch_app/features/settings/settings_search_bar.dart';
import 'package:watch_app/l10n/app_localizations.dart';

void main() {
  testWidgets(
    'SettingsSectionLabel renders 3.5x16 dynamic accent pill and w600 title',
    (tester) async {
      final oldAccent = AppColors.accent;
      const customAccent = Color(0xFF38BDF8);
      AppColors.accent = customAccent;
      addTearDown(() => AppColors.accent = oldAccent);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            scaffoldBackgroundColor: Colors.black,
          ),
          home: const Scaffold(
            body: SettingsPresentation(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsSectionLabel('Account & connectivity', first: true),
                  SettingsSectionLabel('Content & media'),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Account & connectivity'), findsOneWidget);
      expect(find.text('ACCOUNT & CONNECTIVITY'), findsNothing);

      final pills = tester
          .widgetList<Container>(find.byType(Container))
          .where((container) {
            final deco = container.decoration;
            return deco is BoxDecoration &&
                deco.borderRadius == BorderRadius.circular(999);
          })
          .toList();
      expect(pills, hasLength(2));
      for (final pill in pills) {
        final box = pill.decoration! as BoxDecoration;
        expect(box.color, customAccent);
        expect(tester.getSize(find.byWidget(pill)), const Size(3.5, 16));
      }

      final title = tester.widget<Text>(find.text('Account & connectivity'));
      expect(title.style?.fontWeight, FontWeight.w600);
      expect(title.style?.fontSize, 14.5);
    },
  );

  testWidgets(
    'SettingsCard separates on Pure Black AMOLED, Light theme, and indents '
    '7% row dividers',
    (tester) async {
      final oldAccent = AppColors.accent;
      AppColors.accent = const Color(0xFF38BDF8);
      addTearDown(() => AppColors.accent = oldAccent);

      Future<void> pumpCard(ThemeData theme) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SettingsPresentation(
                child: SettingsCard(
                  children: [
                    SettingsTile(
                      icon: Icons.person_rounded,
                      title: 'Profiles',
                      subtitle: 'Home',
                      onTap: () {},
                    ),
                    SettingsTile(
                      icon: Icons.tune_rounded,
                      iconAccent: true,
                      title: 'Sources',
                      subtitle: '0 enabled',
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      final amoledTheme = ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
      );
      await pumpCard(amoledTheme);

      final amoledMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SettingsCard),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(amoledMaterial.color, const Color(0xFF131319));
      final shape = amoledMaterial.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(22));
      expect(
        shape.side.color,
        amoledTheme.colorScheme.onSurface.withValues(alpha: 0.07),
      );

      final dividerFinder = find.descendant(
        of: find.byType(SettingsCard),
        matching: find.byType(Divider),
      );
      expect(dividerFinder, findsOneWidget);
      final divider = tester.widget<Divider>(dividerFinder);
      expect(divider.height, 1);
      expect(divider.thickness, 1);
      expect(
        divider.color,
        amoledTheme.colorScheme.onSurface.withValues(alpha: 0.07),
      );
      final dividerPadding = tester.widget<Padding>(
        find.ancestor(of: dividerFinder, matching: find.byType(Padding)).first,
      );
      expect(
        dividerPadding.padding,
        const EdgeInsetsDirectional.only(start: 70, end: 16),
      );

      await pumpCard(ThemeData.light());
      final lightMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SettingsCard),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(lightMaterial.color, isNot(const Color(0xFF131319)));
    },
  );

  testWidgets('SettingsTile uses uniform 40x40 squircle icon badges', (
    tester,
  ) async {
    final oldAccent = AppColors.accent;
    const customAccent = Color(0xFF22C55E);
    AppColors.accent = customAccent;
    addTearDown(() => AppColors.accent = oldAccent);

    final theme = ThemeData.dark().copyWith(
      scaffoldBackgroundColor: Colors.black,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SettingsPresentation(
            child: SettingsCard(
              children: [
                SettingsTile(
                  icon: Icons.history_rounded,
                  title: 'History',
                  onTap: () {},
                ),
                SettingsTile(
                  icon: Icons.dns_rounded,
                  iconAccent: true,
                  title: 'Sources',
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final badges = tester
        .widgetList<Container>(find.byType(Container))
        .where((container) {
          final deco = container.decoration;
          return deco is BoxDecoration &&
              deco.borderRadius == BorderRadius.circular(12);
        })
        .toList();
    expect(badges, hasLength(2));
    for (final badge in badges) {
      expect(tester.getSize(find.byWidget(badge)), const Size(40, 40));
    }
    final neutralBox = badges[0].decoration! as BoxDecoration;
    final accentedBox = badges[1].decoration! as BoxDecoration;
    expect(
      neutralBox.color,
      theme.colorScheme.onSurface.withValues(alpha: 0.08),
    );
    expect(accentedBox.color, customAccent.withValues(alpha: 0.15));
  });

  testWidgets(
    'SettingsSearchBar applies bounded sigma 20 Liquid Glass blur and '
    'collapses smoothly on scroll',
    (tester) async {
      final oldAccent = AppColors.accent;
      const customAccent = Color(0xFF38BDF8);
      AppColors.accent = customAccent;
      addTearDown(() => AppColors.accent = oldAccent);

      final controller = TextEditingController();
      final focusNode = FocusNode();
      final scroll = SettingsSearchScroll();
      addTearDown(() {
        controller.dispose();
        focusNode.dispose();
        scroll.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark().copyWith(
            scaffoldBackgroundColor: Colors.black,
          ),
          home: Scaffold(
            body: SettingsPresentation(
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  scroll.update(notification);
                  return false;
                },
                child: Stack(
                  children: [
                    ListView.builder(
                      itemCount: 30,
                      itemBuilder: (context, index) =>
                          ListTile(title: Text('Row $index')),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SettingsSearchBar(
                        controller: controller,
                        focusNode: focusNode,
                        scroll: scroll,
                        onChanged: (_) {},
                        onClear: controller.clear,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final backdrop = tester.widget<BackdropFilter>(
        find.byType(BackdropFilter),
      );
      expect(
        backdrop.filter,
        ImageFilter.blur(sigmaX: 20, sigmaY: 20, tileMode: TileMode.clamp),
      );
      expect(
        find.ancestor(
          of: find.byType(BackdropFilter),
          matching: find.byType(ClipRRect),
        ),
        findsOneWidget,
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.search_rounded));
      expect(icon.color, customAccent);
      expect(find.byType(TextField), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -240));
      await tester.pumpAndSettle();

      expect(scroll.collapsed, isTrue);
      expect(find.byType(TextField), findsNothing);
      final compactClip = find.ancestor(
        of: find.byType(BackdropFilter),
        matching: find.byType(ClipRRect),
      );
      expect(tester.getSize(compactClip), const Size(54, 54));

      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      expect(scroll.collapsed, isFalse);
      expect(find.byType(TextField), findsOneWidget);
    },
  );
}

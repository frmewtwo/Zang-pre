import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../core/app_mode.dart';
import '../../core/di/injector.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/animation_prefs.dart';
import '../../core/ui/settings_widgets.dart';
import '../../core/ui/settings_search_target.dart';
import 'settings_controls.dart';

bool get useMobileSettings =>
    !sl.isRegistered<AppMode>() || !sl<AppMode>().isTv;

bool settingsAnimationsEnabled(BuildContext context) =>
    AnimationPrefs.listAnimations && !MediaQuery.disableAnimationsOf(context);

/// The mobile header shares the scroll position of the body, including
/// reorderable lists. TV callers keep their original scaffold.
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.showBack = true,
    this.onBack,
    this.backgroundColor,
    this.bottom,
    this.onScroll,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback? onBack;
  final Color? backgroundColor;
  final Widget? bottom;
  final NotificationListenerCallback<ScrollNotification>? onScroll;

  @override
  Widget build(BuildContext context) {
    if (!useMobileSettings) {
      return Scaffold(
        backgroundColor: backgroundColor,
        appBar: settingsAppBar(
          title,
          actions: actions,
          showBack: showBack,
          onBack: onBack,
        ),
        body: body,
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final headerTheme = theme.copyWith(
      textTheme: theme.textTheme.copyWith(
        headlineMedium: AppText.largeTitle.copyWith(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          color: scheme.onSurface,
        ),
        titleLarge: AppText.title.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
      ),
    );
    final header = Theme(
      data: headerTheme,
      child: SliverAppBar.large(
        automaticallyImplyLeading: showBack && onBack == null,
        leading: showBack && onBack != null
            ? BackButton(onPressed: onBack)
            : null,
        pinned: true,
        expandedHeight: 116,
        scrolledUnderElevation: 0,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        actions: actions,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );

    return SettingsPresentation(
      child: SettingsControls(
        child: Scaffold(
          backgroundColor: scheme.surface,
          body: Stack(
            children: [
              Builder(
                builder: (context) {
                  final list = body;
                  const cacheExtent = ScrollCacheExtent.pixels(600);
                  final scrollView =
                      list is SettingsSearchList &&
                          list.scrollDirection == Axis.vertical
                      ? CustomScrollView(
                          key: list.key,
                          scrollCacheExtent: cacheExtent,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [header, list.asSliver(context)],
                        )
                      : NestedScrollView(
                          headerSliverBuilder: (_, _) => [header],
                          body: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 720),
                              child: body,
                            ),
                          ),
                        );
                  final listener = onScroll;
                  return listener == null
                      ? scrollView
                      : NotificationListener<ScrollNotification>(
                          onNotification: listener,
                          child: scrollView,
                        );
                },
              ),
              if (bottom != null)
                PositionedDirectional(
                  start: 16,
                  end: 16,
                  bottom: 0,
                  child: bottom!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

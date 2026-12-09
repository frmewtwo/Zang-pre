import 'package:flutter/material.dart';

import '../app_mode.dart';
import '../di/injector.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../tv/tv_back_button.dart';
import '../tv/tv_list_focusable.dart';
import 'settings_search_target.dart';

/// Opts a Settings subtree into the mobile surfaces and control theme.
class SettingsPresentation extends InheritedWidget {
  const SettingsPresentation({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPresentation>() !=
      null;

  static Color accent(BuildContext context, Color surface) {
    final foreground = Theme.of(context).colorScheme.onSurface;
    var color = AppColors.accent;
    final backgroundLuminance = surface.computeLuminance() + .05;
    for (var step = 0; step < 10; step++) {
      final luminance = color.computeLuminance() + .05;
      final contrast = luminance > backgroundLuminance
          ? luminance / backgroundLuminance
          : backgroundLuminance / luminance;
      if (contrast >= 4.5) return color;
      color = Color.lerp(AppColors.accent, foreground, (step + 1) / 10)!;
    }
    return foreground;
  }

  @override
  bool updateShouldNotify(SettingsPresentation oldWidget) => false;
}

/// Compact, flat app bar for pushed settings screens — an 18px title with a
/// bottom hairline, matching the in-tab section header so drilling deeper keeps
/// the same header. Inherits the transparent/flat [AppBarTheme].
/// Set [showBack] false when the screen is a nav-shell TAB rather than a pushed
/// page — there's nothing to pop back to, and the implicit arrow would be dead.
PreferredSizeWidget settingsAppBar(
  String title, {
  List<Widget>? actions,
  bool showBack = true,
  VoidCallback? onBack,
}) {
  final tvBack = showBack && _isTvDevice();
  return AppBar(
    // TV settings lists don't clip (the focus outline paints outside a row),
    // so rows scrolled up would show through a clear bar. Paint it solid.
    backgroundColor: _isTvDevice() ? AppColors.bg : null,
    surfaceTintColor: _isTvDevice() ? Colors.transparent : null,
    titleSpacing: tvBack ? 8 : (showBack ? 4 : 16),
    automaticallyImplyLeading: showBack && !tvBack && onBack == null,
    toolbarHeight: tvBack ? 72 : kToolbarHeight,
    title: tvBack
        ? Row(
            children: [
              TvBackButton(onPressed: onBack),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: AppText.barTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          )
        : Text(title, style: AppText.barTitle),
    actions: actions,
    leading: showBack && !tvBack && onBack != null
        ? IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
          )
        : null,
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, thickness: 1, color: AppColors.hairline),
    ),
  );
}

bool _isTvDevice() => sl.isRegistered<AppMode>() && sl<AppMode>().isTv;

/// One settings list row inside a [SettingsCard]: a rounded tinted icon tile +
/// title with an optional description under it + trailing chevron / switch /
/// value. Set [destructive] for the danger tint, or [iconAccent] to tint the
/// icon tile with the accent (used for a card's lead row).
///
/// On TV, tappable rows are wrapped in [TvListFocusable] (white pill) so D-pad
/// focus sits on top of the opaque card — bare [InkWell] focus is invisible.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.semanticLabel,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.subtitleMaxLines = 1,
    this.iconAccent = false,
    this.iconHeroTag,
    this.autofocus = false,
    this.leading,
    this.searchId,
    this.valueText,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Optional TV focus announcement that includes the row’s status.
  final String? semanticLabel;

  /// Max description lines before ellipsis. Default 1 (compact tile); pass null
  /// to let a long description wrap fully (used by toggle rows).
  final int? subtitleMaxLines;

  /// Rendered on the right. When null and [onTap] is set, a chevron is
  /// drawn instead.
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Renders the icon + title in the coral danger tint.
  final bool destructive;

  /// Accent-tint the icon tile (a card's lead row).
  final bool iconAccent;

  /// Optional Hero source for the leading icon.
  final Object? iconHeroTag;

  /// TV only: land D-pad focus here first (typically the first row on a page).
  final bool autofocus;

  /// Custom leading widget. When null, the standard [icon] box is drawn.
  final Widget? leading;
  final String? searchId;
  final String? valueText;

  @override
  Widget build(BuildContext context) {
    final isTv = _isTvDevice();
    final tap = onTap;

    return SettingsSearchTarget.reveal(
      context,
      title,
      (focusNode) {
        if (isTv && tap != null) {
          return TvListFocusable(
            autofocus: autofocus,
            focusNode: focusNode,
            semanticLabel: semanticLabel ?? title,
            onTap: tap,
            child: ExcludeSemantics(
              child: _row(context, onTap: null, wrapTrailing: true),
            ),
          );
        }
        return _row(context, onTap: tap, wrapTrailing: false);
      },
      id: searchId,
      focus: isTv && tap != null,
    );
  }

  Widget _row(
    BuildContext context, {
    required VoidCallback? onTap,
    required bool wrapTrailing,
  }) {
    final mobile = SettingsPresentation.of(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = mobile
        ? SettingsPresentation.accent(context, scheme.surfaceContainerLow)
        : AppColors.accent;
    final primary = mobile ? scheme.onSurface : AppColors.textPrimary;
    final secondary = mobile
        ? scheme.onSurfaceVariant
        : AppColors.textSecondary;
    final tertiary = mobile ? scheme.onSurfaceVariant : AppColors.textTertiary;
    final fg = destructive ? (mobile ? scheme.error : accent) : null;
    final accented = destructive || iconAccent;

    Widget? trailingWidget;
    if (trailing != null) {
      // Switches / custom trailings must not steal D-pad traversal on TV.
      trailingWidget = wrapTrailing ? ExcludeFocus(child: trailing!) : trailing;
    } else if (this.onTap != null) {
      trailingWidget = Icon(
        Directionality.of(context) == TextDirection.rtl && mobile
            ? Icons.chevron_left_rounded
            : Icons.chevron_right_rounded,
        color: tertiary,
        size: 20,
      );
    }

    Widget leading =
        this.leading ??
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accented
                ? accent.withValues(alpha: 0.14)
                : mobile
                ? scheme.surfaceContainerHighest
                : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: accented ? accent : secondary, size: 19),
        );
    if (iconHeroTag != null) {
      leading = Hero(tag: iconHeroTag!, child: leading);
    }

    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppText.headline.copyWith(
                    color: fg ?? primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15.5,
                  ),
                  maxLines: mobile ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: AppText.caption.copyWith(
                      color: secondary,
                      fontSize: 12.8,
                    ),
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null
                        ? TextOverflow.clip
                        : TextOverflow.ellipsis,
                  ),
                ],
                if (mobile && valueText != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    valueText!,
                    style: AppText.caption.copyWith(color: secondary),
                  ),
                ],
              ],
            ),
          ),
          if (trailingWidget != null) ...[
            const SizedBox(width: 12),
            trailingWidget,
          ],
        ],
      ),
    );

    if (onTap == null) return body;

    return InkWell(
      onTap: onTap,
      splashColor: accent.withValues(alpha: 0.12),
      highlightColor: accent.withValues(alpha: 0.10),
      child: body,
    );
  }
}

/// Groups its rows into one rounded surface card with inset hairline dividers
/// between them (iOS-grouped style). Category separation comes from the
/// [SettingsSectionLabel] above it.
///
/// On TV, [clipBehavior] is [Clip.none] so [TvListFocusable] / [TvFocusable]
/// focus chrome is not cropped at the card edges (phone keeps antiAlias so
/// Material ripples stay rounded).
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.children,
    this.margin,
    this.radius = 16,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isTv = _isTvDevice();
    final mobile = SettingsPresentation.of(context);
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            // Inset past the 34px icon tile so the divider starts at the text.
            padding: const EdgeInsetsDirectional.only(start: 63),
            child: Divider(
              height: 1,
              thickness: 1,
              color: mobile ? scheme.outlineVariant : AppColors.hairline,
            ),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Padding(
      padding:
          margin ??
          (isTv
              ? const EdgeInsets.fromLTRB(28, 0, 20, 0)
              : const EdgeInsets.fromLTRB(16, 0, 16, 0)),
      child: Material(
        color: mobile ? scheme.surfaceContainerLow : AppColors.settingsCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(mobile ? 24 : radius),
        ),
        // Paint row ink on this surface and leave TV focus outlines unclipped.
        clipBehavior: isTv ? Clip.none : Clip.antiAlias,
        child: Padding(
          padding: isTv
              ? const EdgeInsets.symmetric(vertical: 4)
              : EdgeInsets.zero,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
    );
  }
}

/// Material-You category header: a small uppercase accent label above a
/// [SettingsCard]. No divider — the boxed cards separate the groups.
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel(
    this.label, {
    super.key,
    this.first = false,
    this.muted = false,
    this.searchId,
  });
  final String label;

  /// The topmost section: tighter top padding.
  final bool first;

  /// Render in a quiet grey instead of the accent — for showcase screens (the
  /// About page) where accent-on-everything reads busy.
  final bool muted;
  final String? searchId;

  @override
  Widget build(BuildContext context) {
    final mobile = SettingsPresentation.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SettingsSearchTarget.reveal(
      context,
      label,
      (_) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(28, first ? 4 : 22, 22, 9),
        child: Semantics(
          header: true,
          child: Text(
            mobile ? label : label.toUpperCase(),
            style: TextStyle(
              fontFamily: AppText.fontFamily,
              fontFamilyFallback: AppText.fontFamilyFallback,
              fontSize: mobile ? 14 : 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: mobile
                  ? scheme.onSurfaceVariant
                  : muted
                  ? AppColors.textTertiary
                  : AppColors.accent,
            ),
          ),
        ),
      ),
      id: searchId,
    );
  }
}

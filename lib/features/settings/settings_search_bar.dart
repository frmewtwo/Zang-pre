import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'settings_scaffold.dart';

class SettingsSearchScroll extends ChangeNotifier {
  static const collapseDistance = 24.0;
  static const expandDistance = 16.0;

  bool _collapsed = false;
  bool get collapsed => _collapsed;
  double _distance = 0;
  ScrollDirection _direction = ScrollDirection.idle;

  void update(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return;
    if (notification is UserScrollNotification) {
      _direction = notification.direction;
      if (_direction == ScrollDirection.idle) _distance = 0;
      return;
    }
    if (notification is! ScrollUpdateNotification) return;
    if (notification.metrics.extentBefore < collapseDistance) {
      _distance = 0;
      _setCollapsed(false);
      return;
    }
    if (notification.metrics.pixels > notification.metrics.maxScrollExtent) {
      return;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0 ||
        (notification.dragDetails == null &&
            _direction == ScrollDirection.idle)) {
      return;
    }
    if (_distance.sign != delta.sign) _distance = 0;
    _distance += delta;
    if (!_collapsed && _distance >= collapseDistance) {
      _setCollapsed(true);
    } else if (_collapsed && _distance <= -expandDistance) {
      _setCollapsed(false);
    }
  }

  void expand() => _setCollapsed(false);

  void _setCollapsed(bool value) {
    if (_collapsed == value) return;
    _collapsed = value;
    _distance = 0;
    notifyListeners();
  }
}

class SettingsSearchBar extends StatelessWidget {
  const SettingsSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.scroll,
    required this.onChanged,
    required this.onClear,
  });

  static const double space = 88;
  static const double _height = 54;
  final TextEditingController controller;
  final FocusNode focusNode;
  final SettingsSearchScroll scroll;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  void _expandAndFocus(BuildContext context) {
    scroll.expand();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) focusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final direction = Directionality.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isLight = SettingsPresentation.isLight(context);
    final cardSurface = SettingsPresentation.cardColor(context);
    final accent = SettingsPresentation.accent(context, cardSurface);
    final pillRadius = BorderRadius.circular(999);

    final frostedBase = isLight
        ? scheme.surfaceContainerLowest.withValues(alpha: 0.68)
        : Color.alphaBlend(
            scheme.onSurface.withValues(alpha: 0.08),
            scheme.surface,
          ).withValues(alpha: 0.58);
    final accentGlass = Color.alphaBlend(
      accent.withValues(alpha: 0.16),
      frostedBase,
    );

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: AlignmentDirectional.bottomEnd,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListenableBuilder(
            listenable: Listenable.merge([scroll, focusNode, controller]),
            builder: (context, _) {
              final compact =
                  scroll.collapsed &&
                  !focusNode.hasFocus &&
                  controller.text.isEmpty;
              final duration = settingsAnimationsEnabled(context)
                  ? const Duration(milliseconds: 220)
                  : Duration.zero;
              return LayoutBuilder(
                builder: (context, constraints) {
                  final showCompact = compact || constraints.maxWidth < 100;
                  return AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    width: compact ? _height : constraints.maxWidth,
                    height: _height,
                    decoration: BoxDecoration(
                      borderRadius: pillRadius,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isLight ? 0.14 : 0.30,
                          ),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: pillRadius,
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: 20,
                          sigmaY: 20,
                          tileMode: TileMode.clamp,
                        ),
                        child: CustomPaint(
                          foregroundPainter: _LiquidGlassRimPainter(
                            onSurface: scheme.onSurface,
                            accent: accent,
                            isLight: isLight,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: pillRadius,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                stops: const [0.0, 0.55, 1.0],
                                colors: [
                                  frostedBase,
                                  Color.lerp(frostedBase, accentGlass, 0.35)!,
                                  accentGlass,
                                ],
                              ),
                            ),
                            child: Material(
                              type: MaterialType.transparency,
                              child: showCompact
                                  ? _buildCompactButton(context, l10n, accent)
                                  : _buildSearchField(
                                      l10n,
                                      direction,
                                      scheme,
                                      accent,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCompactButton(
    BuildContext context,
    AppLocalizations l10n,
    Color accent,
  ) => IconButton(
    key: const ValueKey('settings-search-expand'),
    tooltip: l10n.settingsSearchHint,
    onPressed: () => _expandAndFocus(context),
    icon: Icon(Icons.search_rounded, size: 22, color: accent),
  );

  Widget _buildSearchField(
    AppLocalizations l10n,
    TextDirection direction,
    ColorScheme scheme,
    Color accent,
  ) => LayoutBuilder(
    builder: (context, inner) {
      if (inner.maxWidth < 120) {
        return Center(
          child: Icon(Icons.search_rounded, size: 22, color: accent),
        );
      }
      return Row(
        textDirection: direction,
        children: [
          const SizedBox(width: 18),
          Icon(Icons.search_rounded, size: 22, color: accent),
          Expanded(
            child: TextField(
              key: const ValueKey('settings-search-field'),
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              onSubmitted: (_) => focusNode.unfocus(),
              textInputAction: TextInputAction.search,
              cursorColor: accent,
              style: AppText.body.copyWith(
                fontSize: 15.5,
                color: scheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: l10n.settingsSearchHint,
                hintStyle: AppText.body.copyWith(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w400,
                  color: scheme.onSurface.withValues(alpha: 0.72),
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                border: InputBorder.none,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: l10n.clear,
              onPressed: onClear,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: scheme.onSurface.withValues(alpha: 0.68),
              ),
            ),
        ],
      );
    },
  );
}

class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.onSurface,
    required this.accent,
    required this.isLight,
  });

  final Color onSurface;
  final Color accent;
  final bool isLight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const strokeWidth = 1.2;
    final rect = (Offset.zero & size).deflate(strokeWidth * 0.5);
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height * 0.5),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.38, 0.65, 1.0],
        colors: [
          onSurface.withValues(alpha: isLight ? 0.50 : 0.35),
          onSurface.withValues(alpha: 0.10),
          onSurface.withValues(alpha: 0.10),
          accent.withValues(alpha: 0.30),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_LiquidGlassRimPainter oldDelegate) =>
      oldDelegate.onSurface != onSurface ||
      oldDelegate.accent != accent ||
      oldDelegate.isLight != isLight;
}

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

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

  static const double space = 76;
  final TextEditingController controller;
  final FocusNode focusNode;
  final SettingsSearchScroll scroll;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final direction = Directionality.of(context);
    final scheme = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(30);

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
                  ? const Duration(milliseconds: 200)
                  : Duration.zero;
              return LayoutBuilder(
                builder: (context, constraints) => AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: compact ? 54 : constraints.maxWidth,
                  height: 54,
                  child: ClipRRect(
                    borderRadius: borderRadius,
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Material(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: .94,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: borderRadius,
                          side: BorderSide(color: scheme.outlineVariant),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (compact || constraints.maxWidth < 100)
                              IconButton(
                                key: const ValueKey('settings-search-expand'),
                                tooltip: l10n.settingsSearchHint,
                                onPressed: () {
                                  scroll.expand();
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (context.mounted) {
                                      focusNode.requestFocus();
                                    }
                                  });
                                },
                                icon: const Icon(Icons.search_rounded),
                              )
                            else
                              LayoutBuilder(
                                builder: (context, inner) => Row(
                                  textDirection: direction,
                                  children: [
                                    const SizedBox(width: 15),
                                    const Icon(Icons.search_rounded),
                                    Expanded(
                                      child: TextField(
                                        key: const ValueKey(
                                          'settings-search-field',
                                        ),
                                        controller: controller,
                                        focusNode: focusNode,
                                        onChanged: onChanged,
                                        onSubmitted: (_) => focusNode.unfocus(),
                                        textInputAction: TextInputAction.search,
                                        decoration: InputDecoration(
                                          hintText: l10n.settingsSearchHint,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 12,
                                              ),
                                          border: InputBorder.none,
                                        ),
                                      ),
                                    ),
                                    if (controller.text.isNotEmpty &&
                                        inner.maxWidth >= 104)
                                      IconButton(
                                        tooltip: l10n.clear,
                                        onPressed: onClear,
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

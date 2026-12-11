import 'dart:async';

import 'package:flutter/material.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../app_mode.dart';
import '../di/injector.dart';
import 'animation_prefs.dart';

/// Entrance animation for a list/grid item: a fade with a slide-up and a small
/// scale, fired the first time the card is actually ON SCREEN.
///
/// Visibility is the whole point. This used to start on BUILD, and a lazy list
/// builds roughly a screen ahead of the viewport — so every card finished
/// animating long before it was scrolled to and the reveal was invisible in
/// practice. `visibility_detector` was already a dependency (main.dart even
/// tunes its interval for "the list-reveal animations") but nothing used it.
///
/// Self-gating: on TV, or with [AnimationPrefs.listAnimations] off, the child
/// is returned untouched with no detector and no controller.
///
/// P0.7 lifecycle: the [AnimationController] is created lazily on first
/// visibility (a never-seen card allocates no ticker), and once the entrance
/// completes the detector and AnimatedBuilder are dropped entirely — the
/// revealed card is the bare child, so scrolling back over seen cards pays
/// no visibility-batch or animation-listener cost. During a fast fling the
/// stagger delay is skipped so cards never sit blank waiting to cascade.
class RevealItem extends StatefulWidget {
  const RevealItem({super.key, required this.index, required this.child});

  /// Position in the list — drives the stagger so a screenful cascades in
  /// rather than snapping as one block.
  final int index;
  final Widget child;

  @override
  State<RevealItem> createState() => _RevealItemState();
}

class _RevealItemState extends State<RevealItem> with TickerProviderStateMixin {
  AnimationController? _c;
  bool _fired = false;
  bool _revealed = false;

  /// Stagger starter. Cancellable (unlike a bare Future.delayed) so an item
  /// that unmounts mid-cascade — mode switch, tab switch, fast scroll — never
  /// leaves a dangling timer behind.
  Timer? _starter;

  /// Captured once, at build time for this card. A card that has already
  /// revealed keeps the style it revealed with; a change applies as you scroll
  /// on, which is the only thing that makes sense for a one-shot entrance.
  late final ListAnimStyle _style = AnimationPrefs.style;

  late final bool _enabled = _computeEnabled();

  /// VisibilityDetector keys must be unique across the whole app, and stable
  /// for the life of this state — index alone would collide between two rows
  /// showing the same position, and a key rebuilt each frame would re-register
  /// the detector constantly.
  final Key _visKey = UniqueKey();

  /// How far the card travels up on the way in. Was 10 — too small to register
  /// as movement at all.
  static const double _travel = 28;

  static bool _computeEnabled() {
    if (!AnimationPrefs.listAnimations) return false;
    try {
      return !sl<AppMode>().isTv;
    } catch (_) {
      // Standalone tests without DI: animations are simply off.
      return false;
    }
  }

  AnimationController _ensureController() {
    final existing = _c;
    if (existing != null) return existing;
    final c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        // Fully revealed: drop the detector + builder (see class doc).
        setState(() => _revealed = true);
      }
    });
    _c = c;
    return c;
  }

  @override
  void dispose() {
    _starter?.cancel();
    _c?.dispose();
    super.dispose();
  }

  void _onVisible(VisibilityInfo info) {
    if (_fired || _revealed || !mounted || info.visibleFraction <= 0) return;
    _fired = true;
    // Cascade across a screenful. The old stagger was `index % 4`, which reset
    // every fourth card, so items 4, 8, 12… all started together and there was
    // no wave. Modulo 8 with a longer step reads as one continuous run, and
    // stays capped so a long list never accumulates a visible lag.
    //
    // P0.7: mid-fling there is nothing to cascade TO — the card is already
    // leaving the screen while its delay runs, which reads as blank content.
    // The framework's deferred-loading heuristic is the fling/severe-jank
    // signal; when it fires, reveal immediately (same style, no delay).
    var flinging = false;
    try {
      flinging = Scrollable.recommendDeferredLoadingForContext(context);
    } catch (_) {
      flinging = false;
    }
    final delay = flinging
        ? Duration.zero
        : Duration(milliseconds: 45 * (widget.index % 8));
    _starter = Timer(delay, () {
      if (!mounted) return;
      final c = _ensureController();
      // Rebuild so the AnimatedBuilder replaces the invisible placeholder
      // and subscribes to the controller before it starts ticking.
      setState(() {});
      c.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled || _revealed) return widget.child;
    final c = _c;
    if (c == null) {
      // Not yet revealed (or stagger pending): invisible, but no controller
      // or animation machinery allocated yet.
      return VisibilityDetector(
        key: _visKey,
        onVisibilityChanged: _onVisible,
        child: Opacity(opacity: 0, child: widget.child),
      );
    }
    return VisibilityDetector(
      key: _visKey,
      onVisibilityChanged: _onVisible,
      child: AnimatedBuilder(
        animation: c,
        child: widget.child,
        builder: (context, child) {
          final t = Curves.easeOutCubic.transform(c.value);
          // Full opacity arrives a little before the movement settles, so the
          // card is readable while it's still easing into place.
          final fade = Curves.easeOut.transform(
            (c.value * 1.4).clamp(0.0, 1.0),
          );
          return switch (_style) {
            ListAnimStyle.fade => Opacity(opacity: fade, child: child),
            ListAnimStyle.zoom => Opacity(
              opacity: fade,
              child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
            ),
            ListAnimStyle.rise => Opacity(
              opacity: fade,
              child: Transform.translate(
                offset: Offset(0, (1 - t) * _travel),
                // The lift, rather than just a drift upwards.
                child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
              ),
            ),
          };
        },
      ),
    );
  }
}

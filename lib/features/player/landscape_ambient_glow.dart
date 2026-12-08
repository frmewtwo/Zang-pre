import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'watch_page_info.dart';

/// Whether landscape fullscreen ambient glow should be visible and sampling.
bool shouldShowLandscapeAmbient({
  required bool ambientEnabled,
  required bool isTv,
  required bool isWatchPage,
  required bool portraitMode,
  required bool isLandscape,
  required bool inPip,
  required bool docked,
  required bool appResumed,
  required BoxFit fit,
}) {
  return ambientEnabled &&
      !isTv &&
      !isWatchPage &&
      !portraitMode &&
      isLandscape &&
      !inPip &&
      !docked &&
      appResumed &&
      fit == BoxFit.contain;
}

/// Soft YouTube-style elliptical ambient glow rendered behind the video in
/// landscape fullscreen. Cross-fades smoothly without real-time blur passes.
class LandscapeAmbientGlow extends StatefulWidget {
  const LandscapeAmbientGlow({
    super.key,
    required this.active,
    required this.frameStream,
    this.initialColors,
    this.onColorsChanged,
    this.decodeColors,
  });

  /// Whether the glow is currently active (hidden and unsubscribed when false).
  final bool active;

  /// Broadcast stream of grabbed video frames.
  final Stream<Uint8List?>? frameStream;

  /// Optional seed colors preserved across portrait <-> landscape transitions.
  final ({Color top, Color bottom})? initialColors;

  /// Notifies the host when a new mood color pair is accepted.
  final ValueChanged<({Color top, Color bottom})>? onColorsChanged;

  /// Optional decoder override for deterministic widget testing.
  final Future<({Color top, Color bottom})?> Function(Uint8List bytes)?
  decodeColors;

  @override
  State<LandscapeAmbientGlow> createState() => _LandscapeAmbientGlowState();
}

class _LandscapeAmbientGlowState extends State<LandscapeAmbientGlow> {
  StreamSubscription<Uint8List?>? _sub;
  late Color _top = widget.initialColors?.top ?? Colors.black;
  late Color _bottom = widget.initialColors?.bottom ?? Colors.black;
  late int _rev = widget.initialColors != null ? 1 : 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) _subscribe();
  }

  @override
  void didUpdateWidget(LandscapeAmbientGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      _unsubscribe();
      return;
    }
    if (!oldWidget.active || widget.frameStream != oldWidget.frameStream) {
      _subscribe();
    }
    if (_rev == 0 && widget.initialColors != null) {
      _top = widget.initialColors!.top;
      _bottom = widget.initialColors!.bottom;
      _rev = 1;
    }
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  void _subscribe() {
    _unsubscribe();
    _sub = widget.frameStream?.listen((bytes) {
      if (!mounted || !widget.active || bytes == null || bytes.isEmpty) return;
      unawaited(_applyFrame(bytes));
    });
  }

  void _unsubscribe() {
    _sub?.cancel();
    _sub = null;
  }

  Future<void> _applyFrame(Uint8List bytes) async {
    final decode = widget.decodeColors ?? decodeAmbientGlowColor;
    final colors = await decode(bytes);
    if (!mounted || !widget.active || colors == null) return;
    final lum = ambientLuminance(colors.top) + ambientLuminance(colors.bottom);
    if (lum < 28 && _rev > 0) return;
    setState(() {
      _top = colors.top;
      _bottom = colors.bottom;
      _rev++;
    });
    widget.onColorsChanged?.call(colors);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || _rev <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.square(
            dimension: 256,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 1200),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              child: SizedBox.expand(
                key: ValueKey<int>(_rev),
                child: DecoratedBox(
                  key: const ValueKey('landscape-ambient-glow'),
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.54,
                      stops: const [0.0, 0.65, 0.88, 1.0],
                      colors: [
                        _top.withValues(alpha: 0.42),
                        _bottom.withValues(alpha: 0.35),
                        _bottom.withValues(alpha: 0.12),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

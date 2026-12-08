import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'watch_page_info.dart';

/// Sampling cadence for landscape ambient mode (~1.5s, auto-backing off on slow devices).
const Duration kLandscapeAmbientInterval = Duration(milliseconds: 1500);

/// Smooth cross-fade duration for landscape ambient color transitions.
const Duration kLandscapeAmbientFadeDuration = Duration(milliseconds: 800);

/// Deep cinema-black base color behind the soft wave-like radial glows.
const Color kLandscapeAmbientBaseColor = Color(0xFF040406);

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

/// Scales a [RadialGradient] into an ellipse around [center] without GPU blur.
class _EllipticalGradientTransform extends GradientTransform {
  const _EllipticalGradientTransform({
    required this.center,
    required this.scaleX,
    required this.scaleY,
  });

  final Alignment center;
  final double scaleX;
  final double scaleY;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final resolved = center.resolve(textDirection).withinRect(bounds);
    return Matrix4.translationValues(resolved.dx, resolved.dy, 0)
      ..scaleByDouble(scaleX, scaleY, 1, 1)
      ..translateByDouble(-resolved.dx, -resolved.dy, 0, 1);
  }
}

/// Soft wave-like multi-zone ambient glow rendered behind the video in
/// landscape fullscreen. Anchors overlapping elliptical radial glows along the
/// left, right, top, and bottom video edges peaking at ~49% alpha near the
/// video border and feathering organically into `#040406`, cross-fading smoothly
/// over 800ms with zero real-time blur passes.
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
  final AmbientEdgeColors? initialColors;

  /// Notifies the host when a new edge mood color set is accepted.
  final ValueChanged<AmbientEdgeColors>? onColorsChanged;

  /// Optional decoder override for deterministic widget testing.
  final Future<AmbientEdgeColors?> Function(Uint8List bytes)? decodeColors;

  @override
  State<LandscapeAmbientGlow> createState() => _LandscapeAmbientGlowState();
}

class _LandscapeAmbientGlowState extends State<LandscapeAmbientGlow>
    with SingleTickerProviderStateMixin {
  static const AmbientEdgeColors _baseEdges = (
    left: kLandscapeAmbientBaseColor,
    right: kLandscapeAmbientBaseColor,
    top: kLandscapeAmbientBaseColor,
    bottom: kLandscapeAmbientBaseColor,
  );

  late final AnimationController _fadeController = AnimationController(
    vsync: this,
    duration: kLandscapeAmbientFadeDuration,
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _fadeController,
    curve: Curves.easeInOut,
  );

  StreamSubscription<Uint8List?>? _sub;
  late AmbientEdgeColors _fromColors = widget.initialColors ?? _baseEdges;
  late AmbientEdgeColors _toColors = widget.initialColors ?? _baseEdges;
  late int _rev = widget.initialColors != null ? 1 : 0;

  @override
  void initState() {
    super.initState();
    if (_rev > 0) _fadeController.value = 1.0;
    if (widget.active) _subscribe();
  }

  @override
  void didUpdateWidget(LandscapeAmbientGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      _unsubscribe();
      _fadeController.stop();
      return;
    }
    if (!oldWidget.active || widget.frameStream != oldWidget.frameStream) {
      _subscribe();
    }
    if (_rev == 0 && widget.initialColors != null) {
      _fromColors = _baseEdges;
      _toColors = widget.initialColors!;
      _rev = 1;
      _fadeController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _unsubscribe();
    _fadeController.dispose();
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

  AmbientEdgeColors _interpolatedColors() {
    final t = _fade.value;
    return (
      left: Color.lerp(_fromColors.left, _toColors.left, t) ?? _toColors.left,
      right:
          Color.lerp(_fromColors.right, _toColors.right, t) ?? _toColors.right,
      top: Color.lerp(_fromColors.top, _toColors.top, t) ?? _toColors.top,
      bottom:
          Color.lerp(_fromColors.bottom, _toColors.bottom, t) ??
          _toColors.bottom,
    );
  }

  Future<void> _applyFrame(Uint8List bytes) async {
    final decode = widget.decodeColors ?? decodeAmbientEdgeGlowColor;
    final colors = await decode(bytes);
    if (!mounted || !widget.active || colors == null) return;
    if (ambientEdgeLuminance(colors) < 28 && _rev > 0) return;
    final current = _rev == 0 ? _baseEdges : _interpolatedColors();
    final target = _rev == 0
        ? colors
        : smoothAmbientEdgeColors(_toColors, colors);
    setState(() {
      _fromColors = current;
      _toColors = target;
      _rev++;
    });
    _fadeController.forward(from: 0);
    widget.onColorsChanged?.call(target);
  }

  Widget _edgeLayer({
    required String layerKey,
    required Color color,
    required Alignment center,
    required double scaleX,
    required double scaleY,
  }) {
    return Positioned.fill(
      child: DecoratedBox(
        key: ValueKey(layerKey),
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: center,
            radius: 1.0,
            stops: const [0.0, 0.32, 0.68, 1.0],
            colors: [
              color.withValues(alpha: 0.49),
              color.withValues(alpha: 0.42),
              color.withValues(alpha: 0.15),
              Colors.transparent,
            ],
            transform: _EllipticalGradientTransform(
              center: center,
              scaleX: scaleX,
              scaleY: scaleY,
            ),
          ),
        ),
      ),
    );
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
            child: AnimatedBuilder(
              animation: _fade,
              builder: (context, _) {
                final c = _interpolatedColors();
                return Stack(
                  key: const ValueKey('landscape-ambient-glow'),
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: kLandscapeAmbientBaseColor),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-left',
                      color: c.left,
                      center: const Alignment(-0.69, 0.0),
                      scaleX: 0.205,
                      scaleY: 0.64,
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-right',
                      color: c.right,
                      center: const Alignment(0.69, 0.0),
                      scaleX: 0.205,
                      scaleY: 0.64,
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-top',
                      color: c.top,
                      center: const Alignment(0.0, -0.69),
                      scaleX: 0.64,
                      scaleY: 0.205,
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-bottom',
                      color: c.bottom,
                      center: const Alignment(0.0, 0.69),
                      scaleX: 0.64,
                      scaleY: 0.205,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

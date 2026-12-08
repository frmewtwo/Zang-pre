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

/// Full-bleed Instagram-style multi-zone ambient glow rendered behind the video
/// in landscape fullscreen. Anchors four overlapping wide elliptical glows along
/// the left, right, top, and bottom video edges over a `#08080A` base wash,
/// cross-fading smoothly without real-time blur passes.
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

class _LandscapeAmbientGlowState extends State<LandscapeAmbientGlow> {
  static const _baseBackground = Color(0xFF08080A);
  static const _blackEdges = (
    left: Colors.black,
    right: Colors.black,
    top: Colors.black,
    bottom: Colors.black,
  );

  StreamSubscription<Uint8List?>? _sub;
  late AmbientEdgeColors _colors = widget.initialColors ?? _blackEdges;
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
      _colors = widget.initialColors!;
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
    final decode = widget.decodeColors ?? decodeAmbientEdgeGlowColor;
    final colors = await decode(bytes);
    if (!mounted || !widget.active || colors == null) return;
    if (ambientEdgeLuminance(colors) < 28 && _rev > 0) return;
    setState(() {
      _colors = colors;
      _rev++;
    });
    widget.onColorsChanged?.call(colors);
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
              color.withValues(alpha: 0.63),
              color.withValues(alpha: 0.55),
              color.withValues(alpha: 0.10),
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
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 1000),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              child: SizedBox.expand(
                key: ValueKey<int>(_rev),
                child: Stack(
                  key: const ValueKey('landscape-ambient-glow'),
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: _baseBackground),
                    DecoratedBox(
                      key: const ValueKey('landscape-ambient-base-wash'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            _colors.left.withValues(alpha: 0.15),
                            _colors.right.withValues(alpha: 0.15),
                          ],
                        ),
                      ),
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-left',
                      color: _colors.left,
                      center: const Alignment(-0.64, 0.0),
                      scaleX: 0.27,
                      scaleY: 0.92,
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-right',
                      color: _colors.right,
                      center: const Alignment(0.64, 0.0),
                      scaleX: 0.27,
                      scaleY: 0.92,
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-top',
                      color: _colors.top,
                      center: const Alignment(0.0, -0.64),
                      scaleX: 0.92,
                      scaleY: 0.27,
                    ),
                    _edgeLayer(
                      layerKey: 'landscape-ambient-bottom',
                      color: _colors.bottom,
                      center: const Alignment(0.0, 0.64),
                      scaleX: 0.92,
                      scaleY: 0.27,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

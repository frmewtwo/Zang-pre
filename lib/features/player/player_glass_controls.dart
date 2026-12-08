import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/playback/playback_prefs.dart';

/// Keeps the HUD mounted for its playback listeners, even when it is hidden.
class PlayerGlassControls extends StatelessWidget {
  const PlayerGlassControls({
    super.key,
    required this.style,
    required this.visible,
    required this.child,
    this.classicDuration,
  });

  final PlayerGlassStyle style;
  final bool visible;
  final Widget child;
  final Duration? classicDuration;

  static bool enabled(BuildContext context) =>
      _GlassStyle.of(context) != PlayerGlassStyle.off;

  static Widget surface({
    required Widget child,
    bool circle = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) => _GlassSurface(circle: circle, padding: padding, child: child);

  @override
  Widget build(BuildContext context) {
    final controlTree = IgnorePointer(ignoring: !visible, child: child);
    if (style == PlayerGlassStyle.off) {
      return AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration:
            classicDuration ?? Duration(milliseconds: visible ? 160 : 240),
        curve: classicDuration == null ? Curves.easeOutCubic : Curves.linear,
        child: controlTree,
      );
    }
    final blurVisible = visible && ModalRoute.isCurrentOf(context) != false;
    return Offstage(
      offstage: !visible,
      child: _GlassStyle(
        style: blurVisible ? style : PlayerGlassStyle.lite,
        child: controlTree,
      ),
    );
  }
}

class _GlassStyle extends InheritedWidget {
  const _GlassStyle({required this.style, required super.child});

  final PlayerGlassStyle style;

  static PlayerGlassStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassStyle>()?.style ??
      PlayerGlassStyle.off;

  @override
  bool updateShouldNotify(_GlassStyle oldWidget) => oldWidget.style != style;
}

class _GlassSurface extends StatelessWidget {
  const _GlassSurface({
    required this.circle,
    required this.padding,
    required this.child,
  });

  final bool circle;
  final EdgeInsets padding;
  final Widget child;

  static final _blur = ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12);
  static const _pillRadius = BorderRadius.all(Radius.circular(999));
  static const _tint = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xB818181C), Color(0xD10D0D10)],
  );
  static const _pillFill = BoxDecoration(
    borderRadius: _pillRadius,
    gradient: _tint,
  );
  static const _circleFill = BoxDecoration(
    shape: BoxShape.circle,
    gradient: _tint,
  );

  @override
  Widget build(BuildContext context) {
    final style = _GlassStyle.of(context);
    if (style == PlayerGlassStyle.off) return child;
    final tinted = DecoratedBox(
      decoration: circle ? _circleFill : _pillFill,
      child: CustomPaint(
        foregroundPainter: _GlassRim(1 / View.of(context).devicePixelRatio),
        child: Padding(padding: padding, child: child),
      ),
    );
    if (style != PlayerGlassStyle.liveBlur) return tinted;
    return ClipRRect(
      borderRadius: _pillRadius,
      child: BackdropFilter(filter: _blur, child: tinted),
    );
  }
}

class _GlassRim extends CustomPainter {
  _GlassRim(this.width)
    : _paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width;

  final double width;
  final Paint _paint;
  Size? _size;
  RRect? _rim;

  static const _gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x52FFFFFF), Color(0x1FFFFFFF), Color(0x2EFFFFFF)],
    stops: [0, 0.5, 1],
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_size != size) {
      _size = size;
      final bounds = Offset.zero & size;
      _paint.shader = _gradient.createShader(bounds);
      _rim = _GlassSurface._pillRadius.toRRect(bounds).deflate(width / 2);
    }
    canvas.drawRRect(_rim!, _paint);
  }

  @override
  bool shouldRepaint(_GlassRim oldDelegate) => oldDelegate.width != width;
}

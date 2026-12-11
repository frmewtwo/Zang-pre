import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

/// Lightweight, opt-in frame-timing diagnostics (P0.1 / measurement).
///
/// Distinguishes the display's refresh rate from actually presented frames,
/// and tracks UI-thread vs raster-thread durations independently, using
/// [SchedulerBinding.addTimingsCallback]. It registers NOTHING until
/// [start] is called explicitly (see `PerformancePrefs.frameDiagnosticsEnabled`),
/// so the default experience pays no cost. The collector only appends
/// durations to small rolling buffers; it never schedules frames itself —
/// removing the callback when stopped means an idle interface stays idle.
///
/// Numbers from a CI emulator are only useful for relative regressions.
/// On a phone these statistics (exported via [FrameDiagnostics.report])
/// are the physical-device evidence Phase 1 asks for; no result is claimed
/// without them.
class FrameDiagnostics {
  FrameDiagnostics._();

  static bool _running = false;

  /// UI-thread and raster-thread samples since [start] (milliseconds).
  static final FrameTimingStats uiStats = FrameTimingStats();
  static final FrameTimingStats rasterStats = FrameTimingStats();

  static bool get isRunning => _running;

  static void start() {
    if (_running) return;
    _running = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void stop() {
    if (!_running) return;
    _running = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  static void _onTimings(List<ui.FrameTiming> timings) {
    for (final t in timings) {
      uiStats.add(t.buildDuration.inMicroseconds / 1000);
      rasterStats.add(t.rasterDuration.inMicroseconds / 1000);
    }
  }

  static void reset() {
    uiStats.clear();
    rasterStats.clear();
  }

  /// Human-readable bundle the owner can paste back — no UI needed, and no
  /// device identifiers beyond timing statistics.
  static String report({double? displayRefreshHz}) {
    final hz =
        displayRefreshHz ??
        SchedulerBinding
            .instance
            .platformDispatcher
            .implicitView
            ?.display
            .refreshRate;
    return [
      'Zangetsu Fluidity frame diagnostics',
      'display refresh: ${hz == null ? 'unknown' : '${hz.toStringAsFixed(1)} Hz'}',
      'ui: ${uiStats.summary()}',
      'raster: ${rasterStats.summary()}',
    ].join('\n');
  }
}

/// Rolling percentile/budget statistics over frame durations in ms.
/// Pure and deterministic so it is unit-testable without a binding.
class FrameTimingStats {
  FrameTimingStats({this.capacity = 600});

  /// Ring-buffer cap: ~10s at 60fps, ~5s at 120fps. Bounds memory while
  /// keeping P95/P99 meaningful for a scroll session.
  final int capacity;

  final List<double> _samples = <double>[];

  static const List<double> budgetHzOptions = <double>[60, 90, 120];

  void add(double milliseconds) {
    if (!milliseconds.isFinite || milliseconds < 0) return;
    _samples.add(milliseconds);
    if (_samples.length > capacity) _samples.removeAt(0);
  }

  void clear() => _samples.clear();

  int get count => _samples.length;

  bool get isEmpty => _samples.isEmpty;

  /// Nearest-rank percentile; 0 when there are no samples.
  double percentile(double p) {
    if (_samples.isEmpty) return 0;
    final sorted = [..._samples]..sort();
    final rank = (p.clamp(0, 1) * (sorted.length - 1)).round();
    return sorted[rank];
  }

  double get p50 => percentile(0.50);
  double get p95 => percentile(0.95);
  double get p99 => percentile(0.99);

  /// Frame budget (ms) for a refresh rate: 60Hz→16.67, 90Hz→11.11, 120Hz→8.33.
  static double budgetMs(double refreshHz) =>
      refreshHz <= 0 ? 16.67 : 1000 / refreshHz;

  /// Frames strictly over the budget for [refreshHz].
  int overBudget(double refreshHz) {
    final budget = budgetMs(refreshHz);
    return _samples.where((s) => s > budget).length;
  }

  double overBudgetFraction(double refreshHz) =>
      _samples.isEmpty ? 0 : overBudget(refreshHz) / _samples.length;

  String summary() {
    if (_samples.isEmpty) return 'no samples';
    String fmt(double v) => '${v.toStringAsFixed(2)}ms';
    final budgets = budgetHzOptions
        .map((hz) => '${hz.toInt()}Hz:${overBudget(hz)} over')
        .join(' ');
    return 'n=$_samplesCount p50=${fmt(p50)} p95=${fmt(p95)} '
        'p99=${fmt(p99)} [$budgets]';
  }

  int get _samplesCount => _samples.length;
}

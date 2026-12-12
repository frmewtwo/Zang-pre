import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/scheduler.dart';

/// A bounded batch of engine timings. Build/raster overruns are counted once
/// per frame, independently of end-to-end latency. This is not a count of
/// presentation misses or a measurement of actual panel FPS.
class FrameTimingSummary {
  FrameTimingSummary(Iterable<FrameTiming> frames)
    : buildUs = _sorted(frames.map((f) => f.buildDuration.inMicroseconds)),
      rasterUs = _sorted(frames.map((f) => f.rasterDuration.inMicroseconds)),
      totalUs = _sorted(frames.map((f) => f.totalSpan.inMicroseconds)),
      vsyncUs = _sorted(frames.map((f) => f.vsyncOverhead.inMicroseconds)),
      stageUs = _sorted(
        frames.map((f) => f.buildDuration > f.rasterDuration
            ? f.buildDuration.inMicroseconds
            : f.rasterDuration.inMicroseconds),
      );

  final List<int> buildUs, rasterUs, totalUs, vsyncUs, stageUs;
  int get count => buildUs.length;

  static List<int> _sorted(Iterable<int> values) => values.toList()..sort();

  static double percentileMs(List<int> sorted, double percentile) {
    if (sorted.isEmpty) return 0;
    final index = (percentile * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[index - 1] / 1000;
  }

  int overBudget(double hz) {
    if (!hz.isFinite || hz <= 0) return 0;
    final budgetUs = 1000000 / hz;
    return stageUs.where((us) => us > budgetUs).length;
  }

  String describe(double? reportedHz) {
    String stats(List<int> us) => [0.5, 0.95, 0.99]
        .map((p) => percentileMs(us, p).toStringAsFixed(2))
        .join('/');
    final hz = reportedHz == null ? 'unknown' : reportedHz.toStringAsFixed(1);
    return '[frame-bench] frames=$count displayHz=$hz '
        'buildMs(p50/p95/p99)=${stats(buildUs)} '
        'rasterMs(p50/p95/p99)=${stats(rasterUs)} '
        'totalMs(p50/p95/p99)=${stats(totalUs)} '
        'vsyncMs(p50/p95/p99)=${stats(vsyncUs)} '
        'stageOver60=${overBudget(60)}/$count '
        'stageOver120=${overBudget(120)}/$count';
  }
}

/// Opt-in only; does not schedule frames, force refresh rates, or install a
/// timer. The engine already batches these callbacks. The existing shareable
/// app log is enough to collect results directly on a phone.
class FrameTimingProbe {
  FrameTimingProbe({required this.log, this.batchSize = 120})
    : assert(batchSize > 0);

  final void Function(String) log;
  final int batchSize;
  final List<FrameTiming> _frames = [];
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _frames.clear();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final frame in timings) {
      _frames.add(frame);
      if (_frames.length >= batchSize) {
        final view = PlatformDispatcher.instance.implicitView;
        log(FrameTimingSummary(_frames).describe(view?.display.refreshRate));
        _frames.clear();
      }
    }
  }
}

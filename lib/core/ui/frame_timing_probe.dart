import 'dart:ui' show FramePhase, FrameTiming, PlatformDispatcher;

import 'package:flutter/scheduler.dart';

const frameBenchmarkEnabled = bool.fromEnvironment('ZANGETSU_FRAME_BENCH');
const frameBenchmarkVariant = String.fromEnvironment(
  'ZANGETSU_BENCH_VARIANT',
  defaultValue: 'baseline',
);
const benchmarkFlatDock = frameBenchmarkEnabled && frameBenchmarkVariant == 'flat-dock';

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
class FrameSceneTimeline {
  final List<(int, String)> _markers = [(0, 'unmarked')];

  void mark(int timestampUs, String scene) {
    if (_markers.last.$2 == scene) return;
    if (timestampUs < _markers.last.$1) return;
    if (timestampUs == _markers.last.$1) _markers.removeLast();
    _markers.add((timestampUs, scene));
    if (_markers.length > 256) _markers.removeAt(0);
  }

  String sceneAt(int timestampUs) {
    for (final marker in _markers.reversed) {
      if (marker.$1 <= timestampUs) return marker.$2;
    }
    return 'unmarked';
  }
}

class FrameTimingProbe {
  static FrameTimingProbe? active;
  final FrameSceneTimeline _scenes = FrameSceneTimeline();
  String _batchScene = 'unmarked';

  /// Use the raw engine vsync timestamp, not callback arrival time. Flutter
  /// delivers FrameTiming asynchronously in batches.
  void markScene(String scene) {
    _scenes.mark(
      SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds,
      scene,
    );
  }
  FrameTimingProbe({required this.log, this.batchSize = 120})
    : assert(batchSize > 0);

  final void Function(String) log;
  final int batchSize;
  final List<FrameTiming> _frames = [];
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    active = this;
    log('[frame-bench-config] variant=$frameBenchmarkVariant');
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    if (identical(active, this)) active = null;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _frames.clear();
  }

  void _flush() {
    if (_frames.isEmpty) return;
    final view = PlatformDispatcher.instance.implicitView;
    log('${FrameTimingSummary(_frames).describe(view?.display.refreshRate)} '
        'variant=$frameBenchmarkVariant scene=$_batchScene '
        'firstFrameUs=${_frames.first.timestampInMicroseconds(FramePhase.vsyncStart)} '
        'lastFrameUs=${_frames.last.timestampInMicroseconds(FramePhase.vsyncStart)}');
    _frames.clear();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final frame in timings) {
      final scene = _scenes.sceneAt(
        frame.timestampInMicroseconds(FramePhase.vsyncStart),
      );
      if (scene != _batchScene) {
        _flush();
        _batchScene = scene;
      }
      _frames.add(frame);
      if (_frames.length >= batchSize) _flush();
    }
  }
}

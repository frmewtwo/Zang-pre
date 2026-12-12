import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/ui/frame_timing_probe.dart';

FrameTiming frame(int build, int raster) => FrameTiming(
  vsyncStart: 0,
  buildStart: 1000,
  buildFinish: 1000 + build,
  rasterStart: 1000 + build,
  rasterFinish: 1000 + build + raster,
  rasterFinishWallTime: 1000 + build + raster,
);

void main() {
  test('delayed timings use the scene at frame time, not arrival time', () {
    final timeline = FrameSceneTimeline()
      ..mark(100, 'HomeScreen')
      ..mark(200, 'idle')
      ..mark(300, 'SettingsScaffold');
    expect(timeline.sceneAt(99), 'unmarked');
    expect(timeline.sceneAt(100), 'HomeScreen');
    expect(timeline.sceneAt(199), 'HomeScreen');
    expect(timeline.sceneAt(200), 'idle');
    expect(timeline.sceneAt(350), 'SettingsScaffold');
    timeline.mark(300, 'DetailScreen');
    expect(timeline.sceneAt(350), 'DetailScreen');
    timeline.mark(250, 'stale');
    expect(timeline.sceneAt(350), 'DetailScreen');
  });


  test('frame budgets count each overrun once, not combined stage latency', () {
    final summary = FrameTimingSummary([
      frame(4000, 4000),
      frame(6000, 6000),
      frame(9000, 10000),
      frame(18000, 18000),
    ]);
    expect(summary.count, 4);
    expect(summary.overBudget(60), 1);
    expect(summary.overBudget(120), 2);
    expect(FrameTimingSummary.percentileMs(summary.buildUs, 0.5), 6);
    expect(FrameTimingSummary.percentileMs(summary.rasterUs, 0.95), 18);
    expect(summary.describe(120), contains('stageOver120=2/4'));
  });

  test('empty and invalid budgets are safe', () {
    final summary = FrameTimingSummary([]);
    expect(summary.count, 0);
    expect(summary.overBudget(0), 0);
    expect(summary.overBudget(double.nan), 0);
    expect(FrameTimingSummary.percentileMs(summary.buildUs, 0.99), 0);
  });
}

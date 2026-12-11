import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:watch_app/core/hive/safe_box.dart';

/// Project Fluidity experimental toggles (P0.1/P0.2/P0.6-diagnostics).
///
/// Both experiments default OFF: they stay behind a reversible configuration
/// until they are verified on a physical device, because neither a refresh
/// rate nor pointer resampling can be validated in CI/emulator faithfully.
/// Turning either on must never change layout, playback or defaults for
/// anyone who has not opted in.
///
/// Persisted in the same `ui_prefs` Hive box as [AnimationPrefs] so no new
/// store (and no migration) is introduced. Reading is defensive: a missing
/// or unreadable box leaves the safe defaults in place.
class PerformancePrefs {
  PerformancePrefs._();

  static const String boxName = 'ui_prefs';
  static const String _resamplingKey = 'fluidityTouchResampling';
  static const String _diagnosticsKey = 'fluidityFrameDiagnostics';

  /// `GestureBinding.instance.resamplingEnabled` (P0.2). Opt-in experiment.
  static bool touchResamplingEnabled = false;

  /// Frame-timing diagnostics via `SchedulerBinding.addTimingsCallback`
  /// (P0.1/P0.6 measurement). Opt-in; when off, nothing is registered.
  static bool frameDiagnosticsEnabled = false;

  /// Bumped on change so a settings surface can rebuild if it ever shows these.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<Box> _open() async => Hive.isBoxOpen(boxName)
      ? Hive.box(boxName)
      : await openBoxSafely(boxName);

  static Future<void> init() async {
    try {
      final box = await _open();
      touchResamplingEnabled =
          box.get(_resamplingKey, defaultValue: false) as bool;
      frameDiagnosticsEnabled =
          box.get(_diagnosticsKey, defaultValue: false) as bool;
    } catch (_) {
      // Safe defaults already in place; diagnostics are optional.
    }
  }

  static Future<void> setTouchResamplingEnabled(bool value) async {
    touchResamplingEnabled = value;
    revision.value++;
    try {
      await (await _open()).put(_resamplingKey, value);
    } catch (_) {}
  }

  static Future<void> setFrameDiagnosticsEnabled(bool value) async {
    frameDiagnosticsEnabled = value;
    revision.value++;
    try {
      await (await _open()).put(_diagnosticsKey, value);
    } catch (_) {}
  }
}

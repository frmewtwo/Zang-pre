# Scroll performance benchmark

The Scroll performance checks workflow builds a separate ARM64 AOT profile APK after regression tests pass on branch pushes. Download the `zangetsu-arm64-benchmark` artifact from the workflow summary and extract the APK on Android. The package is `com.spyou.watch_app.perf`; it does not replace stable/nightly and has separate app data. The CI APK is debug-signed; installing another CI build may require uninstalling the benchmark first if signatures differ. Discord is disabled in CI as in the existing nightly workflow.

## Repeatable phone-only test

- Use the same phone, OS refresh-rate preference, brightness, temperature, power mode, app settings, glass quality, artwork options, source, account/library and network for comparisons.
- Warm the app and image cache. Start each run from the same screen and avoid screen recording (it can cap refresh or affect GPU load).
- Scroll Home vertically for 20 seconds; scroll Settings categories and a long settings page for 20 seconds; open the same Detail page, scroll the collapsing header and episodes for 20 seconds. Repeat each journey three times. Export app logs from the existing Settings diagnostics.
- Collect baseline logs using the same instrumentation and settings on the comparison revision before making claims about improvements. A CI widget test is not a device benchmark.
- Find `[frame-bench]` lines in the exported log. Each contains 120 rendered frames across whichever screens were active. For screen-specific comparison, perform one journey at a time, note its timestamps and ignore mixed transition batches. Startup/idle and navigation batches are not equivalent to continuous scroll.
- Compare p50/p95/p99 build, raster, total and vsync overhead; count stage overruns against 16.67 ms (60 Hz) and 8.33 ms (120 Hz). The reported display refresh rate is sampled at reporting time and may vary on adaptive panels. Stage overruns are a proxy, not actual presentation misses; use Perfetto/FrameTimeline with a connected device if available.
- Aim for fewer over-budget frames and consistent p95/p99 without changing visuals or features. Do not force the display to 120 Hz or modify the player refresh-rate policy; Android/Flutter own vsync.

Normal app builds do not enable the probe; it is activated only via the explicit Dart define.

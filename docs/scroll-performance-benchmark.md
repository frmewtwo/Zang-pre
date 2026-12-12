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


## Rendering isolation matrix

Four independently installable profile artifacts share the same revision and instrumentation:
- baseline: unchanged renderer and app defaults, package com.spyou.watch_app.perf.
- skia: manifest opts out of Impeller only in its CI checkout, package com.spyou.watch_app.perf.skia. This is experimental: prior builds had black-screen issues. If it fails to render, stop and report it. Verify the actual renderer via logcat when possible; the manifest is a request, not proof.
- flat-dock: conventional navigation dock with its live backdrop filter disabled, package com.spyou.watch_app.perf.flat. To isolate the filter, set the baseline and Skia apps to conventional dock and leave performance mode OFF in all three. Keep header glass and all other settings matched. The flat-dock variant retains navigation and animations.
- minimal: plain Flutter list without normal app bootstrap, package com.spyou.watch_app.perf.minimal. Scroll for 20 seconds repeatedly and use the app-bar Copy button to share the log. Same native host, no glass or artwork.

Do not compare different cold caches, temperatures or settings. Screen labels in frame logs are inferred from the nearest screen/scaffold ancestor of vertical scroll notifications and the raw engine timestamp; boundaries can include one transition frame. Unknown/idle batches are not screen-specific. The summary does not count physical display presentation misses. A black-screen Skia variant or an inconclusive minimal test is a diagnostic result, not permission to change the default renderer.


## Follow-up optimization phases

The four-way diagnostic experiment is complete. Normal branch pushes now build just the baseline benchmark; the full matrix remains available via Run workflow, full_matrix=true. No production renderer change is made.

1. Reduce redundant compositing layers and shader preference listeners while retaining exact animation and widget identity.
2. Batch shelf prefetch work and bound simultaneous speculative decodes across shelves. Visible image loading remains independent, with the same decode dimensions and existing fallback paths. Use native provider dispatch for native covers.
3. Run existing scroll/appearance regressions plus prefetch scheduling tests and produce one ARM64 benchmark. Compare warm, matched scroll journeys for each screen before declaring any improvement. Raster layer costs still require device tracing; no target FPS is guaranteed.

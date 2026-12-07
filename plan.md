# Android Background Downloads Fix — Analysis & Implementation Plan

> **Scope**: Android only (`android/`, Dart Android download stack, and `lib/l10n/`). iOS, macOS, tvOS, and Windows paths remain completely untouched.  
> **Status**: Analysis & Planning only — no source files, Gradle scripts, or manifests have been modified yet.

---

## 1. Root Cause Analysis

Zangetsu currently splits Android downloads across four separate execution paths, and **all four** depend on the Flutter UI isolate or non-resumable background wrappers that Android (especially API 33–35 and OEM skins like ColorOS, MIUI/HyperOS, and OneUI) throttles, suspends, or kills when the app is backgrounded, the screen locks, or the app is swiped from Recents.

### 1.1 HLS (`.m3u8`) Downloads Fail or Reset in `flutter_background_service`

1. **Startup / Stop Race & Background-Start Exception (`lib/core/download/download_manager.dart:841-843`, `lib/core/download/download_service.dart:209-234, 282-315`)**
   - `_startHlsDownload` calls:
     ```dart
     if (!await service.isRunning()) await service.startService();
     service.invoke('download', job);
     ```
     `startService()` only dispatches `startForegroundService()` on Android; it returns **before** the secondary `FlutterEngine` and `downloadServiceOnStart` isolate have finished booting and registered `service.on('download')` (`download_service.dart:282`). The `'download'` message can be dropped in transit.
   - Conversely, when a previous batch finishes, `workerLoop()` (`download_service.dart:213-219`) awaits `service.setAsBackgroundService()` and then calls `service.stopSelf()`. If a new job arrives during that window, `isRunning()` can return `true` for a dying service, causing `startService()` to be skipped and the job to sit unstarted in `.jobs/`.
   - When `enqueueEpisodes` (`download_manager.dart:532-534`) resolves later episodes after the user has already backgrounded the app (or `_recoverBackgroundHlsJobs()` runs at `download_manager.dart:355-388`), calling `service.startService()` with `isForegroundMode: true` (`download_service.dart:41`) from a backgrounded process risks `ForegroundServiceStartNotAllowedException` on Android 12+ (API 31+) / Android 14+ (API 34+).

2. **Zero Segment Checkpointing — Any Drop or Kill Restarts from 0% (`lib/core/download/hls_downloader.dart:69-71, 149-156, 357-381`)**
   - `HlsDownloader.download()` opens `outputPath` with `file.openWrite()` (truncating any existing partial file to 0 bytes) and downloads sequentially from segment `0`.
   - `_fetchBytes()` retries only `_segmentAttempts = 3` times with `_segmentRetryDelay = 400ms` (`400ms + 800ms = 1.2s` total retry window). A brief Wi-Fi ↔ mobile handoff, Doze idle blip, or transient CDN error exceeds 1.2s, sets `failed = true`, **deletes the entire partial `.ts` file** (`hls_downloader.dart:150-152`), and fails the whole episode.
   - If the OS/OEM kills the service mid-download, `restorePendingJobs()` (`download_service.dart:273-280`) restarts the episode from segment 0.

3. **Heavy Memory Churn & Second Dart VM Overhead (`lib/core/download/hls_downloader.dart:72-125, 109-113`, `lib/core/download/download_service.dart:78-88`)**
   - `flutter_background_service` (`pubspec.yaml:154`, `flutter_background_service_android: 6.3.1` in `pubspec.lock:713-720`) spins up a **second FlutterEngine / Dart VM isolate** inside the app process just to run `Dio` HTTP loops.
   - For AES-128 encrypted streams, `HlsDownloader` calls `compute(_decryptSegment, ...)` (`hls_downloader.dart:109-113`), spawning a **new Dart isolate for every single segment** (hundreds to thousands per episode × up to 3 parallel episodes), creating heavy memory/GC pressure that triggers Android's Low Memory Killer (`LMK`) and OEM killers (ColorOS/MIUI) when backgrounded.

4. **HLS Finalization Is Trapped in the UI Isolate (`lib/core/download/download_service.dart:163-183`, `lib/core/download/download_manager.dart:216-240, 859-884, 915-999`)**
   - `downloadServiceOnStart` cannot invoke `TsRemuxer` (`MediaExtractor`/`MediaMuxer`), SAF `DocumentFile`, or `MediaStore`. It deletes the `.jobs/` entry (`download_service.dart:176`), writes `.results/$id.json` with `needsFinalize: true`, and emits `service.invoke('done', ...)`.
   - If the main UI isolate was suspended or killed while backgrounded, the episode remains an unremuxed `.ts` temp file in app-private storage, never enters `finalizing`/`done`, and is never moved to `Downloads/Zangetsu` or the user's SAF folder.
   - `reconcileBackgroundResults()` is only called at app boot (`download_manager.dart:356`) and inside `DownloadsScreen.didChangeAppLifecycleState` (`lib/features/downloads/downloads_screen.dart:74-83`), **not** in `lib/main.dart:706-736`. Returning to Home or Detail leaves completed background HLS jobs unfinalized.

5. **Notification Spam & Unimplemented HLS Pause (`lib/core/download/download_service.dart:99-103, 141-145`, `lib/core/download/download_manager.dart:1330-1341`)**
   - Multiple concurrent `runJob()` workers call un-awaited `setNotif('Downloading $showTitle', '$label · $pct%')` (`download_service.dart:144`) up to 100 times per episode, overwriting each other's text and hitting Android notification rate limits.
   - `DownloadManager.pause()` (`download_manager.dart:1330-1341`) only checks `_tasks[rec.id]` (populated solely for `background_downloader` MP4 tasks at line 782). Calling `pause()` on an HLS download is a silent no-op. Calling `cancel()` only sets an in-memory flag checked between segments (`download_service.dart:147, 301-311`), without aborting active HTTP sockets.

---

### 1.2 Direct MP4/MKV Downloads (`background_downloader`) Lose Queue & Lifecycle State

1. **In-Memory `MemoryTaskQueue` & `_tasks` Map Die on Background/Kill (`lib/core/download/download_manager.dart:97, 111, 138-139, 782-788`)**
   - `_mp4Queue = MemoryTaskQueue()` holds queued direct-file tasks (beyond `parallelDownloads`, default 3) in UI-isolate RAM and relies on Dart stream updates (`dl.updates`) to call `advanceQueue()`. When Android freezes/kills the UI isolate, queued episodes past slot 3 never enqueue into `background_downloader`'s native `WorkManager` workers.
   - `_tasks[rec.id]` is only stored in memory (`download_manager.dart:782`). After an app restart, `_tasks` is empty, so `pause()` (`download_manager.dart:1339-1340`) does nothing and `resume()` (`download_manager.dart:1352-1358`) restarts from scratch via `_resolveAndEnqueue`.

2. **No Startup Reconciliation or Missed-Update Replay (`lib/core/download/download_manager.dart:118-163, 1662-1763`)**
   - `DownloadManager.setup()` configures notifications (`lines 130-135`) and listens to `dl.updates` (`line 136`), but **never** calls `FileDownloader().start()` / `trackTasks()` / `resumeFromBackground()` and never queries persisted tasks on startup.
   - `_finish()` (`lines 1662-1763`) runs in the UI isolate (`_onUpdate` → `TaskStatus.complete`). If the UI isolate is dead when `background_downloader` finishes a file, the completion update and post-download `moveToSharedStorage` / `_moveToVolume` / `_markDone` are missed.

3. **`SystemForegroundService` Missing Explicit `dataSync` Type in Manifest (`android/app/src/main/AndroidManifest.xml:70-103`, `android/app/build.gradle.kts:65-66, 305`)**
   - `targetSdk = flutter.targetSdkVersion` (API 35+ on Flutter `3.44.7` used in `.github/workflows/flutter-check.yml:32` and `nightly.yml:32`).
   - `AndroidManifest.xml` declares `FOREGROUND_SERVICE_DATA_SYNC` (`line 39`), `BackgroundService` (`lines 92-97`), and `.TorrentDownloadService` (`lines 99-102`), but does not explicitly declare `<service android:name="androidx.work.impl.foreground.SystemForegroundService" android:foregroundServiceType="dataSync" tools:node="merge" />` for `WorkManager` (`work-runtime-ktx:2.9.1`).

---

### 1.3 Batch Source Resolution Runs Sequentially in the UI Isolate

- `DownloadManager.enqueueEpisodes()` (`lib/core/download/download_manager.dart:499-535`) writes `DownloadStatus.queued` to Hive, then awaits `for (final rec in pending) { await _resolveAndEnqueue(rec); }` **inside the UI isolate**.
- `_resolveAndEnqueue()` (`lines 599-643`) and `_tryAnotherSource()` (`lines 677-714`) execute provider JS/MethodChannel sweeps sequentially. If the user backgrounds the app or locks the screen before all episodes finish resolving, Android suspends the UI isolate and remaining episodes stay stuck in `queued` or `resolving` forever—neither `HlsDownloadJournal` nor `background_downloader` ever received them, and nothing recovers `queued`/`resolving` Hive records on next launch.

---

### 1.4 Native Android Power, Network, Permissions & API 34/35 Gaps

1. **No `WakeLock` or `WifiLock` Anywhere (`android/app/src/main/AndroidManifest.xml:38`)**
   - `WAKE_LOCK` is declared in `AndroidManifest.xml:38`, but neither `DownloadService`, `TorrentDownloadService`, nor `TorrentDownloadEngine` acquires a `PowerManager.PARTIAL_WAKE_LOCK` or `WifiManager.WifiLock`. When the screen turns off, CPU sleep and Wi-Fi power-save throttle/drop active transfers.

2. **Stale HTTP Sockets on Doze & Network Switches (`lib/core/download/download_service.dart:81-87`)**
   - `DownloadService`'s `Dio` instance uses default `IOHttpClientAdapter` connection pooling with no `ConnectivityManager.NetworkCallback` integration. Switching Wi-Fi ↔ mobile data or waking from Doze leaves half-open TCP sockets stalled for up to `60s` (`receiveTimeout`) per retry before failing.

3. **Android 15 (API 35) `dataSync` 6-Hour Quota / Missing `onTimeout()` (`TorrentDownloadService.kt:19-56`, `AndroidManifest.xml:92-102`)**
   - On Android 15 (API 35+), `foregroundServiceType="dataSync"` is capped at 6 hours per rolling 24-hour window. Neither `TorrentDownloadService` nor `flutter_background_service`'s `BackgroundService` implements `Service.onTimeout(int startId, int fgsType)` to cleanly checkpoint and call `stopSelf()`, risking `ForegroundServiceDidNotStopInTimeException`.
   - `BackgroundService` in `AndroidManifest.xml:95` also has `android:exported="true"`.

4. **Android 13+ `POST_NOTIFICATIONS` Ignored Silently (`lib/core/download/download_manager.dart:486-488, 555-557`)**
   - Both `enqueueEpisodes()` and `enqueueSource()` wrap `Permission.notification.request()` in `try { ... } catch (_) {}` and discard the status. If denied, downloads run without any visible foreground notification, making OEMs even more likely to kill the background work and leaving users with no notification controls or explanation.

5. **Torrent Engine Lifecycle Tied to `MainActivity` (`android/app/src/main/kotlin/com/spyou/watch_app/MainActivity.kt:876`, `TorrentDownloadEngine.kt:34-81`)**
   - `TorrentDownloadEngine` is instantiated inside `MainActivity.configureFlutterEngine` (`MainActivity.kt:876`). Recreating `MainActivity` or attaching a new `FlutterEngine` constructs a duplicate `SessionManager` + `poller` thread and breaks the previous `EventChannel` sink.
   - `TorrentDownloadService.kt:32-50` only displays a static `"Downloading torrents…"` notification with no progress, no actions, and no state snapshot on UI re-attach.

6. **Manga/Novel `ChapterDownloader` Fails Permanently on Background (`lib/core/download/chapter_downloader.dart:19-29, 85-103, 274-288`)**
   - Runs solely in the UI isolate with no foreground service keep-alive. When backgrounded, `DioException` sets `error = 'Network error'` (`line 537`), which causes `resumeInterrupted()` (`line 89`: `if (rec.error != null) continue;`) to skip auto-resuming those chapters on relaunch.

---

## 2. Proposed Android Architecture

### Core Decision: Native Kotlin `DownloadForegroundService` + `NativeDownloadEngine` (Zero New Dependencies)

Move **all Android video download execution, queueing, checkpointing, AES decryption, TS→MP4 remuxing, and MediaStore/SAF publishing** into an **application-scoped Kotlin `NativeDownloadEngine`** hosted by a single **`DownloadForegroundService` (`foregroundServiceType="dataSync"`)**, backed by **`WorkManager`** for crash/kill recovery.

- **No new Dart or Gradle dependencies are required.** Everything needed is already in the project:
  - `com.squareup.okhttp3:okhttp:5.3.2` (already on classpath at `android/app/build.gradle.kts:252`)
  - `androidx.work:work-runtime-ktx:2.9.1` (`android/app/build.gradle.kts:305`)
  - `androidx.documentfile:documentfile:1.0.1` (`android/app/build.gradle.kts:294`)
  - `kotlinx-coroutines-android:1.11.0` (`android/app/build.gradle.kts:221`)
  - `TsRemuxer.kt` (`MediaExtractor` + `MediaMuxer`) & standard `javax.crypto.Cipher` (`AES/CBC/PKCS5Padding`)
- **iOS & Windows stay 100% untouched**: `DownloadManager` only routes through `NativeDownloadClient` when `Platform.isAndroid && !isAppleTv`. `background_downloader` remains in `pubspec.yaml` for iOS/Windows (and `FileDownloader().uri.pickDirectory` / existing non-Android callers). `flutter_background_service` is bypassed on Android.

```mermaid
flowchart TD
    UI["Flutter UI (Detail / Downloads)"] -->|"enqueue / pause / resume / cancel"| DM["Dart DownloadManager (Platform.isAndroid)"]
    DM -->|"1. Bounded resolve (2-3 concurrent) in Hive"| RES["CatalogueRepository / ZMode"]
    DM -->|"2. MethodChannel: com.spyou.watch_app/native_download"| BRIDGE["NativeDownloadBridge (MainActivity / FlutterEngine)"]
    BRIDGE <-->|"attach/detach messenger + getSnapshot()"| ENGINE["NativeDownloadEngine (Application Singleton)"]
    ENGINE <-->|"Persist queue + segment checkpoints"| STORE["DownloadStore (JSON / SQLite in filesDir)"]
    ENGINE -->|"Start/Stop + Progress/Actions"| FGS["DownloadForegroundService (dataSync + WakeLock + WifiLock)"]
    FGS -->|"Direct MP4/MKV (HTTP Range 206)"| DIRECT["DirectNativeDownloader (OkHttp 5.3.2)"]
    FGS -->|"HLS m3u8 (Segment Pool + AES Cipher + Resume)"| HLS["HlsNativeDownloader (OkHttp 5.3.2)"]
    HLS -->|"In-Service Remux"| REMUX["TsRemuxer (MediaExtractor -> MediaMuxer)"]
    DIRECT --> PUB["DownloadStoragePublisher (MediaStore / SAF DocumentFile / Volume / Private)"]
    REMUX --> PUB
    ENGINE -->|"Schedule recovery on kill / onTimeout"| WM["WorkManager: DownloadRecoveryWorker"]
    ENGINE -->|"EventChannel snapshot & live progress"| DM
```

### Key Architectural Pillars

1. **Application-Scoped Singleton Ownership (Detached from `Activity` / `FlutterEngine`)**
   - `NativeDownloadEngine` and `TorrentDownloadEngine` are initialized lazily using `context.applicationContext` (stored as process singletons, **not** owned by `MainActivity`).
   - `MainActivity.configureFlutterEngine` only **attaches** the `BinaryMessenger` to the singletons, and `MainActivity.onDestroy` **detaches** the `BinaryMessenger` without stopping active downloads or creating duplicate `SessionManager`/worker pools on relaunch.

2. **Resumable Native Downloaders (Direct + HLS)**
   - **Direct MP4/MKV (`DirectNativeDownloader`)**:
     - Writes to `<filesDir>/native_downloads/staging/<id>.part`.
     - On resume/retry, sends `Range: bytes=<existingLen>-` (with `If-Range` / `ETag` or `Last-Modified` check). Accepts `206 Partial Content` to append, or falls back cleanly to `200 OK` restart if the server doesn't support ranges.
     - Enforces the `<512 KB` / `text/html` content-guard natively *before* publishing; on guard failure or HTTP error, reports structured failure (`mirror_failed` / `http_4xx`) so Dart can advance fallback mirrors (`_tryNext`) or retry.
   - **HLS (`.m3u8`) (`HlsNativeDownloader`)**:
     - Parses master/media playlists (preserving exact quality selection, `#EXT-X-MAP` fMP4 init segment, `#EXT-X-KEY` AES-128 + explicit/sequence IV, and TS `0x47` decoy-prefix stripping matching `HlsDownloader`).
     - Downloads segments to `<filesDir>/native_downloads/hls/<id>/seg_<index>.bin` (or writes `.part` then renames atomically per segment) and tracks completed indices in `checkpoint.json`.
     - **True Pause & Resume**: Pausing cancels active OkHttp `Call`s immediately while keeping downloaded segment files on disk. Resuming or recovering after an OS kill skips already-completed segments and only fetches missing ones.
     - Once all segments finish, concatenates in order into `.ts` (or `.mp4` for fMP4), calls `TsRemuxer.remux()` directly inside the service background thread, fetches/exports subtitle sidecars (or finalizes them alongside), publishes to the target destination (`Private`, `DetectedVolume`, `SAF content://`, or `MediaStore Downloads/Zangetsu`), and deletes staging files.

3. **Single Coordinated `DownloadForegroundService` (`dataSync`)**
   - Holds `PowerManager.PARTIAL_WAKE_LOCK` (ref-counted, safety timeout) and `WifiManager.WifiLock` (`WIFI_MODE_FULL_LOW_LATENCY` on API 29+ / `WIFI_MODE_FULL_HIGH_PERF` below) **only** while at least one task is actively transferring.
   - Registers a `ConnectivityManager.NetworkCallback`: when connectivity drops, active tasks enter a waiting/reconnecting backoff state instead of immediately exhausting retries; when connectivity returns or switches (Wi-Fi ↔ cellular), OkHttp's `ConnectionPool.evictAll()` clears stale sockets and transfers resume immediately.
   - Implements `Service.onTimeout(int startId, int fgsType)` (Android 15 API 35): flushes checkpoints, pauses active tasks or hands off to `WorkManager`, releases WakeLock/WifiLock, and calls `stopSelf()`.
   - Exposes a lightweight **Chapter Keep-Alive lease** (`acquireChapterKeepAlive` / `releaseChapterKeepAlive`) so `ChapterDownloader` batches also keep the app process alive in the background with a throttled `"Downloading chapters… X/Y"` notification.

4. **Single Throttled Notification with Native Controls**
   - Channel `zangetsu_downloads` (`IMPORTANCE_LOW`, `setShowBadge(false)`, `setOnlyAlertOnce(true)`).
   - Fixed ongoing notification ID (`4200`) updated at most once every `500ms` (or on state transitions):
     - Shows active title, episode, percentage, and queue count (e.g., `"Show Title · E1 · 62% (+4 queued)"`), with `Progress` bar.
     - Actions via `DownloadActionReceiver` (`PendingIntent.FLAG_IMMUTABLE`): **Pause All / Resume All** and **Cancel All**.
     - Tap opens `MainActivity` with an intent extra to navigate to Downloads.
   - Posts a separate summary notification (`zangetsu_downloads_complete`, `IMPORTANCE_DEFAULT`, non-ongoing) when a download finishes or fails while backgrounded, and tears down the foreground service immediately when active count hits 0.

5. **Re-Attach Snapshot & Zero-Duplication Sync**
   - Every record uses the deterministic ID `safe("${sourceId}_${showId}_${episodeId}")`.
   - `NativeDownloadEngine` maintains authoritative native state (`queued`, `downloading`, `paused`, `finalizing`, `done`, `failed`, `canceled`) in `DownloadStore` on disk.
   - On `DownloadManager.setup()` and `AppLifecycleState.resumed` (`main.dart` + `DownloadsScreen`), Dart calls `NativeDownloadClient.getSnapshot()` and reconciles Hive + UI state atomically—no duplicate jobs, no lost completions, and live progress resumes immediately on relaunch.

---

## 3. File-by-File Change Plan (Android-Only)

### 3.1 Android Manifest, Gradle & ProGuard

| File | Change |
| :--- | :--- |
| `android/app/src/main/AndroidManifest.xml` | 1. Declare `.download.DownloadForegroundService` with `android:exported="false"`, `android:stopWithTask="false"`, `android:foregroundServiceType="dataSync"`.<br>2. Declare `.download.DownloadActionReceiver` (`android:exported="false"`) for Pause/Resume/Cancel notification actions.<br>3. Add `<service android:name="androidx.work.impl.foreground.SystemForegroundService" android:foregroundServiceType="dataSync" tools:node="merge" />` so any WorkManager foreground work has explicit `dataSync` type.<br>4. Change `BackgroundService` `android:exported="true"` (line 95) to `false` or remove/keep minimal if unused on Android.<br>5. Keep existing `WAKE_LOCK`, `POST_NOTIFICATIONS`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `ACCESS_NETWORK_STATE`. |
| `android/app/build.gradle.kts` | Change `compileOnly("com.squareup.okhttp3:okhttp:5.3.2")` (line 252) to `implementation("com.squareup.okhttp3:okhttp:5.3.2")` (same resolved version `5.3.2`) so `app` explicitly declares the OkHttp dependency used by native downloaders. Keep `minSdk`, `compileSdk`, `targetSdk`, `isMinifyEnabled = false`. |
| `android/app/proguard-rules.pro` | Add `-keep` rules for `com.spyou.watch_app.download.**`, `DownloadForegroundService`, `DownloadActionReceiver`, `DownloadRecoveryWorker`, `TorrentDownloadService`, `TorrentDownloadEngine`, and `androidx.work.**` (`ListenableWorker` subclasses). |

### 3.2 Native Android Kotlin Files (`android/app/src/main/kotlin/com/spyou/watch_app/`)

| File | Status | Responsibility |
| :--- | :--- | :--- |
| `download/DownloadStore.kt` | **NEW** | Thread-safe atomic JSON persistence (`filesDir/native_downloads/jobs.json`) for queued/active/paused/completed native jobs, destination config (`private`, `volume`, `safTree`, `publicDownloads`), custom headers, and per-job HLS checkpoints. |
| `download/DownloadNotificationHelper.kt` | **NEW** | Manages `zangetsu_downloads` (ongoing, `IMPORTANCE_LOW`) and `zangetsu_downloads_done` (`IMPORTANCE_DEFAULT`) channels, throttled (`>=500ms`) notification builds, Pause/Resume/Cancel `PendingIntent` actions, and chapter keep-alive text. |
| `download/DownloadActionReceiver.kt` | **NEW** | `BroadcastReceiver` handling notification action intents (`ACTION_PAUSE_ALL`, `ACTION_RESUME_ALL`, `ACTION_CANCEL_ALL`) directly against `NativeDownloadEngine` without needing `MainActivity`. |
| `download/DownloadStoragePublisher.kt` | **NEW** | Publishes finished files natively from any background thread: `MediaStore.Downloads` (API 29+) / `Environment.DIRECTORY_DOWNLOADS` (API <29), SAF `DocumentFile.fromTreeUri`, detected drive copy, and private storage retention; also exports `.vtt`→`.srt` subtitle sidecars beside public files. |
| `download/DirectNativeDownloader.kt` | **NEW** | Resumable OkHttp 5.3.2 downloader (`Range: bytes=<offset>-`, `206` append, retry with exponential backoff + network wait, `<512 KB` / `text/html` content-guard, custom headers `User-Agent`/`Referer`/`Cookie`). |
| `download/HlsNativeDownloader.kt` | **NEW** | Resumable OkHttp 5.3.2 HLS downloader: master/media playlist resolution, variant height matching, `#EXT-X-MAP` fMP4 init, native `Cipher` AES-128-CBC decryption, MPEG-TS `0x47` decoy stripping, per-segment staging + `checkpoint.json` resume, ordered merge, and `TsRemuxer.remux()` invocation. |
| `download/NativeDownloadEngine.kt` | **NEW** | Process-level singleton (`object` / `getInstance(appContext)`). Owns bounded coroutine/executor worker pool (`parallelDownloads`), `ConnectivityManager.NetworkCallback` (evicts stale OkHttp sockets on network switch), `PowerManager.WakeLock` + `WifiManager.WifiLock` lifecycle, chapter keep-alive leases, and `EventSink` streaming + `getSnapshot()`. |
| `download/DownloadForegroundService.kt` | **NEW** | `Service` hosting `startForeground(NOTI_ID, notif, FOREGROUND_SERVICE_TYPE_DATA_SYNC)` on API 34+, `START_STICKY`, clean teardown when queue empties, `onTaskRemoved` recovery scheduling, and API 35 `onTimeout(startId, fgsType)` checkpoint + `stopSelf()`. |
| `download/DownloadRecoveryWorker.kt` | **NEW** | `WorkManager` `CoroutineWorker` scheduled when jobs are active/interrupted (`NetworkType.CONNECTED`); restarts `NativeDownloadEngine` / promotes to foreground service if pending jobs survived process kill. |
| `download/NativeDownloadBridge.kt` | **NEW** | Wires `MethodChannel("com.spyou.watch_app/native_download")` (`enqueueDirect`, `enqueueHls`, `pause`, `resume`, `cancel`, `retry`, `pauseAll`, `resumeAll`, `cancelAll`, `setLimits`, `getSnapshot`, `acknowledgeFinished`, `acquireChapterKeepAlive`, `releaseChapterKeepAlive`) and `EventChannel("com.spyou.watch_app/native_download/events")` to `NativeDownloadEngine`. |
| `TorrentDownloadEngine.kt` | **MODIFY** | Convert to application-scoped singleton (`getInstance(context)`) with `attachMessenger(messenger)` / `detachMessenger()`, add `getSnapshot()` method on `com.spyou.watch_app/torrent_download`, and persist terminal states until Dart acknowledges so completions during UI kill are never lost. |
| `TorrentDownloadService.kt` | **MODIFY** | Add `PARTIAL_WAKE_LOCK` + `WifiLock` while active, implement API 35 `onTimeout(startId, fgsType)`, and surface aggregate progress/pause-cancel actions on its notification. |
| `MainActivity.kt` | **MODIFY** | 1. Attach/detach `NativeDownloadBridge` and `TorrentDownloadEngine.getInstance(applicationContext)` in `configureFlutterEngine` / `onDestroy`.<br>2. Add `isIgnoringBatteryOptimizations` and `openBatteryOptimizationSettings` methods on `com.spyou.watch_app/device` (using `Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` / OEM info without Play-restricted permissions).<br>3. Handle deep-link intent extra from download notification tap to open Downloads tab. |

### 3.3 Dart Changes (`lib/`, Android-Guarded)

| File | Change |
| :--- | :--- |
| `lib/core/download/native_download_client.dart` | **NEW**. Typed wrapper over `com.spyou.watch_app/native_download` and its `EventChannel` (`NativeDownloadEvent`, `NativeDownloadSnapshot`, `enqueueDirect`, `enqueueHls`, `pause`, `resume`, `cancel`, `setLimits`, `getSnapshot`, `acknowledge`, `acquireChapterKeepAlive`, `releaseChapterKeepAlive`). |
| `lib/core/download/download_manager.dart` | 1. Gate on `final bool _useNativeAndroid = !kIsWeb && Platform.isAndroid && !isAppleTv;` (leaves iOS/Windows on `background_downloader` + `DownloadService`).<br>2. In `setup()`: skip `FileDownloader` queue/notifications and `DownloadService` on Android; attach `NativeDownloadClient.events()` and run `reconcileWithNative()` (`getSnapshot()` + resume any unresolved `queued`/`resolving` Hive records).<br>3. In `enqueueEpisodes()`: resolve with bounded concurrency (e.g., 3 concurrent `_repo.sources` calls) while holding a brief native keep-alive lease so batch resolution doesn't stall if the user backgrounds immediately; recover un-resolved `queued`/`resolving` records on restart.<br>4. In `_enqueueTaskFor()`: on Android, dispatch direct MP4/MKV and HLS jobs (including destination mode, SAF URI / volume path, headers, `parallelDownloads`, `connectionsPerDownload`, and subtitle URLs) to `NativeDownloadClient`.<br>5. In `pause()`, `resume()`, `cancel()`, `retry()`, `delete()`, `setParallel()`: route Android direct **and** HLS records through `NativeDownloadClient` (fixing silent-no-op HLS pause and post-restart MP4 pause/resume).<br>6. Add `ensureNotificationPermission()` returning structured permission state (`granted` / `denied` / `permanentlyDenied`) instead of swallowing `Permission.notification.request()`. |
| `lib/core/download/chapter_downloader.dart` | On Android, acquire `NativeDownloadClient.acquireChapterKeepAlive(count)` while `_queue`/`_live` is non-empty and release on drain; tag background-interrupted `DioException`s (`connectionTimeout` / `connectionError` / `receiveTimeout` when app is not resumed) as resumable (`interrupted = true` / `error: null`) so `resumeInterrupted()` automatically picks up interrupted batches. |
| `lib/main.dart` | In `didChangeAppLifecycleState(AppLifecycleState.resumed)` (`lines 708-729`), call `unawaited(sl<DownloadManager>().reconcileOnResume())` so live/completed native downloads sync immediately regardless of which route is visible. |
| `lib/features/detail/detail_screen.dart` & `lib/features/detail/detail_screen_tv.dart` | Check notification permission result before starting downloads on Android 13+; if denied, show a non-blocking snackbar/banner with an action to open App Notification Settings (`openAppSettings()`). |
| `lib/features/downloads/downloads_screen.dart` | Add an optional dismissible Android banner when `!isIgnoringBatteryOptimizations` on aggressive OEMs (or when notifications are disabled), linking directly to Android Battery Optimization Settings; keep `reconcileOnResume()` on resume. |

### 3.4 Localization (`lib/l10n/` — All 12 ARB Files + Codegen)

Add new user-facing keys to **`lib/l10n/app_en.arb`** and translate them across **all 11 other ARB files** (`app_ar.arb`, `app_de.arb`, `app_es.arb`, `app_fr.arb`, `app_id.arb`, `app_it.arb`, `app_ja.arb`, `app_pt.arb`, `app_tr.arb`, `app_zh.arb`, `app_zh_TW.arb`), then regenerate `app_localizations*.dart` with `flutter gen-l10n`:
- `downloadNotifPermissionTitle` / `downloadNotifPermissionBody` / `openSettingsAction`: Rationale when Android 13+ `POST_NOTIFICATIONS` is denied so background progress notifications can appear.
- `batteryOptimizationBannerTitle` / `batteryOptimizationBannerBody` / `disableBatteryOptimizationAction`: Optional dismissible tip for OEM battery savers (ColorOS/MIUI/OneUI) pausing background downloads.
- `downloadWaitingForNetwork`: Status label when paused/waiting on `ConnectivityManager` loss during a network switch.
- `downloadNotificationPaused` / `downloadNotificationCompleted` / `downloadNotificationFailed`: Summary strings if surfaced/configured from Dart.

Update `test/l10n/` (new or extended parity test mirroring `test/l10n/nuvio_l10n_parity_test.dart`) to assert all 12 ARB files define every new key with matching placeholders.

---

## 4. Edge Cases & Reliability Checklist

- **Screen Off / Doze Mode / Aggressive OEM Battery Savers (ColorOS/Oplus, Xiaomi MIUI/HyperOS, Samsung OneUI)**:
  - `DownloadForegroundService` runs a single native Kotlin `FOREGROUND_SERVICE_DATA_SYNC` (avoiding the ~40–80 MB secondary FlutterEngine RAM target that OEMs kill first).
  - Holds `PARTIAL_WAKE_LOCK` + `WifiLock` only while active transfers run; releases immediately on pause/drain.
  - Exposes a one-tap `"Allow background activity"` banner in `DownloadsScreen` pointing to `Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` when `PowerManager.isIgnoringBatteryOptimizations()` is `false`.
  - `DownloadRecoveryWorker` (`WorkManager`) re-triggers unfinished persisted jobs if an OEM force-stops the service anyway.
- **Android 13+ (`POST_NOTIFICATIONS`) Denied vs. Granted**:
  - `enqueueEpisodes` / `enqueueSource` checks `Permission.notification.status` and requests once cleanly; if denied or permanently denied, downloads still run via `DownloadForegroundService` (Android allows FGS execution even when notifications are muted, though hidden from shade) while surfacing an in-app prompt with `"Open Settings"` so the user understands why no progress notification is visible.
- **Android 14/15 `dataSync` Foreground Service Rules & Clean Teardown**:
  - `AndroidManifest.xml` declares `FOREGROUND_SERVICE_DATA_SYNC` and `android:foregroundServiceType="dataSync"` on `DownloadForegroundService`, `TorrentDownloadService`, and merged `SystemForegroundService`.
  - `startForeground(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)` called on API 34+.
  - `onTimeout(startId, fgsType)` implemented on API 35+: saves exact byte/segment checkpoints, pauses active work, schedules `WorkManager` continuation if appropriate, releases locks, and calls `stopSelf()` before the system grace window expires.
  - When active + queued count reaches `0`, locks are released, final completion notification is posted on the separate non-ongoing channel, and `stopForeground(STOP_FOREGROUND_REMOVE)` + `stopSelf()` run immediately so the 6-hour/24h `dataSync` budget is never wasted.
- **Pause / Resume / Cancel / Retry / Network Switch (Wi-Fi ↔ Mobile Data)**:
  - **Direct**: Pause cancels active `OkHttp` `Call` keeping `.part` file; Resume sends `Range: bytes=<len>-` (`206` append or clean restart if server returns `200`).
  - **HLS**: Pause cancels active segment `Call`s keeping `seg_*.bin` + `checkpoint.json`; Resume skips finished segments.
  - **Cancel**: Cancels active `Call`s, removes from `DownloadStore`, deletes staging/partial files, and decrements active count.
  - **Network Switch**: `ConnectivityManager.NetworkCallback` detects loss (`waiting_for_network` status without burning retry budget) and reconnect/capability change; `okHttpClient.connectionPool.evictAll()` clears dead sockets so transfers resume within seconds instead of hanging 60s+.
- **Reopening the App Mid-Download (Live Sync Without Duplicates)**:
  - `MainActivity` attaches to the existing `NativeDownloadEngine` / `TorrentDownloadEngine` singletons—never creates a second engine or re-enqueues running jobs.
  - `DownloadManager` calls `getSnapshot()` on `setup()` and `AppLifecycleState.resumed` (`main.dart` + `DownloadsScreen`), immediately reconciling progress, status, and completed file paths keyed by deterministic `rec.id`.
  - `enqueueEpisodes` skips any record whose status is already `done` or `isActive` (`download_manager.dart:504-507`), and `NativeDownloadEngine.enqueue*` deduplicates by `id`.
- **Header-Gated `.m3u8` / `.mp4` / `.mkv` Streams**:
  - Full `Map<String, String>` headers (`User-Agent`, `Referer`, `Origin`, `Cookie`, etc.) are persisted in `DownloadStore` per job and attached by `OkHttp` to:
    1. Direct `.mp4`/`.mkv` requests (including across redirects where host matches or via explicit header preservation),
    2. HLS master playlist, media playlist, `#EXT-X-MAP` init segment, `#EXT-X-KEY` AES key URI, and every media segment,
    3. Sidecar subtitle and HLS VTT rendition requests.
  - Note: If a signed/expiring CDN token expires after a multi-hour pause, HTTP `403`/`410` triggers Dart's `_tryNext` / re-resolve (`Retry`) path cleanly rather than deleting valid partial work prematurely.

---

## 5. Testing & Verification Plan

### 5.1 Automated Tests (CI & Local)

1. **Static Analysis & Codegen**:
   - `flutter gen-l10n`
   - `flutter analyze` (0 errors, 0 new warnings)
2. **Dart Unit & Widget Tests (`flutter test`)**:
   - Mock `NativeDownloadClient` (`MethodChannel` / `EventChannel`) tests for `DownloadManager`:
     - Batch enqueue bounded resolution + recovery of interrupted `queued`/`resolving` records on restart.
     - Pause / resume / cancel / retry routing for **both** Direct and HLS records on Android.
     - Snapshot reconciliation on `setup()` and `AppLifecycleState.resumed` (no duplicate jobs; offline-completed records marked `done` with `filePath`).
     - Fallback mirror progression (`_tryNext`) when native reports mirror failure / HTML stub.
     - Android notification permission denied rationale callback.
   - `ChapterDownloader` tests verifying keep-alive lease acquire/release and auto-resumption after background network interruption.
   - Existing download tests (`test/core/download/*`, `test/download/*`) remain passing.
   - `test/l10n/` parity test verifying all 12 ARB files contain all new download/permission/battery keys with matching placeholders.
3. **Android Kotlin JVM / Robolectric Unit Tests (`./gradlew testDebugUnitTest`)**:
   - `DirectNativeDownloaderTest` (MockWebServer): `Range` 206 resume from `.part` offset, `200` fallback when `Range` ignored, `<512 KB` / `text/html` content-guard rejection, custom `User-Agent`/`Referer` header forwarding.
   - `HlsNativeDownloaderTest` (MockWebServer): AES-128-CBC decryption, fMP4 `#EXT-X-MAP`, TS `0x47` sync strip, mid-stream cancel/pause checkpointing + resume skipping already-downloaded segments.
   - `DownloadStoreTest`: Atomic persistence & reload of pending/paused/completed jobs.
   - `DownloadForegroundServiceTest` (Robolectric): `startForeground` with `FOREGROUND_SERVICE_TYPE_DATA_SYNC`, `onTimeout` clean checkpoint + `stopSelf()`, and queue-drain teardown.

### 5.2 Manual Android Release-APK Test Matrix (via `nightly.yml` CI Artifact)

Build via GitHub Actions `.github/workflows/nightly.yml` (or release workflow) and verify on physical Android 13–15 devices (including at least one aggressive OEM device such as ColorOS/OnePlus/Realme, MIUI/HyperOS, or OneUI):

| Scenario | Steps | Expected Result |
| :--- | :--- | :--- |
| **1. Backgrounding (Direct MP4/MKV)** | Start 3+ episode MP4 batch → switch to another app for 5+ mins. | Foreground notification shows live aggregate progress; all queued episodes advance & finish into `Downloads/Zangetsu` (or picked SAF/volume folder). |
| **2. Screen Lock / Doze (HLS `.m3u8`)** | Start 1080p AES-encrypted HLS episode → lock screen for 5+ mins. | Download completes without resetting to 0%; remuxes natively to seekable `.mp4`; completion notification appears; subtitles sidecar saved. |
| **3. Swipe App from Recents** | Start HLS + Direct downloads → swipe Zangetsu away from Recents → wait 2 mins → relaunch. | Service/WorkManager continues or recovers from exact segment/byte checkpoint; UI re-attaches with live progress and zero duplicate jobs. |
| **4. Network Switch Mid-Download** | Start HLS & MP4 on Wi-Fi → toggle Wi-Fi off (switch to mobile data) → toggle back after 15s. | Notification/UI briefly waits for network, then resumes from checkpoint without losing progress. |
| **5. Notification Controls** | Tap **Pause All**, then **Resume All**, then **Cancel All** from the Android notification shade while app is closed. | Transfers stop/resume/clean up staging files immediately; service stops and notification dismisses on cancel/empty. |
| **6. Android 13+ Permission Denied** | Deny notification permission → tap Download. | Download still executes; rationale snackbar/banner offers `"Open Settings"` to enable notifications. |
| **7. Manga Batch Backgrounding** | Queue 50+ manga chapters → lock screen for 3 mins → return. | Keep-alive notification prevents UI-isolate freeze; chapters complete or auto-resume cleanly. |
| **8. Header-Gated Streams** | Download a `Referer`/`User-Agent`-locked `.m3u8` and `.mp4` while backgrounded. | Custom headers are forwarded on playlist, AES key, and every segment; playback works offline. |

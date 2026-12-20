## 0.1.3

### Features
- Added `getAppInfo(packageName, {includeIcons = true})` to fetch a single package directly via `PackageManager.getPackageInfo(...)` without scanning all installed packages.
- Added `getAppsByPackages(packageNames, {includeIcons = true})` to fetch multiple packages in one batched call with deduplication, cache reuse, bitmap pooling, and safe skipping of missing/invisible packages.
- Neither method mutates `InstalledApps.listApps` or related static lists.

### Docs & Tests
- Updated `README.md` with `getAppInfo` and `getAppsByPackages` usage examples.
- Added Dart and Kotlin Robolectric tests covering empty input, single/batch fetch, deduplication, cache reuse, missing packages, and ensuring `getInstalledPackages` is never called.

## 0.1.2

### Features
- Added optional `includeIcons` parameter (default `true`) to `getInstalledApps()` for metadata-only scans.
- Added `clearNativeCache()` to force a fresh native rebuild when needed.
- Added real-time `onPackageChanged` stream (`PackageChangeEvent` / `PackageChangeType`) backed by `LauncherApps.Callback` and an `EventChannel`, requiring no extra permissions or manifest changes.

### Performance
- Added native `(packageName, lastUpdateTime)` cache with synchronous fast-path for cache hits and pre-built result maps.
- Added per-scan `Bitmap` pooling and pre-sized `ByteArrayOutputStream(4096)` for WebP icon compression.
- Added single-flight request deduplication in Dart for concurrent `getInstalledApps()` calls.
- Added automatic per-package native cache invalidation via `LauncherApps.Callback`.

### Fixes & Docs
- Fixed `clearList()` to also clear `InstalledApps.listAppsPackages`.
- Guarded against `null` platform channel responses in Dart.
- Updated `README.md` with setup guides (`<queries>` vs `QUERY_ALL_PACKAGES`), usage examples, and model references.

## 0.1.0

### Performance
- **Semaphore-bounded concurrency.** Each app is processed in its own
  coroutine with a `Semaphore(numCores)` guard, replacing the previous
  "chunk by `numCores * 2`, dispatch all at once" strategy. Prevents
  oversubscribing the CPU pool and eliminates GC storms on devices with
  200+ installed apps.
- **Downscale icons to 144 px** instead of using the drawable's intrinsic
  size (often 512×512 on adaptive-icon devices). Per-icon bitmap memory
  drops from ~1 MB to ~80 KB — a 12× reduction.
- **Encode icons as WEBP @ 85** instead of PNG @ 100. 5–10× faster to
  compress, smaller output, visually identical for icon artwork.
- **Split dispatchers per workload:** APK reads (`loadLabel`, `loadIcon`)
  run on `Dispatchers.IO`; the CPU-bound render/compress phase runs on
  `Dispatchers.Default`.

### Reliability
- Plugin owns a long-lived `CoroutineScope(SupervisorJob + Dispatchers.Default)`
  instead of spawning a new scope per call. No more leaked Jobs.
- Per-app failures are logged (`Log.w`) and skipped, instead of being
  silently swallowed.
- Icon bitmap is always recycled via `try/finally`.
- `getInstalledApps` reports method-channel errors on the Dart side via
  `result.error(...)` instead of silently dropping.

### Compatibility
- `WEBP_LOSSY` on API 30+, falls back to the deprecated lossy `WEBP` for
  API 21–29. No min-SDK bump required.

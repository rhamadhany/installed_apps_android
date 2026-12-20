# installed_apps_android

High-performance Flutter plugin for listing installed Android applications with caching, pooled WebP icon encoding, single-flight request deduplication, and real-time package change events.

## Features

- **Fast native cache with automatic invalidation**: Caches app metadata and downscaled WebP icons (`144×144`, quality `85`) keyed by `(packageName, lastUpdateTime)` with a synchronous fast-path for cache hits.
- **Per-scan Bitmap pooling**: Reuses `ARGB_8888` bitmaps during cold scans and recycles them in `finally` to minimize heap churn.
- **Optional icon loading**: Pass `includeIcons: false` to fetch metadata only when icons are not needed (defaults to `true`).
- **Single-flight deduplication**: Concurrent `getInstalledApps()` calls with the same `includeIcons` flag share a single platform channel invocation.
- **Real-time package change stream**: Uses Android `LauncherApps.Callback` (API 21+) to invalidate changed packages automatically and expose `onPackageChanged` via an `EventChannel` — with **no extra permissions** required.
- **No forced manifest permissions**: The plugin's `AndroidManifest.xml` intentionally omits `QUERY_ALL_PACKAGES` and `<queries>` so each host app controls its own package visibility scope for Google Play compliance.

## Android Setup (Package Visibility)

Add **one** of the following to your **app's** `android/app/src/main/AndroidManifest.xml` (do not put this inside the plugin manifest):

### Option 1: Launcher apps only (Play Console friendly, recommended)

Use `<queries>` if your app only needs launchable apps (apps with a `MAIN`/`LAUNCHER` activity). Both `getInstalledApps()` and `onPackageChanged` work with this configuration:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <queries>
        <intent>
            <action android:name="android.intent.action.MAIN" />
            <category android:name="android.intent.category.LAUNCHER" />
        </intent>
    </queries>
    <application ... />
</manifest>
```

### Option 2: All installed packages

Only use `QUERY_ALL_PACKAGES` if your app qualifies under Google Play's policy:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES" />
    <application ... />
</manifest>
```

## Usage

### List installed apps

```dart
import 'package:installed_apps_android/installed_apps.dart';

// Default: includes icons and uses native cache + isolate parsing
final apps = await InstalledApps.instance.getInstalledApps();

// Exclude specific package names
final filtered = await InstalledApps.instance.getInstalledApps([
  'com.example.hidden',
]);

// Metadata only (skip icon loading/encoding)
final metadataOnly = await InstalledApps.instance.getInstalledApps(
  const [],
  false,
);
```

After calling `getInstalledApps()`, the plugin also updates its static lists:

- `InstalledApps.listApps` (sorted by `name`)
- `InstalledApps.userApps`
- `InstalledApps.systemApps`
- `InstalledApps.listAppsPackages`

### Fetch single or specific packages

Fetch one or multiple packages directly via `PackageManager.getPackageInfo(...)` without scanning all installed apps. Missing or invisible packages return `null` (or are skipped) and static lists are not mutated:

```dart
// Single package (returns AppInfo?)
final info = await InstalledApps.instance.getAppInfo('com.example.app');

// Multiple packages (returns List<AppInfo>, deduplicated)
final batch = await InstalledApps.instance.getAppsByPackages(
  ['com.example.app1', 'com.example.app2'],
  includeIcons: true,
);
```

### Listen for package changes (optional)

`onPackageChanged` is lazy — if you never subscribe to it, the `EventChannel` is never opened and there is zero streaming overhead. Native cache invalidation still runs automatically in the background.

Android may emit both `added` and `changed` back-to-back during a new install, so a short debounce is recommended before refreshing your UI:

```dart
import 'dart:async';
import 'package:installed_apps_android/installed_apps.dart';

Timer? _debounce;
final sub = InstalledApps.instance.onPackageChanged.listen((event) {
  // event.type: PackageChangeType.added | removed | changed
  // event.packageName: affected package name
  _debounce?.cancel();
  _debounce = Timer(const Duration(milliseconds: 250), () {
    InstalledApps.instance.getInstalledApps();
  });
});

// Always cancel on dispose / onClose:
_debounce?.cancel();
await sub.cancel();
```

### Clear caches

```dart
// Clear Dart static lists (listApps, userApps, systemApps, listAppsPackages)
InstalledApps.instance.clearList();

// Force next scan to rebuild native cache and reload icons
await InstalledApps.instance.clearNativeCache();
```

## Models

### `AppInfo`

| Field | Type | Description |
| :--- | :--- | :--- |
| `name` | `String` | Display label |
| `packageName` | `String` | Android package name |
| `icon` | `Uint8List` | WebP icon bytes (empty when `includeIcons: false`) |
| `isSystem` | `bool` | `true` for system apps (`FLAG_SYSTEM`) |
| `versionName` | `String` | App version name |
| `versionCode` | `int` | Long version code |
| `installTime` | `int` | First install timestamp (ms) |
| `lastUpdateTime` | `int` | Last update timestamp (ms) |
| `isInstalled` | `bool` | Installation state flag (defaults to `true` from `fromJson`) |

### `PackageChangeEvent`

| Field | Type | Description |
| :--- | :--- | :--- |
| `type` | `PackageChangeType` | `added`, `removed`, or `changed` |
| `packageName` | `String` | Package name reported by `LauncherApps.Callback` |

## Testing

```bash
# Dart unit, smoke, and stress tests
flutter test --no-pub

# Android Kotlin Robolectric unit & stress tests
cd example/android && ./gradlew :installed_apps_android:testDebugUnitTest
```

Real-device integration tests are located in `example/integration_test/`:
- `installed_apps_stress_test.dart`
- `package_change_listener_test.dart`

part of "installed_apps.dart";

mixin _InstalledAppsImpl implements _InstalledAppsPlatforms {
  Future<List<dynamic>?>? _inFlightWithIcons;
  Future<List<dynamic>?>? _inFlightWithoutIcons;
  Stream<PackageChangeEvent>? _packageChangesStream;

  /// Stream of package additions, removals, and changes reported by Android
  /// `LauncherApps.Callback` without requiring `QUERY_ALL_PACKAGES`.
  Stream<PackageChangeEvent> get onPackageChanged =>
      _packageChangesStream ??= watchPackageChanges();

  Future<List<AppInfo>> getInstalledApps([
    List<String> excludes = const [],
    bool includeIcons = true,
  ]) async {
    final result = await _fetchRawSingleFlight(includeIcons: includeIcons);

    if (result == null || result.isEmpty) {
      InstalledApps.listApps = [];
      InstalledApps.systemApps = [];
      InstalledApps.userApps = [];
      InstalledApps.listAppsPackages = [];
      return InstalledApps.listApps;
    }

    final processed = includeIcons
        ? await Isolate.run(() => processAppsInIsolate((result, excludes)))
        : await processAppsInIsolate((result, excludes));

    InstalledApps.listApps = processed.apps;
    InstalledApps.systemApps = processed.system;
    InstalledApps.userApps = processed.user;
    InstalledApps.listAppsPackages = processed.packages;

    return InstalledApps.listApps;
  }

  /// Fetches metadata (and optionally icons) for a single installed package
  /// without scanning all packages via `getInstalledPackages`.
  ///
  /// Returns `null` if the package is not installed or not visible.
  /// Does not mutate [InstalledApps.listApps] and related static lists.
  Future<AppInfo?> getAppInfo(
    String packageName, {
    bool includeIcons = true,
  }) async {
    if (packageName.isEmpty) return null;
    final apps = await getAppsByPackages(
      [packageName],
      includeIcons: includeIcons,
    );
    return apps.isEmpty ? null : apps.first;
  }

  /// Fetches metadata (and optionally icons) for one or more specific packages
  /// without scanning all packages via `getInstalledPackages`.
  ///
  /// Missing or invisible packages are skipped silently.
  /// Does not mutate [InstalledApps.listApps] and related static lists.
  Future<List<AppInfo>> getAppsByPackages(
    List<String> packageNames, {
    bool includeIcons = true,
  }) async {
    final uniquePackages =
        packageNames.where((pkg) => pkg.isNotEmpty).toSet().toList();
    if (uniquePackages.isEmpty) return const [];

    final result = await invokeGetAppsByPackages(
      uniquePackages,
      includeIcons: includeIcons,
    );
    if (result == null || result.isEmpty) return const [];

    return result
        .whereType<Map>()
        .map((e) => AppInfo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<dynamic>?> _fetchRawSingleFlight({
    required bool includeIcons,
  }) {
    final existing =
        includeIcons ? _inFlightWithIcons : _inFlightWithoutIcons;
    if (existing != null) {
      return existing;
    }

    final future = invokeGetInstalledApps(includeIcons: includeIcons);
    if (includeIcons) {
      _inFlightWithIcons = future;
    } else {
      _inFlightWithoutIcons = future;
    }

    return future.whenComplete(() {
      if (includeIcons) {
        if (identical(_inFlightWithIcons, future)) {
          _inFlightWithIcons = null;
        }
      } else {
        if (identical(_inFlightWithoutIcons, future)) {
          _inFlightWithoutIcons = null;
        }
      }
    });
  }
}

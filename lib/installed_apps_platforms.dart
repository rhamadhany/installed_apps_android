part of "installed_apps.dart";

abstract class _InstalledAppsPlatforms {
  final channel = MethodChannel("com.BNeoTech.installed_apps_android/channel");
  final eventChannel = EventChannel("com.BNeoTech.installed_apps_android/events");

  void clearList() {
    InstalledApps.listApps.clear();
    InstalledApps.userApps.clear();
    InstalledApps.systemApps.clear();
    InstalledApps.listAppsPackages.clear();
  }

  Future<void> clearNativeCache() async {
    await channel.invokeMethod<void>("clearCache");
  }

  Future<List?> invokeGetInstalledApps({bool includeIcons = true}) async {
    return await channel.invokeMethod(
      "getInstalledApps",
      <String, dynamic>{"includeIcons": includeIcons},
    );
  }

  Future<List?> invokeGetAppsByPackages(
    List<String> packageNames, {
    bool includeIcons = true,
  }) async {
    return await channel.invokeMethod(
      "getAppsByPackages",
      <String, dynamic>{
        "packageNames": packageNames,
        "includeIcons": includeIcons,
      },
    );
  }

  Stream<PackageChangeEvent> watchPackageChanges() {
    return eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => PackageChangeEvent.fromMap(event as Map));
  }
}

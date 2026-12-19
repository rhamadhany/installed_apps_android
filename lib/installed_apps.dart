import 'dart:isolate';
import 'package:flutter/services.dart';

import 'app_info.dart';
import 'isolate_worker.dart';
import 'package_change_event.dart';

export 'package_change_event.dart';

part 'installed_apps_impl.dart';
part 'installed_apps_platforms.dart';

class InstalledApps extends _InstalledAppsPlatforms with _InstalledAppsImpl {
  static final _instance = InstalledApps._internal();

  static List<AppInfo> listApps = [];
  static List<String> listAppsPackages = [];

  static List<AppInfo> systemApps = [];

  static List<AppInfo> userApps = [];

  static InstalledApps get instance => _instance;

  factory InstalledApps() => _instance;

  InstalledApps._internal();
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:installed_apps_android/app_info.dart';
import 'package:installed_apps_android/installed_apps.dart';
import 'package:installed_apps_android/isolate_worker.dart';

Map<String, dynamic> _fakeAppMap({
  required String name,
  required String packageName,
  bool isSystem = false,
  Uint8List? iconBytes,
  List<int>? iconList,
  String versionName = '1.0.0',
  int versionCode = 1,
  int installTime = 1700000000000,
  int lastUpdateTime = 1700000100000,
  bool? isInstalled,
}) {
  final map = <String, dynamic>{
    'name': name,
    'packageName': packageName,
    'icon': iconList ?? iconBytes ?? Uint8List.fromList([82, 73, 70, 70]),
    'isSystem': isSystem,
    'versionName': versionName,
    'versionCode': versionCode,
    'installTime': installTime,
    'lastUpdateTime': lastUpdateTime,
  };
  if (isInstalled != null) {
    map['isInstalled'] = isInstalled;
  }
  return map;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.BNeoTech.installed_apps_android/channel');

  setUp(() {
    InstalledApps.listApps = [];
    InstalledApps.systemApps = [];
    InstalledApps.userApps = [];
    InstalledApps.listAppsPackages = [];
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    InstalledApps.listApps = [];
    InstalledApps.systemApps = [];
    InstalledApps.userApps = [];
    InstalledApps.listAppsPackages = [];
  });

  group('AppInfo smoke tests', () {
    test('empty() returns safe default values', () {
      final empty = AppInfo.empty();
      expect(empty.name, isEmpty);
      expect(empty.packageName, isEmpty);
      expect(empty.icon, isEmpty);
      expect(empty.isSystem, isFalse);
      expect(empty.versionName, isEmpty);
      expect(empty.versionCode, 0);
      expect(empty.installTime, 0);
      expect(empty.lastUpdateTime, 0);
      expect(empty.isInstalled, isFalse);
    });

    test('fromJson() and toJson() roundtrip with Uint8List icon', () {
      final icon = Uint8List.fromList([1, 2, 3, 4, 5]);
      final original = AppInfo.fromJson(
        _fakeAppMap(
          name: 'Alpha App 🚀',
          packageName: 'com.example.alpha',
          isSystem: false,
          iconBytes: icon,
          versionName: '2.4.1-beta',
          versionCode: 20401,
        ),
      );

      expect(original.name, 'Alpha App 🚀');
      expect(original.packageName, 'com.example.alpha');
      expect(original.icon, icon);
      expect(original.isSystem, isFalse);
      expect(original.isInstalled, isTrue);

      final rebuilt = AppInfo.fromJson(original.toJson());
      expect(rebuilt.name, original.name);
      expect(rebuilt.packageName, original.packageName);
      expect(rebuilt.icon, original.icon);
      expect(rebuilt.versionCode, original.versionCode);
      expect(rebuilt.installTime, original.installTime);
      expect(rebuilt.lastUpdateTime, original.lastUpdateTime);
      expect(rebuilt.isInstalled, original.isInstalled);
    });

    test('fromJson() converts List<int> icon to Uint8List', () {
      final app = AppInfo.fromJson(
        _fakeAppMap(
          name: 'Beta',
          packageName: 'com.example.beta',
          iconList: [10, 20, 30, 40],
          isInstalled: false,
        ),
      );

      expect(app.icon, isA<Uint8List>());
      expect(app.icon, Uint8List.fromList([10, 20, 30, 40]));
      expect(app.isInstalled, isFalse);
    });

    test('fromJson() handles empty icon bytes', () {
      final app = AppInfo.fromJson(
        _fakeAppMap(
          name: 'No Icon App',
          packageName: 'com.example.noicon',
          iconBytes: Uint8List(0),
        ),
      );

      expect(app.icon, isEmpty);
    });
  });

  group('processAppsInIsolate smoke tests', () {
    test('handles empty input cleanly', () async {
      final processed = await processAppsInIsolate((const [], const []));
      expect(processed.apps, isEmpty);
      expect(processed.system, isEmpty);
      expect(processed.user, isEmpty);
      expect(processed.packages, isEmpty);
    });

    test('sorts by name, splits system vs user, and applies excludes', () async {
      final raw = [
        _fakeAppMap(name: 'Zebra', packageName: 'com.app.zebra', isSystem: false),
        _fakeAppMap(name: 'Android System', packageName: 'android', isSystem: true),
        _fakeAppMap(name: 'Alpha', packageName: 'com.app.alpha', isSystem: false),
        _fakeAppMap(name: 'Excluded', packageName: 'com.app.skip', isSystem: false),
        _fakeAppMap(name: 'Settings', packageName: 'com.android.settings', isSystem: true),
      ];

      final processed = await processAppsInIsolate((
        raw,
        ['com.app.skip', 'com.app.nonexistent'],
      ));

      expect(processed.apps.map((e) => e.name).toList(), [
        'Alpha',
        'Android System',
        'Settings',
        'Zebra',
      ]);
      expect(processed.system.map((e) => e.packageName).toList(), [
        'android',
        'com.android.settings',
      ]);
      expect(processed.user.map((e) => e.packageName).toList(), [
        'com.app.alpha',
        'com.app.zebra',
      ]);
      expect(processed.packages, [
        'com.app.alpha',
        'android',
        'com.android.settings',
        'com.app.zebra',
      ]);
    });
  });

  group('InstalledApps MethodChannel smoke tests', () {
    test('singleton factory always returns same instance', () {
      expect(identical(InstalledApps(), InstalledApps.instance), isTrue);
    });

    test('getInstalledApps populates static lists from channel', () async {
      final payload = [
        _fakeAppMap(name: 'Calc', packageName: 'com.android.calc', isSystem: true),
        _fakeAppMap(name: 'Chat', packageName: 'com.example.chat', isSystem: false),
      ];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getInstalledApps');
        return payload;
      });

      final apps = await InstalledApps.instance.getInstalledApps();
      expect(apps.length, 2);
      expect(InstalledApps.listApps.length, 2);
      expect(InstalledApps.systemApps.length, 1);
      expect(InstalledApps.userApps.length, 1);
      expect(InstalledApps.listAppsPackages, [
        'com.android.calc',
        'com.example.chat',
      ]);
    });

    test('getInstalledApps propagates PlatformException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'getInstalledAppsFailed',
          message: 'Simulated failure',
        );
      });

      await expectLater(
        () => InstalledApps.instance.getInstalledApps(),
        throwsA(isA<PlatformException>()),
      );
    });

    test('clearList empties all cached lists including packages', () async {
      final payload = [
        _fakeAppMap(name: 'App1', packageName: 'com.example.app1', isSystem: false),
        _fakeAppMap(name: 'Sys1', packageName: 'com.android.sys1', isSystem: true),
      ];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => payload);

      await InstalledApps.instance.getInstalledApps();
      InstalledApps.instance.clearList();

      expect(InstalledApps.listApps, isEmpty);
      expect(InstalledApps.userApps, isEmpty);
      expect(InstalledApps.systemApps, isEmpty);
      expect(
        InstalledApps.listAppsPackages,
        isEmpty,
        reason: 'clearList() must also clear listAppsPackages to avoid stale data',
      );
    });
  });

  group('PackageChangeEvent smoke tests', () {
    test('fromMap parses added, removed, and changed events', () {
      final added = PackageChangeEvent.fromMap({
        'type': 'added',
        'packageName': 'com.example.newapp',
      });
      final removed = PackageChangeEvent.fromMap({
        'type': 'removed',
        'packageName': 'com.example.oldapp',
      });
      final changed = PackageChangeEvent.fromMap({
        'type': 'unknown',
        'packageName': 'com.example.updated',
      });

      expect(added, const PackageChangeEvent(type: PackageChangeType.added, packageName: 'com.example.newapp'));
      expect(removed, const PackageChangeEvent(type: PackageChangeType.removed, packageName: 'com.example.oldapp'));
      expect(changed, const PackageChangeEvent(type: PackageChangeType.changed, packageName: 'com.example.updated'));
    });

    test('onPackageChanged emits events from EventChannel', () async {
      const eventChannelName = 'com.BNeoTech.installed_apps_android/events';
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();

      messenger.setMockMessageHandler(eventChannelName, (message) async {
        final call = codec.decodeMethodCall(message);
        if (call.method == 'listen' || call.method == 'cancel') {
          return codec.encodeSuccessEnvelope(null);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMessageHandler(eventChannelName, null));

      final events = <PackageChangeEvent>[];
      final sub = InstalledApps.instance.onPackageChanged.listen(events.add);

      await messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope({
          'type': 'added',
          'packageName': 'com.example.installed',
        }),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);

      expect(events, [
        const PackageChangeEvent(
          type: PackageChangeType.added,
          packageName: 'com.example.installed',
        ),
      ]);
      await sub.cancel();
    });
  });

  group('getAppInfo / getAppsByPackages smoke tests', () {
    test('getAppInfo returns null for empty packageName without channel call', () async {
      var called = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        called = true;
        return const [];
      });

      final info = await InstalledApps.instance.getAppInfo('');
      expect(info, isNull);
      expect(called, isFalse);
    });

    test('getAppInfo fetches single package and does not mutate static lists', () async {
      InstalledApps.listApps = [
        AppInfo.fromJson(
          _fakeAppMap(name: 'Existing', packageName: 'com.example.existing'),
        ),
      ];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getAppsByPackages');
        expect(call.arguments, {
          'packageNames': ['com.example.single'],
          'includeIcons': false,
        });
        return [
          _fakeAppMap(
            name: 'Single App',
            packageName: 'com.example.single',
            iconBytes: Uint8List(0),
          ),
        ];
      });

      final info = await InstalledApps.instance.getAppInfo(
        'com.example.single',
        includeIcons: false,
      );
      expect(info, isNotNull);
      expect(info!.packageName, 'com.example.single');
      expect(info.icon, isEmpty);
      expect(InstalledApps.listApps.map((e) => e.packageName), ['com.example.existing']);
    });

    test('getAppsByPackages deduplicates names and handles empty/missing cleanly', () async {
      List<dynamic>? capturedArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        capturedArgs = (call.arguments as Map)['packageNames'] as List<dynamic>;
        return [
          _fakeAppMap(name: 'A', packageName: 'com.example.a'),
          _fakeAppMap(name: 'B', packageName: 'com.example.b'),
        ];
      });

      final apps = await InstalledApps.instance.getAppsByPackages([
        'com.example.a',
        '',
        'com.example.a',
        'com.example.b',
      ]);
      expect(capturedArgs, ['com.example.a', 'com.example.b']);
      expect(apps.map((e) => e.packageName), ['com.example.a', 'com.example.b']);

      final empty = await InstalledApps.instance.getAppsByPackages(['', '']);
      expect(empty, isEmpty);
    });
  });
}

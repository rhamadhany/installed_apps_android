import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:installed_apps_android/installed_apps.dart';
import 'package:installed_apps_android/isolate_worker.dart';

List<Map<String, dynamic>> _generateLargePayload(
  int count, {
  int iconSizeBytes = 16 * 1024,
}) {
  final sampleIcon = Uint8List.fromList(
    List<int>.generate(iconSizeBytes, (i) => i % 256),
  );
  return List<Map<String, dynamic>>.generate(count, (i) {
    final reversedIndex = count - i;
    return <String, dynamic>{
      'name': 'App ${reversedIndex.toString().padLeft(4, '0')}',
      'packageName': 'com.stress.app$i',
      'icon': i % 10 == 0 ? Uint8List(0) : sampleIcon,
      'isSystem': i % 3 == 0,
      'versionName': '1.${i % 10}.${i % 100}',
      'versionCode': 1000 + i,
      'installTime': 1700000000000 + (i * 1000),
      'lastUpdateTime': 1700100000000 + (i * 1000),
    };
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.BNeoTech.installed_apps_android/channel');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    InstalledApps.listApps = [];
    InstalledApps.systemApps = [];
    InstalledApps.userApps = [];
    InstalledApps.listAppsPackages = [];
  });

  group('Dart isolate stress tests', () {
    test('processAppsInIsolate handles 500 apps with 16KB icons under 3s',
        () async {
      final raw = _generateLargePayload(500);
      final sw = Stopwatch()..start();

      final processed = await Isolate.run(
        () => processAppsInIsolate((raw, const [])),
      );
      sw.stop();

      expect(processed.apps.length, 500);
      expect(
        processed.system.length + processed.user.length,
        processed.apps.length,
      );
      expect(processed.packages.length, 500);
      expect(processed.apps.first.name, 'App 0001');
      expect(processed.apps.last.name, 'App 0500');
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });

    test('processAppsInIsolate handles 1000 apps with 500 excludes cleanly',
        () async {
      final raw = _generateLargePayload(1000, iconSizeBytes: 1024);
      final excludes = List<String>.generate(500, (i) => 'com.stress.app${i * 2}');

      final processed = await Isolate.run(
        () => processAppsInIsolate((raw, excludes)),
      );

      expect(processed.apps.length, 500);
      expect(processed.packages.length, 500);
      final excludeSet = excludes.toSet();
      expect(
        processed.packages.any(excludeSet.contains),
        isFalse,
      );
    });
  });

  group('InstalledApps channel stress tests', () {
    test('25 sequential calls maintain consistent counts and zero leaks',
        () async {
      final payload = _generateLargePayload(120, iconSizeBytes: 2048);
      var callCount = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        callCount++;
        return payload;
      });

      for (var i = 0; i < 25; i++) {
        final result = await InstalledApps.instance.getInstalledApps();
        expect(result.length, 120);
        expect(InstalledApps.listApps.length, 120);
        expect(
          InstalledApps.systemApps.length + InstalledApps.userApps.length,
          120,
        );
        expect(InstalledApps.listAppsPackages.length, 120);
      }

      expect(callCount, 25);
    });

    test('10 concurrent burst calls share single-flight channel invocation',
        () async {
      final payload = _generateLargePayload(80, iconSizeBytes: 1024);
      var channelCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        channelCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return payload;
      });

      final results = await Future.wait(
        List.generate(
          10,
          (i) => InstalledApps.instance.getInstalledApps(
            i.isEven ? const ['com.stress.app0'] : const [],
          ),
        ),
      );

      expect(results.length, 10);
      expect(
        channelCalls,
        1,
        reason: 'Concurrent identical scans should deduplicate via single-flight',
      );
      expect(
        InstalledApps.systemApps.length + InstalledApps.userApps.length,
        InstalledApps.listApps.length,
      );
      expect(InstalledApps.listAppsPackages.length, InstalledApps.listApps.length);
    });

    test('includeIcons=false passes flag to platform channel', () async {
      final payload = _generateLargePayload(20, iconSizeBytes: 0);
      dynamic capturedArgs;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        capturedArgs = call.arguments;
        return payload;
      });

      final apps = await InstalledApps.instance.getInstalledApps(const [], false);
      expect(apps.length, 20);
      expect(capturedArgs, <String, dynamic>{'includeIcons': false});
    });

    test('interleaved clearList and reload stress cycle', () async {
      final payload = _generateLargePayload(50, iconSizeBytes: 512);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => payload);

      for (var i = 0; i < 10; i++) {
        final apps = await InstalledApps.instance.getInstalledApps();
        expect(apps.length, 50);
        InstalledApps.instance.clearList();
        expect(InstalledApps.listApps, isEmpty);
        expect(InstalledApps.userApps, isEmpty);
        expect(InstalledApps.systemApps, isEmpty);
      }
    });

    test('null response from platform channel does not crash with TypeError',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);

      final result = await InstalledApps.instance.getInstalledApps();
      expect(result, isEmpty);
      expect(InstalledApps.listApps, isEmpty);
      expect(InstalledApps.systemApps, isEmpty);
      expect(InstalledApps.userApps, isEmpty);
      expect(InstalledApps.listAppsPackages, isEmpty);
    });
  });
}

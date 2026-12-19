import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:installed_apps_android/installed_apps.dart';
import 'package:installed_apps_android_example/main.dart';

// 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final Uint8List _validPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

List<Map<String, dynamic>> _makeApps(int count) {
  return List.generate(count, (i) {
    return <String, dynamic>{
      'name': 'Demo App $i',
      'packageName': 'com.demo.app$i',
      'icon': i % 5 == 0 ? Uint8List(0) : _validPngBytes,
      'isSystem': i.isEven,
      'versionName': '1.0.$i',
      'versionCode': i + 1,
      'installTime': 1700000000000,
      'lastUpdateTime': 1700000100000,
    };
  });
}

void main() {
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
  });

  testWidgets('smoke: renders initial empty state and loads apps on refresh',
      (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => _makeApps(5));

    await tester.pumpWidget(const MaterialApp(home: MyApp()));
    expect(find.text('App Installed'), findsOneWidget);
    expect(find.text('List apps is null!'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.refresh));
    // Isolate.run uses real wall-clock async I/O outside FakeAsync.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Demo App 0'), findsOneWidget);
    expect(find.byType(ListTile), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stress: rapid refresh taps keep UI stable without exceptions',
      (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => _makeApps(25));

    await tester.pumpWidget(const MaterialApp(home: MyApp()));

    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
    }

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle(const Duration(seconds: 5));

    expect(find.text('Demo App 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lifecycle: disposing mid-flight does not throw setState error',
      (tester) async {
    final completer = Completer<List<Map<String, dynamic>>>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) => completer.future);

    await tester.pumpWidget(const MaterialApp(home: MyApp()));
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();

    // Dispose MyApp while getInstalledApps() is still in flight.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    completer.complete(_makeApps(3));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}

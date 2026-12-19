import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:installed_apps_android/installed_apps.dart';
import 'package:installed_apps_android_example/main.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Android real-device smoke & optimized stress benchmarks', () {
    testWidgets('smoke: cold scan enumerates real installed apps with metadata',
        (tester) async {
      await InstalledApps.instance.clearNativeCache();
      final sw = Stopwatch()..start();
      final apps = await InstalledApps.instance.getInstalledApps();
      sw.stop();

      debugPrint(
        '[ITEST] cold scan: ${apps.length} apps in ${sw.elapsedMilliseconds}ms',
      );

      expect(apps, isNotEmpty);
      expect(InstalledApps.listApps.length, apps.length);
      expect(
        InstalledApps.systemApps.length + InstalledApps.userApps.length,
        apps.length,
      );
      expect(InstalledApps.listAppsPackages.length, apps.length);
      for (final app in apps) {
        expect(app.packageName, isNotEmpty);
        expect(app.name, isNotEmpty);
        expect(app.versionCode, greaterThanOrEqualTo(0));
      }
      for (var i = 1; i < apps.length; i++) {
        expect(apps[i - 1].name.compareTo(apps[i].name), lessThanOrEqualTo(0));
      }
    });

    testWidgets('benchmark: metadata-only scan (includeIcons=false)',
        (tester) async {
      final sw = Stopwatch()..start();
      final apps = await InstalledApps.instance.getInstalledApps(const [], false);
      sw.stop();

      debugPrint(
        '[ITEST] metadata-only scan: ${apps.length} apps in ${sw.elapsedMilliseconds}ms',
      );

      expect(apps, isNotEmpty);
      for (final app in apps) {
        expect(app.icon, isEmpty);
      }
    });

    testWidgets('smoke: exclude filter removes specified real packages',
        (tester) async {
      final all = await InstalledApps.instance.getInstalledApps();
      final toExclude = all.take(5).map((e) => e.packageName).toList();

      final filtered = await InstalledApps.instance.getInstalledApps(toExclude);
      expect(filtered.length, all.length - toExclude.length);
      for (final pkg in toExclude) {
        expect(InstalledApps.listAppsPackages.contains(pkg), isFalse);
      }
    });

    testWidgets('stress: 10 warm cached sequential scans stay very fast',
        (tester) async {
      final timingsMs = <int>[];
      int? baselineCount;

      for (var i = 0; i < 10; i++) {
        final sw = Stopwatch()..start();
        final apps = await InstalledApps.instance.getInstalledApps();
        sw.stop();
        timingsMs.add(sw.elapsedMilliseconds);

        baselineCount ??= apps.length;
        expect(apps.length, baselineCount);
        expect(
          InstalledApps.systemApps.length + InstalledApps.userApps.length,
          apps.length,
        );
      }

      final avgMs = timingsMs.reduce((a, b) => a + b) / timingsMs.length;
      debugPrint(
        '[ITEST] 10 warm sequential scans: avg=${avgMs.toStringAsFixed(1)}ms, '
        'samples=$timingsMs',
      );
      expect(avgMs, lessThan(5000));
    });

    testWidgets('stress: 5 concurrent burst calls share single-flight scan',
        (tester) async {
      final sw = Stopwatch()..start();
      final results = await Future.wait(
        List.generate(5, (_) => InstalledApps.instance.getInstalledApps()),
      );
      sw.stop();

      debugPrint(
        '[ITEST] 5 concurrent burst calls: ${sw.elapsedMilliseconds}ms',
      );

      expect(results.length, 5);
      for (final list in results) {
        expect(list, isNotEmpty);
      }
      expect(
        InstalledApps.systemApps.length + InstalledApps.userApps.length,
        InstalledApps.listApps.length,
      );
      expect(
        InstalledApps.listAppsPackages.length,
        InstalledApps.listApps.length,
      );
    });

    testWidgets('ui stress: launch example app and tap refresh', (tester) async {
      InstalledApps.instance.clearList();
      await tester.pumpWidget(const MaterialApp(home: MyApp()));
      await tester.pumpAndSettle();

      expect(find.text('App Installed'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle(const Duration(seconds: 30));

      expect(InstalledApps.listApps, isNotEmpty);
      expect(find.byType(ListTile), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}

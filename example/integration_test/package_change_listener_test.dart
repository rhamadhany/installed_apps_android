import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:installed_apps_android/installed_apps.dart';
import 'package:integration_test/integration_test.dart';

const _targetPkg = 'com.bneotech.dummy_listener_probe';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'real-device onPackageChanged receives added, changed, and removed events',
    (tester) async {
      final events = <PackageChangeEvent>[];
      final done = Completer<void>();

      bool hasAdded() =>
          events.any((e) => e.packageName == _targetPkg && e.type == PackageChangeType.added);
      bool hasChanged() =>
          events.any((e) => e.packageName == _targetPkg && e.type == PackageChangeType.changed);
      bool hasRemoved() =>
          events.any((e) => e.packageName == _targetPkg && e.type == PackageChangeType.removed);

      final sub = InstalledApps.instance.onPackageChanged.listen((event) {
        // ignore: avoid_print
        print('[LISTENER_TEST] EVENT $event');
        if (event.packageName == _targetPkg) {
          events.add(event);
          if (hasAdded() && hasChanged() && hasRemoved() && !done.isCompleted) {
            done.complete();
          }
        }
      });

      // Give EventChannel a moment to attach on Android main thread.
      await tester.pump(const Duration(milliseconds: 500));
      // ignore: avoid_print
      print('[LISTENER_TEST] READY');

      await done.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          // Allow assertion below to report exactly which events were seen.
        },
      );
      await sub.cancel();

      // ignore: avoid_print
      print('[LISTENER_TEST] COLLECTED ${events.length} events: $events');

      expect(hasAdded(), isTrue, reason: 'Expected added event for $_targetPkg, got: $events');
      expect(hasChanged(), isTrue, reason: 'Expected changed event for $_targetPkg, got: $events');
      expect(hasRemoved(), isTrue, reason: 'Expected removed event for $_targetPkg, got: $events');

      final appsAfterRemove = await InstalledApps.instance.getInstalledApps(const [], false);
      expect(
        appsAfterRemove.any((app) => app.packageName == _targetPkg),
        isFalse,
        reason: 'Removed probe package must not remain in getInstalledApps()',
      );
    },
  );
}

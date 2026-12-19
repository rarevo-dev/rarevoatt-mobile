// Runs only in the Google Play version: after tool/play_build.py, "flutter test tool/play/update_test.dart".
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarevoatt/services/ota.dart';

void main() {
  late List<String> calls;
  var deny = 0; // how often the employee says no
  bool? shown;

  Future<void> run(WidgetTester t, Map<String, dynamic>? info, {bool mandatory = false}) async {
    calls = [];
    shown = null;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('de.ffuf.in_app_update/methods'), (c) async {
      calls.add(c.method);
      if (c.method == 'checkForUpdate') {
        if (info == null) throw PlatformException(code: 'TASK_FAILURE'); // not installed from the Play Store
        return {'updateAvailability': 2, 'immediateAllowed': true, 'immediateAllowedPreconditions': <int>[], 'flexibleAllowed': true, 'flexibleAllowedPreconditions': <int>[], 'availableVersionCode': 40, 'installStatus': 0, 'packageName': 'x', 'clientVersionStalenessDays': 1, 'updatePriority': 0, ...info};
      }
      if (c.method != 'completeFlexibleUpdate' && deny-- > 0) throw PlatformException(code: 'USER_DENIED_UPDATE');
      return null;
    });
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => shown = await storeUpdate(c, mandatory: mandatory), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  testWidgets('an update: Google\'s popup, download while working, then restart', (t) async {
    deny = 0;
    await run(t, {});
    expect(calls, ['checkForUpdate', 'startFlexibleUpdate']);
    await t.tap(find.text('Restart now'));
    await t.pumpAndSettle();
    expect(calls.last, 'completeFlexibleUpdate');
    expect(shown, true);
  });

  testWidgets('"No thanks" is respected; Later keeps the download for the next start', (t) async {
    deny = 1;
    await run(t, {});
    expect(find.text('Update is ready'), findsNothing);
    deny = 0;
    await run(t, {'updateAvailability': 3, 'installStatus': 11});
    expect(calls, ['checkForUpdate']);
    await t.tap(find.text('Later'));
    await t.pumpAndSettle();
    expect(calls, ['checkForUpdate']);
  });

  testWidgets('needed update: asked again until it is done', (t) async {
    deny = 1;
    await run(t, {}, mandatory: true);
    expect(find.text('Update needed'), findsOneWidget);
    await t.tapAt(const Offset(5, 5)); // can not be closed beside it
    await t.pumpAndSettle();
    expect(find.text('Update needed'), findsOneWidget);
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    expect(calls, ['checkForUpdate', 'performImmediateUpdate', 'checkForUpdate', 'performImmediateUpdate']);
    expect(shown, true);
  });

  testWidgets('no update, or not from the Play Store: nothing is shown and the app goes on', (t) async {
    deny = 0;
    await run(t, {'updateAvailability': 1});
    expect((calls.length, shown), (1, false));
    await run(t, null, mandatory: true);
    expect((calls.length, shown), (1, false));
  });
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rarevoatt/screens/greeting.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('emoji and animation: the admin\'s choice, otherwise from the name', () {
    expect(lookOf({'kind': 'HOLIDAY', 'title': 'Christmas'}), (emoji: '🎄', effect: 'SNOW'));
    expect(lookOf({'kind': 'HOLIDAY', 'title': 'Diwali'}), (emoji: '🪔', effect: 'FIREWORKS'));
    expect(lookOf({'kind': 'BIRTHDAY', 'title': 'Happy birthday'}), (emoji: '🎂', effect: 'FLOWERS'));
    expect(lookOf({'kind': 'HOLIDAY', 'title': 'Christmas', 'emoji': '🎅', 'effect': 'CONFETTI'}), (emoji: '🎅', effect: 'CONFETTI'));
    expect(lookOf({'kind': 'CELEBRATION', 'title': 'Team lunch'}).effect, 'CONFETTI');
  });

  testWidgets('shown on opening until closed with ×, 4 times at most; then a bubble that opens it again', (t) async {
    t.view.physicalSize = const Size(1080, 2200);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    FlutterSecureStorage.setMockInitialValues({'token': 'x'});
    SharedPreferences.setMockInitialValues({});
    final feed = {'date': '2026-12-25', 'holiday': {'name': 'Christmas', 'emoji': null, 'effect': null}, 'events': [], 'birthday': {'name': 'Asha'}};
    Greeting.bubble.value = false;
    Future<void> settle() async { for (var i = 0; i < 12; i++) { await t.pump(const Duration(milliseconds: 100)); } }
    await http.runWithClient(() async {
      Future<void> openApp() async {
        await t.pumpWidget(MaterialApp(home: Scaffold(body: Stack(fit: StackFit.expand, children: [Builder(builder: (c) => TextButton(onPressed: () => Greeting.maybeShow(c), child: const Text('open app'))), const GreetingBubble()]))));
        await t.tap(find.text('open app'));
        await settle();
      }
      await openApp();
      expect(find.text('Happy birthday, Asha!'), findsOneWidget); // the birthday first, with the holiday below
      expect(find.text('Christmas'), findsOneWidget);
      expect(find.text('🎂'), findsWidgets);
      t.state<NavigatorState>(find.byType(Navigator)).maybePop(); // went back without ×: not closed
      await settle();
      expect(Greeting.bubble.value, false);
      await openApp(); // shows again
      expect(find.text('Happy birthday, Asha!'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await settle();
      expect(Greeting.bubble.value, true);
      await openApp(); // closed with ×: not again today, the bubble instead
      expect(find.text('Happy birthday, Asha!'), findsNothing);
      await t.pump();
      await t.tap(find.text('🎂')); // the bubble
      await settle();
      expect(find.text('Happy birthday, Asha!'), findsOneWidget);
      await t.tap(find.text('Thank you! 🎉'));
      await settle();
      await t.pumpWidget(const SizedBox());
    }, () => MockClient((r) async => http.Response(jsonEncode(feed), 200, headers: {'content-type': 'application/json; charset=utf-8'})));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('greeting_shown_2026-12-25'), 2);
  });
}

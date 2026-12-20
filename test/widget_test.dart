import 'package:erode_superapp/main.dart' as app_main;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('main exports shared navigatorKey smoke test', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: app_main.navigatorKey,
        home: const Scaffold(body: Text('Allin1 Ready')),
      ),
    );

    expect(find.text('Allin1 Ready'), findsOneWidget);
    expect(app_main.navigatorKey.currentState, isNotNull);
  });
}

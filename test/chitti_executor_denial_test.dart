import 'package:erode_superapp/config/app_variant.dart';
import 'package:erode_superapp/services/chitti/chitti_action_executor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('malformed and cross-variant actions never report success',
      (tester) async {
    final previousVariant = currentAppVariant;
    addTearDown(() => currentAppVariant = previousVariant);
    currentAppVariant = 'customer';
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (value) {
        context = value;
        return const SizedBox.shrink();
      }),
    ));
    // No localization provider should be needed to reject an action.
    for (final args in <Map<String, dynamic>>[
      <String, dynamic>{'action': 'system_perform_action'},
      <String, dynamic>{'action': 'not_a_registered_tool'},
      <String, dynamic>{'action': 42},
    ]) {
      final result = await ChittiActionExecutor.execute(args, context: context);
      expect(result.success, isFalse);
      expect(result.text, isNotEmpty);
      expect(result.openScreen, isNull);
    }
  });
}

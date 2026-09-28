import 'package:erode_superapp/utils/service_request_labels.dart';
import 'package:erode_superapp/widgets/status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cancelled reads as Cancelled, not the first stage', () {
    for (final type in ['hero_booking', 'grocery_order', 'custom_food_order']) {
      expect(serviceRequestStatusLabel(type, 'cancelled'), 'Cancelled');
      expect(
        serviceRequestStatusLabel(type, 'cancelled'),
        isNot(serviceRequestStatusLabel(type, 'pending')),
      );
    }
    expect(
      serviceRequestStatusColor('cancelled'),
      isNot(serviceRequestStatusColor('pending')),
    );
  });

  test('existing stage labels are unchanged', () {
    expect(serviceRequestStatusLabel('hero_booking', 'admin_review'),
        'Team arranging a hero');
    expect(serviceRequestStatusIndex('completed'), 4);
  });

  testWidgets('StatusBadge fits a narrow slot without overflow',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 90,
            child: StatusBadge(requestType: 'hero_booking', status: 'admin_review'),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('Team arranging a hero'), findsOneWidget);
  });
}

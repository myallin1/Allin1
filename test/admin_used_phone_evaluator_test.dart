import 'package:erode_superapp/services/admin_used_phone_evaluator.dart';
import 'package:erode_superapp/services/used_phone_valuation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AdminUsedPhoneEvaluator intent validation', () {
    test('rejects non-phone requests without throwing', () async {
      final evaluated =
          await AdminUsedPhoneEvaluator.instance.evaluateAndNotify(
        requestId: 'req_123',
        data: {
          'requestType': 'electronics_service',
          'details': {'intent': 'mobile_repair'},
        },
      );
      expect(evaluated, isFalse);
    });

    test('rejects already evaluated requests', () async {
      final evaluated =
          await AdminUsedPhoneEvaluator.instance.evaluateAndNotify(
        requestId: 'req_456',
        data: {
          'requestType': 'electronics_service',
          'details': {
            'intent': 'sell_used_mobile',
            'adminAutoEvaluated': true,
          },
        },
      );
      expect(evaluated, isFalse);
    });
  });

  group('Used phone valuation calculation checks', () {
    test('iPhone 13 valuation matches deterministic bounds', () {
      final model = kUsedPhoneCatalog['Apple']!.firstWhere(
        (m) => m.name == 'iPhone 13',
      );
      final valGood = estimateUsedPhone(
        brand: 'Apple',
        model: model,
        storageGb: 128,
        grade: 'Good',
        issues: {},
        accessories: {},
      )!;

      final valFairWithDents = estimateUsedPhone(
        brand: 'Apple',
        model: model,
        storageGb: 128,
        grade: 'Fair',
        issues: {PhoneIssue.bodyDamage},
        accessories: {},
      )!;

      expect(valFairWithDents.maxPrice, lessThan(valGood.minPrice));
      expect(valGood.exchangeMin, greaterThan(valGood.minPrice));
    });
  });
}

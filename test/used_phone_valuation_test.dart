import 'package:erode_superapp/models/mobile_models.dart';
import 'package:erode_superapp/services/used_phone_valuation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 9, 28);
  UsedPhoneModel model(String brand, String name) =>
      kUsedPhoneCatalog[brand]!.firstWhere((m) => m.name == name);

  PhoneValuation est(
    String brand,
    String name, {
    int? gb,
    String grade = 'Good',
    Set<PhoneIssue> issues = const {},
    Set<PhoneAccessory> acc = const {},
  }) {
    final m = model(brand, name);
    return estimateUsedPhone(
      brand: brand,
      model: m,
      storageGb: gb ?? m.storages.first,
      grade: grade,
      issues: issues,
      accessories: acc,
      now: now,
    )!;
  }

  test('every catalog grade has a factor', () {
    for (final g in kUsedConditionGrades) {
      expect(kConditionFactor.containsKey(g), isTrue, reason: g);
    }
  });

  test('catalog is well formed', () {
    for (final entry in kUsedPhoneCatalog.entries) {
      for (final m in entry.value) {
        expect(m.storages, isNotEmpty, reason: m.name);
        expect(m.launchPrice, greaterThan(5000), reason: m.name);
        expect(m.launchYear, inInclusiveRange(2018, now.year), reason: m.name);
        final sorted = [...m.storages]..sort();
        expect(m.storages, sorted, reason: '${m.name} storages ascending');
      }
    }
  });

  test('range is ordered, rounded and sane for every model', () {
    for (final entry in kUsedPhoneCatalog.entries) {
      for (final m in entry.value) {
        for (final gb in m.storages) {
          for (final g in kUsedConditionGrades) {
            final v = estimateUsedPhone(
              brand: entry.key,
              model: m,
              storageGb: gb,
              grade: g,
              now: now,
            )!;
            expect(v.minPrice, lessThanOrEqualTo(v.maxPrice));
            expect(v.exchangeMin, greaterThanOrEqualTo(v.minPrice));
            expect(v.maxPrice, lessThan(m.launchPrice * 1.5),
                reason: 'never above launch price by much: ${m.name}');
            expect(v.minPrice % 100, 0);
            expect(v.maxPrice % 100, 0);
          }
        }
      }
    }
  });

  test('realistic ballpark: iPhone 13 128GB Good in 2026', () {
    final v = est('Apple', 'iPhone 13');
    // 79,900 × 0.28 (5 yrs) × 1.25 (Apple) × 0.83 (Good) ≈ ₹23.2k
    expect(v.minPrice, inInclusiveRange(18000, 22000));
    expect(v.maxPrice, inInclusiveRange(22000, 26000));
  });

  test('better condition, more storage, accessories raise the value', () {
    final good = est('Samsung', 'Galaxy S23');
    expect(est('Samsung', 'Galaxy S23', grade: 'Like New').maxPrice,
        greaterThan(good.maxPrice));
    expect(est('Samsung', 'Galaxy S23', gb: 256).maxPrice,
        greaterThan(good.maxPrice));
    expect(
      est('Samsung', 'Galaxy S23', acc: {PhoneAccessory.bill, PhoneAccessory.box})
          .maxPrice,
      greaterThanOrEqualTo(good.maxPrice),
    );
  });

  test('damage lowers the value, dead phone the most', () {
    final good = est('OnePlus', 'OnePlus 11');
    final cracked =
        est('OnePlus', 'OnePlus 11', issues: {PhoneIssue.screenDamage});
    final dead = est('OnePlus', 'OnePlus 11', issues: {PhoneIssue.deadPhone});
    expect(cracked.maxPrice, lessThan(good.maxPrice));
    expect(dead.maxPrice, lessThan(cracked.maxPrice));
  });

  test('never drops below the floor', () {
    final v = est(
      'Redmi / Xiaomi / Poco',
      'Redmi 13C',
      grade: 'Fair',
      issues: PhoneIssue.values.toSet(),
    );
    expect(v.minPrice, greaterThanOrEqualTo(300));
    expect(v.maxPrice, greaterThanOrEqualTo(v.minPrice));
  });

  test('unknown storage or grade asks for a manual quote', () {
    final m = model('Apple', 'iPhone 15');
    expect(
      estimateUsedPhone(
          brand: 'Apple', model: m, storageGb: 999, grade: 'Good', now: now),
      isNull,
    );
    expect(
      estimateUsedPhone(
          brand: 'Apple', model: m, storageGb: 128, grade: 'Broken', now: now),
      isNull,
    );
  });

  test('rupee formatting uses Indian grouping', () {
    expect(formatRupees(500), '₹500');
    expect(formatRupees(21500), '₹21,500');
    expect(formatRupees(125000), '₹1,25,000');
  });
}

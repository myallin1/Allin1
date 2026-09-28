import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:erode_superapp/models/signature_mobile_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('percent with cap', () {
    const p = SignaturePromoCode(
        code: 'DIWALI10', isPercent: true, value: 10, maxDiscount: 2000);
    expect(p.discountFor(5000), 500);
    expect(p.discountFor(80000), 2000);
  });

  test('flat never exceeds subtotal', () {
    const p = SignaturePromoCode(code: 'FLAT500', isPercent: false, value: 500);
    expect(p.discountFor(2000), 500);
    expect(p.discountFor(300), 300);
  });

  test('reject reasons', () {
    final now = DateTime(2026, 9, 28);
    const minCode = SignaturePromoCode(
        code: 'BIG', isPercent: true, value: 5, minOrder: 10000);
    expect(minCode.rejectReason(9999, now: now), isNotNull);
    expect(minCode.rejectReason(10000, now: now), isNull);

    const off =
        SignaturePromoCode(code: 'OFF', isPercent: true, value: 5, active: false);
    expect(off.rejectReason(5000, now: now), contains('no longer active'));

    final expired = SignaturePromoCode(
        code: 'OLD',
        isPercent: true,
        value: 5,
        expiresAt: DateTime(2026, 9, 1));
    expect(expired.rejectReason(5000, now: now), contains('expired'));
  });

  test('round-trips through a Firestore map', () {
    final p = SignaturePromoCode(
      code: 'save20',
      isPercent: false,
      value: 200,
      minOrder: 999,
      expiresAt: DateTime(2026, 12, 31),
      description: 'x',
    );
    final back = SignaturePromoCode.fromMap('save20', p.toMap());
    expect(back.code, 'SAVE20');
    expect(back.isPercent, isFalse);
    expect(back.value, 200);
    expect(back.minOrder, 999);
    expect(back.expiresAt, DateTime(2026, 12, 31));
    expect(p.toMap()['expiresAt'], isA<Timestamp>());
  });

  test('order carries promo and discount', () {
    final o = SignatureOrder(
      orderId: 'SIG_1',
      customerId: 'u',
      customerName: 'n',
      customerPhone: '9',
      items: const [],
      subtotal: 1000,
      totalAmount: 900,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      promoCode: 'SAVE100',
      discount: 100,
    );
    final back = SignatureOrder.fromMap('SIG_1', o.toMap());
    expect(back.promoCode, 'SAVE100');
    expect(back.discount, 100);
    expect(SignatureOrder.fromMap('x', const {}).discount, 0);
  });

  test('product video url is optional and trimmed', () {
    expect(SignatureProduct.fromMap('a', const {'videoUrl': '  '}).videoUrl,
        isNull);
    final p = SignatureProduct.fromMap(
        'a', const {'videoUrl': ' https://youtu.be/abc '});
    expect(p.videoUrl, 'https://youtu.be/abc');
    expect(p.toMap()['videoUrl'], 'https://youtu.be/abc');
  });
}

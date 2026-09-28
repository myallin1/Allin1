import 'package:erode_superapp/widgets/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpAt(WidgetTester tester, Widget child, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pump(const Duration(milliseconds: 700));
  }

  for (final size in const [Size(320, 640), Size(411, 891), Size(800, 1200)]) {
    testWidgets('SkeletonCardList lays out without overflow at $size',
        (tester) async {
      await pumpAt(tester, const SkeletonCardList(), size);
      expect(tester.takeException(), isNull);
      expect(find.byType(SkeletonBox), findsWidgets);
    });

    testWidgets('SkeletonGrid lays out without overflow at $size',
        (tester) async {
      await pumpAt(tester, const SkeletonGrid(), size);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('shrinkWrap SkeletonCardList works inside a scroll view',
      (tester) async {
    await pumpAt(
      tester,
      const SingleChildScrollView(
        child: SkeletonCardList(
          itemCount: 3,
          padding: EdgeInsets.zero,
          shrinkWrap: true,
        ),
      ),
      const Size(411, 891),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shimmer animation stops when disposed', (tester) async {
    await pumpAt(tester, const SkeletonCardList(), const Size(411, 891));
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}

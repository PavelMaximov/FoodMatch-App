import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/features/startup/presentation/screens/food_match_splash_screen.dart';

import '../../helpers/premium_test_fonts.dart';

void main() {
  setUpAll(loadPremiumTestFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
    const Size(1024, 1366),
  ]) {
    testWidgets(
      'launch wordmark stays centered and clear of progress at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          const MaterialApp(home: FoodMatchSplashScreen(progress: 0.5)),
        );
        await tester.pump();
        final logo = tester.getRect(find.byType(AspectRatio).first);
        final tagline = tester.getRect(find.text('Swipe. Match. Dine'));
        final progress = tester.getRect(
          find.byType(AnimatedFractionallySizedBox),
        );
        expect(logo.center.dx, closeTo(size.width / 2, 0.1));
        expect(logo.width, lessThanOrEqualTo(size.width * 0.87));
        if (size.width < 600) {
          expect(logo.width, greaterThan(size.width * 0.8));
        }
        expect(logo.top, greaterThanOrEqualTo(0));
        expect(tagline.bottom, lessThan(progress.top));
        expect(tester.takeException(), isNull);
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/features/startup/presentation/screens/food_match_splash_screen.dart';

import '../../helpers/premium_test_fonts.dart';

void main() {
  setUpAll(loadPremiumTestFonts);
  for (final (size, width) in [
    (const Size(320, 568), 94.24),
    (const Size(390, 844), 114.855),
    (const Size(844, 390), 114.855),
    (const Size(1024, 1366), 200.0),
  ]) {
    testWidgets(
      'launch cherries match the reference and stay centered at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          const MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                padding: EdgeInsets.only(top: 52, bottom: 24),
              ),
              child: FoodMatchSplashScreen(progress: 0.5),
            ),
          ),
        );
        await tester.pump();
        final image = find.byType(Image);
        expect(
          tester.widget<Image>(image).image,
          const AssetImage('assets/logos/launch_cherries.png'),
        );
        final logo = tester.getRect(image);
        expect(logo.center.dx, closeTo(size.width / 2, 0.1));
        expect(logo.center.dy, closeTo(size.height / 2, 0.1));
        expect(logo.width, closeTo(width, 0.1));
        expect(logo.width / logo.height, closeTo(700 / 639, 0.001));
        final tagline = tester.getRect(find.text('Swipe. Match. Dine'));
        final progress = tester.getRect(
          find.byType(AnimatedFractionallySizedBox),
        );
        expect(logo.bottom, lessThan(tagline.top));
        expect(tagline.bottom, lessThan(progress.top));
        expect(tester.takeException(), isNull);
      },
    );
  }
}

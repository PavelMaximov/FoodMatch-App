import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/core/theme/app_dimensions.dart';
import 'package:food_match/core/theme/app_theme.dart';
import 'package:food_match/features/swipes/presentation/screens/swipe_mode_selection_screen.dart';
import 'package:food_match/l10n/app_localizations.dart';
import 'package:food_match/l10n/locale_controller.dart';
import '../../helpers/premium_test_fonts.dart';

void main() {
  setUpAll(loadPremiumTestFonts);

  Future<void> mount(
    WidgetTester tester, {
    required Size size,
    required Locale locale,
    required ThemeMode theme,
    required VoidCallback solo,
    required VoidCallback paired,
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: LocaleController.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: const SizedBox(
            height: AppDimensions.bottomNavHeight,
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(left: 10, right: 10, bottom: 13),
              child: SwipeModeSelectionScreen(
                notice:
                    'Your previous shared session has ended. Choose a new mode.',
                onSolo: solo,
                onPairUp: paired,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final locale in LocaleController.supportedLocales) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final size in [const Size(320, 568), const Size(393, 852)]) {
        testWidgets(
          'pinned mode action ${locale.languageCode} ${theme.name} $size',
          (tester) async {
            var solo = 0, paired = 0;
            await mount(
              tester,
              size: size,
              locale: locale,
              theme: theme,
              solo: () => solo++,
              paired: () => paired++,
            );
            final copy = AppLocalizations(locale);
            final action = find.byKey(const ValueKey('mode-continue'));
            expect(action.hitTestable(), findsOneWidget);
            expect(find.text(copy.text('Continue with Solo')), findsOneWidget);
            expect(
              find.text(copy.text('Your previous shared session has ended.')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
            await tester.tap(action);
            expect(solo, 1);
            final pairCard = find.byKey(const ValueKey('mode-paired'));
            await tester.ensureVisible(pairCard);
            await tester.tap(pairCard);
            await tester.pumpAndSettle();
            expect(paired, 0, reason: 'choosing a mode must not navigate yet');
            expect(
              find.text(copy.text('Continue with Pair up')),
              findsOneWidget,
            );
            expect(
              find.text(
                copy.text(
                  'Share your invite code. A dish becomes a match when you both swipe right.',
                ),
              ),
              findsOneWidget,
            );
            expect(action.hitTestable(), findsOneWidget);
            final position = tester.getRect(action);
            await tester.drag(
              find.byKey(const ValueKey('mode-selection-content')),
              const Offset(0, -100),
            );
            await tester.pumpAndSettle();
            expect(
              tester.getRect(action),
              position,
              reason: 'scrolling content must not move the action',
            );
            expect(
              position.bottom,
              lessThanOrEqualTo(size.height - AppDimensions.bottomNavHeight),
            );
            await tester.tap(action);
            expect(paired, 1);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          },
        );
      }
    }
  }

  for (final size in [const Size(320, 568), const Size(640, 320)]) {
    testWidgets('German action remains accessible with large text $size', (
      tester,
    ) async {
      var calls = 0;
      await mount(
        tester,
        size: size,
        locale: const Locale('de'),
        theme: ThemeMode.dark,
        scale: 2,
        solo: () => calls++,
        paired: () {},
      );
      final action = find.byKey(const ValueKey('mode-continue'));
      expect(action.hitTestable(), findsOneWidget);
      await tester.tap(action);
      expect(calls, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

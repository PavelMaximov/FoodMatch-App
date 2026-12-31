import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/core/theme/app_dimensions.dart';
import 'package:food_match/core/theme/app_theme.dart';
import 'package:food_match/data/models/dish.dart';
import 'package:food_match/data/models/measurement_system.dart';
import 'package:food_match/data/repositories/dish_repository.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/auth/logic/auth_provider.dart';
import 'package:food_match/features/dishes/logic/recipe_provider.dart';
import 'package:food_match/features/dishes/presentation/screens/recipe_detail_screen.dart';
import 'package:food_match/features/favorites/logic/favorites_provider.dart';
import 'package:food_match/features/premium/data/premium_repository.dart';
import 'package:food_match/features/premium/logic/premium_provider.dart';
import 'package:food_match/features/shopping_list/logic/shopping_list_provider.dart';
import 'package:food_match/l10n/app_localizations.dart';
import 'package:food_match/l10n/locale_controller.dart';
import 'package:provider/provider.dart';

import '../../helpers/dish_test_data.dart';
import '../../helpers/premium_test_fonts.dart';
import '../../helpers/store_fixture.dart';
import 'package:food_match/features/premium/logic/premium_purchase_coordinator.dart';

void main() {
  setUpAll(loadPremiumTestFonts);

  for (final withStore in [false, true]) {
    for (final (locale, textScale) in [
      for (final locale in LocaleController.supportedLocales)
        for (final textScale in [1.0, 2.0]) (locale, textScale),
    ]) {
      testWidgets(
        'recipe tabs and shopping action (store $withStore) fit in ${locale.languageCode} at ${textScale}x',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final dish = buildTestDish(
            imageUrl: '',
            ingredients: ['125 g mascarpone'],
            tags: ['Recipe tag'],
          );
          final api = ApiService();
          final repository = _DishRepository(api, dish);
          final copy = AppLocalizations(locale);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                if (withStore)
                  Provider<PremiumPurchaseCoordinator>.value(
                    value: const StoreFixture(),
                  ),
                ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
                ChangeNotifierProvider(
                  create: (_) => RecipeProvider(repository: repository),
                ),
                ChangeNotifierProvider(
                  create: (_) => FavoritesProvider(repository: repository),
                ),
                ChangeNotifierProvider(
                  create: (_) =>
                      PremiumProvider(repository: ApiPremiumRepository(api)),
                ),
                ChangeNotifierProvider(create: (_) => ShoppingListProvider()),
              ],
              child: MaterialApp(
                locale: locale,
                supportedLocales: LocaleController.supportedLocales,
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: locale.languageCode == 'de'
                    ? ThemeMode.dark
                    : ThemeMode.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: RecipeDetailScreen(dishId: dish.id, dish: dish),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final shoppingAction = find.widgetWithText(
            OutlinedButton,
            copy.text('Grocery list'),
          );
          expect(find.text('Recipe tag'), findsNothing);
          final ingredientCount = find.text(copy.count('ingredients', 1));
          expect(ingredientCount, findsOneWidget);
          if (!withStore) {
            expect(shoppingAction, findsNothing);
            expect(find.text('Premium'), findsNothing);
          } else {
            final countBounds = tester.getRect(ingredientCount);
            final actionBounds = tester.getRect(shoppingAction);
            final viewport = tester.getRect(find.byType(CustomScrollView));
            expect(actionBounds.left, greaterThan(countBounds.right));
            expect(actionBounds.right, viewport.right - AppDimensions.paddingM);
            expect(actionBounds.center.dy, closeTo(countBounds.center.dy, 1));
            expect(
              actionBounds.height,
              greaterThanOrEqualTo(kMinInteractiveDimension),
            );
            if (textScale == 1) {
              final pill = find.descendant(
                of: shoppingAction,
                matching: find.byType(Material),
              );
              expect(
                tester.getSize(pill).height,
                lessThan(kMinInteractiveDimension),
              );
            }
            expect(
              find.descendant(
                of: shoppingAction,
                matching: find.text('Premium'),
              ),
              findsOneWidget,
            );

            await tester.ensureVisible(shoppingAction);
            await tester.pumpAndSettle();
            expect(shoppingAction.hitTestable(), findsOneWidget);
            await tester.tap(shoppingAction);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            expect(
              find.text(copy.text('Grocery list is a Premium feature')),
              findsOneWidget,
            );
            await tester.tap(find.text(copy.text('Not now')));
            await tester.pumpAndSettle();
          }
          final instructions = find.text(copy.text('Instructions'));
          await tester.ensureVisible(instructions);
          await tester.pumpAndSettle();
          expect(instructions.hitTestable(), findsOneWidget);
          await tester.tap(instructions);
          await tester.pumpAndSettle();
          expect(
            find.text(copy.text('No instructions available yet.')),
            findsOneWidget,
          );
          expect(shoppingAction, findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  MeasurementSystemPreference get measurementSystemPreference =>
      MeasurementSystemPreference.auto;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DishRepository extends DishRepository {
  _DishRepository(super.api, this.dish);

  final Dish dish;

  @override
  Future<Dish> getDishById(String dishId) async => dish;
}

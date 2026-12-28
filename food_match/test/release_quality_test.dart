import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/core/errors/error_messages.dart';
import 'package:food_match/core/theme/app_theme.dart';
import 'package:food_match/core/theme/notification_theme.dart';
import 'package:food_match/core/widgets/food_match_notification_toast.dart';
import 'package:food_match/data/models/dish.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/recipes/domain/recipe_results_query.dart';
import 'package:food_match/l10n/app_localizations.dart';
import 'package:food_match/shared/widgets/cuisine_choices.dart';
import 'helpers/premium_test_fonts.dart';

void main() {
  setUpAll(loadPremiumTestFonts);
  const en = AppLocalizations(Locale('en'));
  const de = AppLocalizations(Locale('de'));
  test('unknown API diagnostics are never UI copy', () {
    for (final status in [null, 400, 409, 422, 500, 503]) {
      final result = ErrorMessages.fromApiException(
        ApiException('private diagnostic marker', statusCode: status),
        fallback: ErrorMessages.recipesFailed,
      );
      expect(result, isNot(contains('marker')));
      expect(de.error(result), isNot(de.error('unknown')));
    }
    expect(
      ErrorMessages.fromApiException(
        const ApiException('Connection is taking too long. Please try again.'),
      ),
      ErrorMessages.timeout,
    );
    expect(
      de.error(
        'This invite code has expired. Ask the host to create a new session.',
      ),
      contains('abgelaufen'),
    );
    expect(de.error('Your password is incorrect.'), contains('Passwort'));
  });
  test('long waits are explained without changing total-time filters', () {
    final dessert = Dish.fromJson({
      'prepTimeMinutes': 30,
      'cookTimeMinutes': 0,
      'totalTimeMinutes': 270,
    });
    expect(en.cardTime(dessert), 'Plan ahead');
    expect(de.timeBreakdown(dessert), 'Zubereitung 30 Min. · Wartezeit 4 Std.');
    expect(en.recipeTime(4540), '3 days 3 hr 40 min');
    expect(de.recipeTime(1440), '1 Tag');
    expect(
      const RecipeResultsQuery(maxTotalTime: 60).matches(dessert),
      isFalse,
    );
    expect(
      en.cardTime(
        Dish.fromJson({
          'prepTimeMinutes': 30,
          'cookTimeMinutes': 245,
          'totalTimeMinutes': 275,
        }),
      ),
      '4 hr 35 min',
    );
    expect(Dish.fromJson({'cookTime': 300}).planAhead, isFalse);
  });
  test('nested ingredients and amounts can be read from a cached map', () {
    final dish = Dish.fromJson({
      'sections': [
        {
          'components': [
            {
              'ingredient': {'name': 'sugar'},
              'measurements': [
                {'quantity': '20', 'unit': 'g'},
              ],
            },
          ],
        },
      ],
    });
    final saved = Dish.fromJson(
      dish.toJson(),
    ).sections.single.components.single;
    expect(saved.ingredient.name, 'sugar');
    expect(saved.measurements.single.quantity, '20');
  });
  testWidgets(
    'a collapsed cuisine selection keeps active presets and exact filters',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuisineChoices(
              options: const ['Italian', 'Italian American', 'British'],
              selected: const {'British'},
              builder: (values) =>
                  Column(children: values.map((v) => Text(v)).toList()),
            ),
          ),
        ),
      );
      expect(find.text('British'), findsOneWidget);
      expect(find.text('Italian American'), findsNothing);
      await tester.tap(find.text('More cuisines'));
      await tester.pumpAndSettle();
      expect(find.text('Italian American'), findsOneWidget);
      final filter = const RecipeResultsQuery().refine(
        cuisines: {'Italian American'},
      )!;
      expect(filter.matches(Dish.fromJson({'cuisine': 'italian'})), isFalse);
      expect(
        filter.matches(Dish.fromJson({'cuisine': 'italian_american'})),
        isTrue,
      );
    },
  );
  testWidgets(
    'toast protects both title and subtitle in light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SizedBox(
                width: 280,
                child: FoodMatchNotificationToast(
                  type: FoodMatchNotificationType.error,
                  title: 'private marker',
                  message: 'another marker',
                ),
              ),
            ),
          ),
        );
        expect(find.textContaining('marker'), findsNothing);
        expect(find.text(en.error('unknown')), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      }
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/core/theme/app_theme.dart';
import 'package:food_match/data/repositories/dish_repository.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/favorites/logic/favorites_provider.dart';
import 'package:food_match/features/recipes/presentation/screens/recipes_screen.dart';
import 'package:food_match/shared/widgets/recipe_filter_bottom_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/premium_test_fonts.dart';

void main() {
  setUpAll(loadPremiumTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('opening a popular category shows only matching dishes', (
    tester,
  ) async {
    final api = _CatalogApi([
      {
        'id': 'right',
        'name': 'Quick soup',
        'effort': 'easy',
        'totalTimeMinutes': 25,
      },
      {
        'id': 'wrong',
        'name': 'Difficult soup',
        'effort': 'hard',
        'totalTimeMinutes': 25,
      },
    ]);
    await _mount(tester, api, const RecipesScreen());

    final category = find.text('Quick & easy');
    await tester.ensureVisible(category);
    await tester.pumpAndSettle();
    await tester.tap(category);
    await tester.pumpAndSettle();

    expect(api.requests.last['effort'], 'easy');
    expect(api.requests.last['maxTotalTime'], '30');
    expect(find.text('Quick soup'), findsOneWidget);
    expect(find.text('Difficult soup'), findsNothing);
  });

  testWidgets('manual recipe filters send and enforce all selected values', (
    tester,
  ) async {
    final matching = <String, Object>{
      'id': 'right',
      'name': 'Quick lunch',
      'cuisine': 'eastern_eu',
      'tags': ['lunch'],
      'effort': 'easy',
      'totalTimeMinutes': 28,
    };
    final api = _CatalogApi([
      matching,
      {
        ...matching,
        'id': 'wrong-meal',
        'name': 'Quick dinner',
        'tags': ['dinner'],
      },
      {
        ...matching,
        'id': 'wrong-time',
        'name': 'Long lunch',
        'totalTimeMinutes': 65,
      },
      {
        ...matching,
        'id': 'wrong-effort',
        'name': 'Hard lunch',
        'effort': 'hard',
      },
      {
        ...matching,
        'id': 'wrong-cuisine',
        'name': 'French lunch',
        'cuisine': 'french',
      },
    ]);
    await _mount(
      tester,
      api,
      RecipeResultsPage(
        title: 'All Recipes',
        availableCuisines: const ['Eastern EU', 'French'],
        onFavoriteTap: (_) async {},
      ),
    );

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    for (final label in ['Lunch', 'Easy', 'Eastern European']) {
      final chip = find.descendant(
        of: find.byType(RecipeFilterBottomSheet),
        matching: find.text(label),
      );
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }
    final slider = find.byType(Slider);
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final track = tester.getRect(slider);
    await tester.tapAt(Offset(track.left + track.width / 3, track.center.dy));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(api.requests.last, containsPair('mealType', 'lunch'));
    expect(api.requests.last, containsPair('cuisine', 'eastern eu'));
    expect(api.requests.last, containsPair('effort', 'easy'));
    expect(api.requests.last, containsPair('maxTotalTime', '30'));
    expect(find.text('Quick lunch'), findsOneWidget);
    for (final name in [
      'Quick dinner',
      'Long lunch',
      'Hard lunch',
      'French lunch',
    ]) {
      expect(find.text(name), findsNothing);
    }
  });
}

Future<void> _mount(WidgetTester tester, _CatalogApi api, Widget home) async {
  tester.view.physicalSize = const Size(430, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repository = DishRepository(api);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<DishRepository>.value(value: repository),
        ChangeNotifierProvider(
          create: (_) => FavoritesProvider(repository: repository),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await tester.pumpAndSettle();
}

class _CatalogApi extends ApiService {
  _CatalogApi(this.rows);

  final List<Map<String, Object>> rows;
  final requests = <Map<String, String>>[];

  @override
  Future<dynamic> get(String endpoint) async {
    final query = Uri.parse(endpoint).queryParameters;
    requests.add(query);
    if (query['limit'] == 'all') return {'dishes': rows};
    return {'items': rows, 'total': rows.length, 'hasMore': false};
  }
}

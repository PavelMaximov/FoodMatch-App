import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/data/models/dish.dart';
import 'package:food_match/features/recipes/domain/recipe_results_query.dart';

Dish dish(Map<String, Object> metadata) =>
    Dish.fromJson({'id': 'recipe', 'name': 'Recipe', ...metadata});

void main() {
  RecipeResultsQuery category(String id) =>
      recipeCategories.singleWhere((value) => value.id == id).query;

  final fixtures = <String, (Map<String, Object>, Map<String, Object>)>{
    'quick_easy': (
      {'effort': ' Easy ', 'totalTimeMinutes': 30},
      {'effort': 'hard', 'totalTimeMinutes': 20},
    ),
    'comfort_food': (
      {
        'mood': [' Comfort '],
      },
      {
        'mood': ['healthy'],
      },
    ),
    'healthy_choices': (
      {
        'mood': ['healthy'],
      },
      {
        'mood': ['indulgent'],
        'calories': 'low',
      },
    ),
    'party_snacks': (
      {
        'type': 'Snack',
        'mood': ['festive'],
      },
      {
        'type': 'main',
        'mood': ['festive'],
      },
    ),
    'under_30': (
      {'totalTimeMinutes': 29},
      {'totalTimeMinutes': 30, 'cookTime': 10},
    ),
    'five_ingredients': (
      {
        'ingredients': ['a', 'b', 'c', 'd', 'e'],
      },
      {
        'ingredients': ['a', 'b', 'c', 'd', 'e', 'f'],
      },
    ),
    'popular': ({'popular': true}, {'popular': false}),
    'vegetarian': (
      {
        'diet': ['vegan'],
      },
      {
        'diet': ['pescatarian'],
      },
    ),
    'soups': ({'type': 'soup'}, {'type': 'stew'}),
    'desserts': ({'type': 'dessert'}, {'type': 'snack'}),
    'german': ({'cuisine': 'German'}, {'cuisine': 'Balkan'}),
    'asian': ({'cuisine': 'Indian'}, {'cuisine': 'Italian'}),
  };

  for (final config in recipeCategories) {
    test('${config.title} includes only matching recipes', () {
      final (included, excluded) = fixtures[config.id]!;
      expect(config.query.matches(dish(included)), isTrue);
      expect(config.query.matches(dish(excluded)), isFalse);
    });
  }

  test('manual filters use canonical cuisines, meal tags and total time', () {
    final query = const RecipeResultsQuery().refine(
      cuisines: {'Eastern EU', 'Japanese'},
      meal: 'Lunch',
      difficulty: 'Easy',
      maxTime: 30,
    )!;
    final matching = <String, Object>{
      'cuisine': 'eastern_eu',
      'tags': ['lunch'],
      'effort': 'easy',
      'prepTimeMinutes': 12,
      'cookTimeMinutes': 15,
      'cookTime': 15,
    };
    expect(query.matches(dish(matching)), isTrue);
    expect(query.matches(dish({...matching, 'prepTimeMinutes': 20})), isFalse);
    expect(
      query.matches(
        dish({
          ...matching,
          'tags': ['dinner'],
        }),
      ),
      isFalse,
    );
    expect(query.matches(dish({...matching, 'effort': 'medium'})), isFalse);
    expect(query.matches(dish({...matching, 'cuisine': 'German'})), isFalse);
    expect(query.matches(dish({})), isFalse);
  });

  test('manual filters narrow category criteria', () {
    expect(
      category('asian').refine(cuisines: {'German'}, maxTime: null),
      isNull,
    );
    expect(
      category(
        'asian',
      ).refine(cuisines: {'Italian', 'Japanese'}, maxTime: null)?.cuisine,
      'japanese',
    );
    expect(
      category('quick_easy').refine(cuisines: {}, difficulty: 'Hard'),
      isNull,
    );
    expect(
      category('under_30').refine(cuisines: {}, maxTime: 60)?.maxTotalTime,
      29,
    );
  });

  test('five-ingredient category counts components in every section', () {
    final recipe = dish({
      'sections': [
        {
          'components': List.generate(
            4,
            (i) => {
              'ingredient': {'name': 'base $i'},
            },
          ),
        },
        {
          'components': List.generate(
            2,
            (i) => {
              'ingredient': {'name': 'sauce $i'},
            },
          ),
        },
      ],
    });
    expect(recipe.sections.length, 2);
    expect(category('five_ingredients').matches(recipe), isFalse);
  });

  test(
    'missing ingredient counts do not match the five-ingredient category',
    () {
      expect(category('five_ingredients').matches(dish({})), isFalse);
    },
  );
}

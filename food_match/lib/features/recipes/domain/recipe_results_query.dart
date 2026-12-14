import 'dart:math' as math;

import '../../../data/models/dish.dart';

enum MealTabType { breakfast, lunch, dinner, snack }

String normalizeRecipeLabel(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[_\s-]+'), ' ').trim();

Set<String> _cuisineValues(Iterable<String> values) =>
    values.map(normalizeRecipeLabel).where((value) => value.isNotEmpty).toSet();

class RecipeResultsQuery {
  const RecipeResultsQuery({
    this.cuisine,
    this.type,
    this.mealType,
    this.mood = const <String>[],
    this.diet = const <String>[],
    this.effort,
    this.popular,
    this.maxTotalTime,
    this.maxIngredients,
    this.sort = 'default',
  });

  final String? cuisine;
  final String? type;
  final String? mealType;
  final List<String> mood;
  final List<String> diet;
  final String? effort;
  final bool? popular;
  final int? maxTotalTime;
  final int? maxIngredients;
  final String sort;

  RecipeResultsQuery? refine({
    required Set<String> cuisines,
    String? meal,
    String? difficulty,
    int? maxTime,
  }) {
    final categoryCuisines = _cuisineValues(cuisine?.split(',') ?? const []);
    final selectedCuisines = _cuisineValues(cuisines);
    if (categoryCuisines.isNotEmpty && selectedCuisines.isNotEmpty) {
      selectedCuisines.retainAll(categoryCuisines);
      if (selectedCuisines.isEmpty) return null;
    }
    final selectedMeal = meal == null ? null : normalizeRecipeLabel(meal);
    if (mealType != null && selectedMeal != null && mealType != selectedMeal) {
      return null;
    }
    final selectedEffort = difficulty == null
        ? null
        : normalizeRecipeLabel(difficulty);
    if (effort != null && selectedEffort != null && effort != selectedEffort) {
      return null;
    }

    return RecipeResultsQuery(
      cuisine: selectedCuisines.isEmpty ? cuisine : selectedCuisines.join(','),
      type: type,
      mealType: selectedMeal ?? mealType,
      mood: mood,
      diet: diet,
      effort: selectedEffort ?? effort,
      popular: popular,
      maxTotalTime: maxTime == null || maxTotalTime == null
          ? maxTime ?? maxTotalTime
          : math.min(maxTime, maxTotalTime!),
      maxIngredients: maxIngredients,
      sort: sort,
    );
  }

  bool matches(Dish dish) {
    if (cuisine != null &&
        !_cuisineValues(
          cuisine!.split(','),
        ).contains(normalizeRecipeLabel(dish.cuisine))) {
      return false;
    }
    if (type != null && normalizeRecipeLabel(dish.type) != type) return false;
    if (effort != null && normalizeRecipeLabel(dish.effort) != effort) {
      return false;
    }
    if (popular != null && dish.popular != popular) return false;
    if (mood.isNotEmpty &&
        !dish.mood.map(normalizeRecipeLabel).any(mood.contains)) {
      return false;
    }
    if (diet.isNotEmpty) {
      final dishDiets = dish.diet.map(normalizeRecipeLabel).toSet();
      if (dishDiets.contains('vegan')) dishDiets.add('vegetarian');
      if (!dishDiets.containsAll(diet)) return false;
    }
    if (mealType != null &&
        ![dish.type, ...dish.mood, ...dish.tags]
            .expand((value) => value.split(RegExp(r'[/,&|]+')))
            .map(normalizeRecipeLabel)
            .contains(mealType)) {
      return false;
    }
    if (maxTotalTime != null) {
      final minutes = dish.resolvedTotalTimeMinutes;
      if (minutes <= 0 || minutes > maxTotalTime!) return false;
    }
    if (maxIngredients != null) {
      final count = dish.ingredients.isNotEmpty
          ? dish.ingredients.length
          : dish.sections.fold<int>(
              0,
              (sum, section) => sum + section.components.length,
            );
      if (count == 0 || count > maxIngredients!) return false;
    }
    return true;
  }
}

class RecipeCategoryConfig {
  const RecipeCategoryConfig({
    required this.id,
    required this.title,
    required this.query,
  });

  final String id;
  final String title;
  final RecipeResultsQuery query;
}

const recipeCategories = <RecipeCategoryConfig>[
  RecipeCategoryConfig(
    id: 'quick_easy',
    title: 'Quick & Easy',
    query: RecipeResultsQuery(
      effort: 'easy',
      maxTotalTime: 30,
      sort: 'cookTime',
    ),
  ),
  RecipeCategoryConfig(
    id: 'comfort_food',
    title: 'Comfort Food',
    query: RecipeResultsQuery(mood: ['comfort']),
  ),
  RecipeCategoryConfig(
    id: 'healthy_choices',
    title: 'Healthy Choices',
    query: RecipeResultsQuery(mood: ['healthy']),
  ),
  RecipeCategoryConfig(
    id: 'party_snacks',
    title: 'Party Snacks',
    query: RecipeResultsQuery(type: 'snack', mood: ['festive']),
  ),
  RecipeCategoryConfig(
    id: 'under_30',
    title: 'Under 30 Minutes',
    query: RecipeResultsQuery(maxTotalTime: 29, sort: 'cookTime'),
  ),
  RecipeCategoryConfig(
    id: 'five_ingredients',
    title: '5 Ingredients',
    query: RecipeResultsQuery(maxIngredients: 5),
  ),
  RecipeCategoryConfig(
    id: 'popular',
    title: 'Most Popular',
    query: RecipeResultsQuery(popular: true, sort: 'popular'),
  ),
  RecipeCategoryConfig(
    id: 'vegetarian',
    title: 'Vegetarian',
    query: RecipeResultsQuery(diet: ['vegetarian']),
  ),
  RecipeCategoryConfig(
    id: 'soups',
    title: 'Soups',
    query: RecipeResultsQuery(type: 'soup'),
  ),
  RecipeCategoryConfig(
    id: 'desserts',
    title: 'Desserts',
    query: RecipeResultsQuery(type: 'dessert'),
  ),
  RecipeCategoryConfig(
    id: 'german',
    title: 'German Favourite',
    query: RecipeResultsQuery(cuisine: 'german'),
  ),
  RecipeCategoryConfig(
    id: 'asian',
    title: 'Asian Flavours',
    query: RecipeResultsQuery(
      cuisine: 'asian,central_asian,indian,japanese,vietnamese',
    ),
  ),
];

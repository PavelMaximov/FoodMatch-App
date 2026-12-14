import assert from 'assert';
import { AppError } from '../core/errors/AppError';
import { UserSavedDishRepository } from '../domain/repositories/UserSavedDishRepository';
import {
  buildIngredientDisplayStrings,
  CatalogDish,
  customDishImageUrl,
  customDishSource,
  mapCatalogDish,
  PostgresDishRepository,
} from '../infrastructure/postgres/repositories/PostgresCatalogRepositories';
import { toDishDto } from '../modules/dishes/dto/dishDto';
import { DishListOptions, paginateDishes } from '../modules/dishes/services/dishListFilters';
import { UserSavedDishService } from '../modules/users/services/userSavedDishService';

const ingredientComponents = [
  { id: 'chicken', rawText: 'chicken breast', quantity: '500', unit: 'g', ingredientName: 'chicken breast' },
  { id: 'salt-raw', rawText: 'Salt, to taste', quantity: '1', unit: 'tsp', ingredientName: 'salt' },
  { id: 'rice', quantity: '1', unit: 'cup', ingredientName: 'rice' },
  { id: 'salt-measured', quantity: '0.5', unit: 'tsp', ingredientName: 'salt' },
  { id: 'parsley', ingredientName: 'Parsley' },
  { id: 'oil-display', rawText: '2 tbsp', quantity: '2', unit: 'tbsp', displaySingular: 'olive oil' },
  { id: 'oil-complete', rawText: '2 tbsp olive oil', quantity: '2', unit: 'tbsp', displaySingular: 'olive oil' },
  { id: 'parsley-display', displaySingular: 'Parsley' },
  { id: 'eggs-raw-name', rawText: 'eggs', quantity: '4', unit: 'piece' },
  { id: 'beef-raw-name', rawText: 'beef sirloin', quantity: '250', unit: 'g' },
  { id: 'mustard-display', quantity: '1', unit: 'tsp', displaySingular: 'mustard' },
  { id: 'cream-raw-name', rawText: 'sour cream', quantity: '100', unit: 'g' },
];
const expectedIngredients = [
  '500 g chicken breast',
  'Salt, to taste',
  '1 cup rice',
  '0.5 tsp salt',
  'Parsley',
  '2 tbsp olive oil',
  '2 tbsp olive oil',
  'Parsley',
  '4 piece eggs',
  '250 g beef sirloin',
  '1 tsp mustard',
  '100 g sour cream',
];

assert.deepEqual(
  buildIngredientDisplayStrings('fixture', ingredientComponents),
  expectedIngredients,
  'ingredient display must prefer raw text, then measurements, then ingredient name, in input order',
);
for (const measurementOnly of ['4 piece', '250 g', '1 tsp', '100 g', '500 g', '1 cup', '2 tbsp']) {
  assert(
    !buildIngredientDisplayStrings('fixture', ingredientComponents).includes(measurementOnly),
    `measurement-only output must be rejected when a name exists: ${measurementOnly}`,
  );
}

const dish = mapCatalogDish({
  id: '11111111-1111-4111-8111-111111111111', legacy_mongo_id: 'legacy-dish',
  name: 'Test dish', description: 'Catalog fixture', image_url: 'https://example.invalid/dish.jpg',
  cuisine: 'Test', type: 'Dinner', mood: [], diet: [], source: ['catalog'], season: [], popular: false,
  ingredient_components: ingredientComponents,
  steps: [{ step: 1, text: 'First step' }, { step: 2, text: 'Second step' }],
  created_at: new Date().toISOString(), updated_at: new Date().toISOString(),
});

function verifyRecipeFilters() {
  const easternLunch = {
    ...dish, id: 'eastern-lunch', name: 'Carrot soup', cuisine: 'eastern_eu', type: 'soup',
    content_translations: { de: { strings: { 'Carrot soup': 'Karottensuppe' } } },
    total_time_tier: { tier: 'under_30_minutes', display_tier: 'Under 30 min' },
    tags: ['Lunch'], mood: [' Comfort ', 'healthy'], effort: 'easy',
    cookTime: 10, cook_time_minutes: 10, prep_time_minutes: 15,
    total_time_minutes: null, diet: ['vegan'], popular: true,
    ingredients: ['carrots', 'peas', 'celery', 'potatoes', 'stock'],
    nutrition: { calories: 280 }, season: ['Winter'],
  };
  const japaneseSnack = {
    ...easternLunch, id: 'japanese-snack', name: 'Rice snack', cuisine: 'Japanese', type: 'snack',
    total_time_tier: { tier: 'under_45_minutes', display_tier: 'Under 45 min' },
    tags: ['snack'], effort: 'hard', mood: ['festive'], popular: false, diet: [],
    cookTime: 5, cook_time_minutes: 5, prep_time_minutes: 25,
    ingredients: [...easternLunch.ingredients, 'soy sauce'],
  };
  const unknownDinner = {
    ...easternLunch, id: 'unknown-dinner', name: 'Unknown dinner', tags: ['dinner'], type: 'main',
    total_time_tier: null,
    mood: [], effort: '', popular: false, diet: [], ingredients: [],
    cookTime: 0, cook_time_minutes: null, prep_time_minutes: null, nutrition: null,
  };
  const catalog = [japaneseSnack, unknownDinner, easternLunch];
  const ids = (filters: Partial<DishListOptions>) =>
    paginateDishes(catalog, { limit: 20, offset: 0, ...filters }).items.map(item => item.id);
  assert.deepEqual(ids({ cuisine: ['Eastern EU'], mealType: ['lunch'], effort: 'Easy', maxTotalTime: 25 }), ['eastern-lunch']);
  assert.deepEqual(ids({ cuisine: ['eastern-eu', 'japanese'], type: ['snack'], mood: ['festive'] }), ['japanese-snack']);
  assert.deepEqual(ids({ mood: ['healthy'], maxIngredients: 5, maxCalories: 280 }), ['eastern-lunch']);
  assert.deepEqual(ids({ search: 'Karottensuppe', mealType: ['lunch'], cuisine: ['eastern_eu'] }), ['eastern-lunch']);
  assert.deepEqual(ids({ timeTier: ['under_30_minutes'] }), ['eastern-lunch']);
  assert.deepEqual(ids({ diet: ['vegetarian'], popular: true, source: 'catalog', season: ['winter'] }), ['eastern-lunch']);
  assert.deepEqual(ids({ maxTotalTime: 29 }), ['eastern-lunch'], 'include prep and exclude exactly 30 minutes and unknown times');
  assert.deepEqual(ids({ maxTotalTime: 30, sort: 'cookTime' }), ['eastern-lunch', 'japanese-snack']);
  assert.deepEqual(ids({ maxIngredients: 5 }), ['eastern-lunch'], 'missing ingredient lists do not qualify');
  assert.deepEqual(ids({ minCalories: 280, maxCalories: 280 }), ['japanese-snack', 'eastern-lunch']);
  const page = paginateDishes(catalog, { limit: 1, offset: 0, maxTotalTime: 30, sort: 'cookTime' });
  assert.equal(page.items[0].id, 'eastern-lunch');
  assert.equal(page.items[0].totalTimeMinutes, 25);
  assert.equal(page.total, 2);
  assert.equal(page.hasMore, true);
  assert.deepEqual(ids({ limit: 1, offset: 1, maxTotalTime: 30, sort: 'cookTime' }), ['japanese-snack']);
}

class MemorySavedDishes implements UserSavedDishRepository {
  readonly rows = new Set<string>();
  async save(userId: string, dishId: string) { this.rows.add(`${userId}:${dishId}`); }
  async remove(userId: string, dishId: string) { return this.rows.delete(`${userId}:${dishId}`); }
  async listDishIds(userId: string) { return [...this.rows].filter((row) => row.startsWith(`${userId}:`)).map((row) => row.slice(userId.length + 1)); }
  async isSaved(userId: string, dishId: string) { return this.rows.has(`${userId}:${dishId}`); }
}

const dishes = {
  async getByPublicId(id: string): Promise<CatalogDish | null> { return id === String(dish.id) || id === dish.sourceId ? dish : null; },
  async getByIds(ids: string[]) { return ids.includes(String(dish.id)) ? [dish] : []; },
};

async function run() {
  verifyRecipeFilters();
  assert.deepEqual(toDishDto({ ...dish, nutrition: { calories: 380 } })?.nutrition, { calories: 380 });
  assert.deepEqual(toDishDto({ ...dish, nutrition: {
    calories: 380, estimated: true, basis: 'per_serving', referenceRevision: 'internal',
  } })?.nutrition, { calories: 380, estimated: true, basis: 'per_serving' });
  assert.deepEqual(toDishDto({ ...dish, nutrition: {
    calories: 380, estimated: true, basis: 'per_100g',
  } })?.nutrition, { calories: 380 }, 'never present a per-100g estimate as a serving');
  const listQueries: string[] = [];
  const listRepository = new PostgresDishRepository((async (text: string) => {
    listQueries.push(text);
    if (text.startsWith('select d.*')) return { rows: [dish] } as any;
    return { rows: [] } as any;
  }) as any);
  assert.equal((await listRepository.list()).length, 1, 'batched catalog list must map base rows');
  assert.equal(listQueries.length, 3, 'catalog list must use one base and two batched hydration queries');
  listQueries.length = 0;
  const lightweight = await listRepository.listLightweight();
  assert.equal(lightweight.length, 1, 'lightweight catalog list must map card rows');
  assert.deepEqual(lightweight[0].ingredients, expectedIngredients, 'lightweight catalog list must retain exclusion ingredient names');
  assert.equal(lightweight[0].steps.length, 0, 'lightweight catalog list must not hydrate instructions');
  assert.equal(listQueries.length, 2, 'lightweight catalog list must use parallel base and exclusion-index queries');
  assert(listQueries[0].includes('from dish_tags'), 'lightweight list must load catalog tags for meal filters');
  assert(!listQueries.some((query) => query.includes('dish_component_measurements')), 'lightweight catalog must skip measurement hydration');
  assert(!listQueries.some((query) => query.includes('dish_instructions')), 'lightweight catalog must skip instruction hydration');

  const saved = new MemorySavedDishes();
  const service = new UserSavedDishService(saved, dishes);
  const user = '22222222-2222-4222-8222-222222222222';
  await service.addSavedDish(user, 'legacy-dish');
  await service.addSavedDish(user, 'legacy-dish');
  assert.equal(saved.rows.size, 1, 'saving twice must be idempotent');
  const favorites = await service.listSavedDishes(user);
  assert.deepEqual(
    favorites[0].ingredients,
    [...new Set(expectedIngredients)],
    'saved dishes must return full unique ingredient displays',
  );
  assert.deepEqual(favorites[0].steps.map((step) => step.step), [1, 2]);
  await service.removeSavedDish(user, String(dish.id));
  assert.equal((await service.listSavedDishes(user)).length, 0);
  await assert.rejects(() => service.addSavedDish(user, 'missing'),
    (error: unknown) => error instanceof AppError && error.code === 'SAVED_DISH_DISH_NOT_FOUND');

  const customDto = toDishDto(mapCatalogDish({ ...dish, id: '33333333-3333-4333-8333-333333333333',
    imageUrl: customDishImageUrl(undefined), image_url: '', source: customDishSource([]), isCustom: true,
    ingredient_components: [{ rawText: '2 large carrots', ingredientName: 'carrots' }] }));
  assert(customDto);
  assert.deepEqual(customDto.ingredients, ['2 large carrots']);
  assert.equal(customDto.imageUrl, '');
  assert(customDto.source.includes('user'));
  for (const key of ['id','name','description','imageUrl','cuisine','type','mood','diet','ingredients','cookTime','calories','effort','source','servings','season','popular','steps']) {
    assert(key in customDto, `public Dish DTO field missing: ${key}`);
  }
  console.log('PASS full ingredient displays, ordering, saved dishes, custom dishes, and public DTO compatibility');
}

run().catch((error) => { console.error(error); process.exit(1); });

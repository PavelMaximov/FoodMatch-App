import { contentSearchText } from '../dto/dishContentTranslations';
import { DishDto, toDishDto } from '../dto/dishDto';
import type { CatalogDish } from '../../../infrastructure/postgres/repositories/PostgresCatalogRepositories';

export interface DishListOptions {
  limit: number;
  offset: number;
  sort?: string;
  search?: string;
  cuisine?: string[];
  type?: string[];
  mood?: string[];
  diet?: string[];
  effort?: string;
  popular?: boolean;
  source?: string;
  season?: string[];
  mealType?: string[];
  maxCookTime?: number;
  maxTotalTime?: number;
  timeTier?: string[];
  maxIngredients?: number;
  minCalories?: number;
  maxCalories?: number;
}

export interface PaginatedDishResult {
  items: DishDto[];
  total: number;
  limit: number;
  offset: number;
  hasMore: boolean;
}

function normalizeLabel(value: string): string {
  return value.toLowerCase().replace(/[_\s-]+/g, ' ').trim();
}

const normalizedSet = (labels?: string[]) => new Set(labels?.map(normalizeLabel).filter(Boolean));

export function paginateDishes(rows: CatalogDish[], options: DishListOptions): PaginatedDishResult {
  const cuisines = normalizedSet(options.cuisine);
  const types = normalizedSet(options.type);
  const moods = normalizedSet(options.mood);
  const diets = [...normalizedSet(options.diet)];
  const meals = normalizedSet(options.mealType);
  const seasons = normalizedSet(options.season);
  const timeTiers = normalizedSet(options.timeTier);
  const search = options.search?.trim().toLowerCase();
  const effort = normalizeLabel(options.effort ?? '');
  const source = normalizeLabel(options.source ?? '');
  const { maxCookTime, maxTotalTime, maxIngredients, minCalories, maxCalories } = options;
  const items: DishDto[] = [];

  for (const row of rows) {
    if (search && !contentSearchText(row).includes(search)) continue;
    const dish = toDishDto(row);
    if (!dish) continue;

    if (cuisines.size && !cuisines.has(normalizeLabel(dish.cuisine))) continue;
    if (types.size && !types.has(normalizeLabel(dish.type))) continue;
    if (moods.size && !dish.mood.some(mood => moods.has(normalizeLabel(mood)))) continue;
    if (effort && normalizeLabel(dish.effort) !== effort) continue;
    if (options.popular !== undefined && dish.popular !== options.popular) continue;
    if (source && !dish.source.some(value => normalizeLabel(value) === source)) continue;
    if (seasons.size && !dish.season.some(season => seasons.has(normalizeLabel(season)))) continue;

    if (diets.length) {
      const dishDiets = normalizedSet(dish.diet);
      if (dishDiets.has('vegan')) dishDiets.add('vegetarian');
      if (!diets.every(diet => dishDiets.has(diet))) continue;
    }
    if (meals.size && ![dish.type, ...dish.tags, ...dish.mood].some(
      value => value.split(/[\/,&|]+/).some(label => meals.has(normalizeLabel(label))),
    )) continue;

    const cookTime = dish.cookTimeMinutes || dish.cookTime;
    if (maxCookTime !== undefined && (cookTime <= 0 || cookTime > maxCookTime)) continue;
    const totalTime = dish.totalTimeMinutes;
    if (maxTotalTime !== undefined && (totalTime <= 0 || totalTime > maxTotalTime)) continue;
    if (timeTiers.size) {
      const tier = row.total_time_tier?.tier ?? row.totalTimeTier?.tier ?? '';
      const displayTier = dish.totalTimeTier?.displayTier ?? '';
      if (!timeTiers.has(normalizeLabel(String(tier))) && !timeTiers.has(normalizeLabel(displayTier))) continue;
    }
    if (maxIngredients !== undefined && (!dish.ingredients.length || dish.ingredients.length > maxIngredients)) continue;
    if (minCalories !== undefined || maxCalories !== undefined) {
      const legacyCalories = dish.calories.match(/^\s*(\d+)\s*(?:kcal)?\s*$/i);
      const calories = dish.nutrition?.calories ?? Number(legacyCalories?.[1] ?? 0);
      if (calories <= 0 || calories < (minCalories ?? 0) || calories > (maxCalories ?? Infinity)) continue;
    }
    items.push(dish);
  }

  if (options.sort === 'cookTime') {
    items.sort((a, b) => (a.totalTimeMinutes || Infinity) - (b.totalTimeMinutes || Infinity)
      || a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
  } else if (options.sort === 'popular') {
    items.sort((a, b) => Number(b.popular) - Number(a.popular) || b.qualityScore - a.qualityScore);
  }

  const { limit, offset } = options;
  return { items: items.slice(offset, offset + limit), total: items.length, limit, offset, hasMore: offset + limit < items.length };
}

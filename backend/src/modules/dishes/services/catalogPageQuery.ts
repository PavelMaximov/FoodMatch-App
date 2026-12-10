import type { DishListOptions } from './dishService';

export function catalogPageQuery(userId: string, options: DishListOptions) {
  const values: unknown[] = [userId];
  const param = (value: unknown) => { values.push(value); return `$${values.length}`; };
  const where = ["d.status in ('approved','active')", "(d.visibility='public' or d.owner_id=$1)"];
  for (const [column, selected] of [['cuisine', options.cuisine], ['type', options.type]] as const) {
    if (selected?.length) where.push(`lower(coalesce(d.${column},''))=any(${param(selected.map(x => x.toLowerCase()))}::text[])`);
  }
  if (options.diet?.length) where.push(`array(select lower(x) from unnest(d.diet) x) @> ${param(options.diet.map(x => x.toLowerCase()))}::text[]`);
  if (options.popular !== undefined) where.push(`d.popular=${param(options.popular)}`);
  if (options.maxCookTime) where.push(`coalesce(d.cook_time_minutes,d.total_time_minutes,0)<=${param(options.maxCookTime)}`);
  if (options.search) {
    const ingredientName = "coalesce(nullif(btrim(c.ingredient_name),''),nullif(btrim(c.original_text),''),nullif(btrim(c.raw_text),''))";
    where.push(`position(lower(${param(options.search)}) in lower(concat_ws(' ',d.name,d.description,
      (select string_agg(${ingredientName},' ' order by s.position,c.position)
        from dish_components c join dish_sections s on s.id=c.section_id where c.dish_id=d.id),
      (select string_agg(t.value,' ') from jsonb_each_text(
        case when not d.is_custom and jsonb_typeof(d.content_translations->'de'->'strings')='object'
          then d.content_translations->'de'->'strings' else '{}'::jsonb end) t
        where t.key=d.name or t.key=d.description or exists(
          select 1 from dish_components c where c.dish_id=d.id and t.key=${ingredientName})))))>0`);
  }
  const order = options.sort === 'cookTime'
    ? 'coalesce(d.cook_time_minutes,d.total_time_minutes,0),d.name,d.id'
    : 'd.updated_at desc,d.id';
  const limit = param(Math.min(50, Math.max(1, options.limit)));
  const offset = param(Math.max(0, options.offset));
  return { values, text: `with filtered as materialized (
      select d.* from dishes d where ${where.join(' and ')}
    ), page as (select d.* from filtered d order by ${order} limit ${limit} offset ${offset})
    select (select count(*)::int from filtered) as total,
      coalesce(jsonb_agg(to_jsonb(d) || jsonb_build_object('ingredients',coalesce((
        select jsonb_agg(coalesce(nullif(btrim(c.ingredient_name),''),nullif(btrim(c.original_text),''),nullif(btrim(c.raw_text),'')) order by s.position,c.position)
        from dish_components c join dish_sections s on s.id=c.section_id where c.dish_id=d.id
      ),'[]'::jsonb)) order by ${order}) filter(where d.id is not null),'[]'::jsonb) as items
    from page d` };
}

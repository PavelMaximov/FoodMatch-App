-- Run after importing the public catalogue. An empty catalogue is not ready.
with catalog as (
  select * from public.dishes where not is_custom and visibility='public' and status='approved'
), instructions as (
  select i.dish_id, count(*) as steps,
         count(*) filter (where coalesce(trim(d.content_translations->'de'->'strings'->>i.display_text),'')='') as untranslated
  from public.dish_instructions i join catalog d on i.dish_id=d.id group by i.dish_id
)
select count(*) as recipes, count(distinct lower(trim(d.name))) as distinct_names,
  count(*) filter (where coalesce(d.total_time_minutes,0)<=0 or d.total_time_minutes < d.prep_time_minutes + d.cook_time_minutes
    or d.prep_time_minutes is null or d.cook_time_minutes is null
    or coalesce(d.num_servings,0)<=0 or coalesce(d.image_url,'') not like 'https://%'
    or coalesce(trim(d.cuisine),'')='') as invalid_metadata,
  count(*) filter (where not exists (select from public.dish_components c where c.dish_id=d.id)
    or i.steps is null) as incomplete_recipes,
  count(*) filter (where coalesce(trim(d.content_translations->'de'->'strings'->>d.name),'')=''
    or coalesce(trim(d.content_translations->'de'->'strings'->>d.description),'')='') as untranslated_summaries,
  sum(i.steps) as steps, sum(i.untranslated) as untranslated_steps
from catalog d left join instructions i on i.dish_id=d.id;

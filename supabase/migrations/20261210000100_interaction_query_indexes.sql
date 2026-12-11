-- Supporting indexes only; no access policies or user/session data change.
create index if not exists dish_components_dish_id_idx on public.dish_components(dish_id);
create index if not exists ingredients_lower_name_idx on public.ingredients(lower(name));
create index if not exists ingredients_lower_normalized_name_idx on public.ingredients(lower(normalized_name));
create index if not exists final_swipe_rounds_original_created_idx
  on public.final_swipe_rounds(original_session_id,created_at desc);

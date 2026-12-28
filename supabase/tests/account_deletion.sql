begin;
select plan(1);

do $$
declare
  departing uuid := 'ca000000-0000-0000-0000-000000000001';
  remaining uuid := 'ca000000-0000-0000-0000-000000000002';
  pair uuid := 'ca000000-0000-0000-0000-000000000011';
  dish uuid := 'ca000000-0000-0000-0000-000000000021';
  custom uuid := 'ca000000-0000-0000-0000-000000000022';
  solo uuid := 'ca000000-0000-0000-0000-000000000031';
  pair_key_value text := departing || '_' || remaining;
begin
  insert into auth.users (id, email)
  values (departing, 'departing@example.invalid'), (remaining, 'remaining@example.invalid');
  insert into public.dishes (id, name, owner_id, is_custom, visibility)
  values (dish, 'catalog fixture', null, false, 'public'),
         (custom, 'private fixture', departing, true, 'private');
  insert into public.couple_sessions (id, invite_code, status, created_by, member_ids, pair_key)
  values (pair, 'DELETE-FIXTURE', 'active', departing, array[departing, remaining], pair_key_value);
  insert into public.pair_filter_states (couple_session_id, user_id)
  values (pair, departing), (pair, remaining);
  insert into public.pair_decisions (session_id, state)
  values (pair, jsonb_build_object('owner', departing));
  insert into public.solo_swipe_sessions (id, user_id, status)
  values (solo, departing, 'closed');
  insert into public.swipes (user_id, dish_id, mode, direction, solo_session_id, couple_session_id)
  values (departing, dish, 'solo', 'like', solo, null),
         (departing, dish, 'paired', 'like', null, pair),
         (remaining, dish, 'paired', 'like', null, pair),
         (remaining, custom, 'paired', 'like', null, pair);
  insert into public.matches (dish_id, mode, couple_session_id)
  values (dish, 'paired', pair), (custom, 'paired', pair);
  insert into public.filter_presets (user_id, mode, pair_key)
  values (departing, 'paired', pair_key_value), (remaining, 'paired', pair_key_value);
  insert into public.shared_shopping_list_items (couple_session_id, created_by, name, normalized_name)
  values (pair, departing, 'Salt', 'salt'), (pair, remaining, 'Pepper', 'pepper');
  insert into public.user_saved_dishes (user_id, dish_id) values (remaining, dish);

  insert into public.final_swipe_rounds (id, session_id, original_session_id, pair_key, member_ids, state, access_source)
  values (pair, pair, pair, pair_key_value, array[departing, remaining], '{}', 'rewarded');
  insert into public.final_swipe_rewards (pair_key, user_id, session_id, week_start, expires_at, consumed_round_id)
  values (pair_key_value, remaining, pair, current_date, now(), pair);

  delete from auth.users where id = departing;
  if exists (select from public.final_swipe_rounds where id = pair)
    or exists (select from public.final_swipe_rewards where session_id = pair) then
    raise exception 'Final swipe participation still exists';
  end if;

  if exists (select from public.profiles where id = departing)
     or exists (select from public.solo_swipe_sessions where id = solo)
     or exists (select from public.dishes where id = custom)
     or exists (select from public.swipes where user_id = departing or dish_id = custom)
     or exists (select from public.matches where dish_id = custom)
     or exists (select from public.pair_decisions where session_id = pair)
     or exists (select from public.filter_presets where pair_key = pair_key_value or user_id = departing)
     or exists (select from public.shared_shopping_list_items where created_by = departing) then
    raise exception 'Deleted account or private data still exists';
  end if;
  if not exists (
    select from public.couple_sessions
    where id = pair and member_ids = array[remaining] and created_by = remaining
      and status = 'closed' and closed_at is not null and pair_key is null
  ) or not exists (select from public.swipes where user_id = remaining and dish_id = dish)
    or not exists (select from public.matches where couple_session_id = pair and dish_id = dish)
    or not exists (select from public.user_saved_dishes where user_id = remaining and dish_id = dish)
    or not exists (select from public.shared_shopping_list_items where created_by = remaining) then
    raise exception 'Partner data was lost';
  end if;

  delete from auth.users where id = remaining;
  if exists (select from public.couple_sessions where id = pair) then
    raise exception 'Empty pair session was not deleted';
  end if;
end;
$$;

select pass('Auth deletion clears account data and preserves the remaining partner history');
select * from finish();
rollback;

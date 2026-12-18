begin;

-- Keep database cleanup in the same transaction as the Auth user deletion.
-- Auth cascades to profiles. Application data does not require direct access
-- to auth.users, and the trigger is not callable through the Data API.
create schema if not exists foodmatch_private;

create function foodmatch_private.clean_deleted_foodmatch_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.couple_invitations
  where from_user_id = old.id or to_user_id = old.id;

  update public.couple_invitations set previous_filter_preset_id = null
  where previous_filter_preset_id in (
    select id from public.filter_presets where user_id = old.id
  );

  delete from public.pair_decisions
  where session_id in (
    select id from public.couple_sessions where old.id = any(member_ids)
  );

  update public.filter_presets set pair_key = null
  where pair_key in (
    select pair_key from public.couple_sessions where old.id = any(member_ids)
  );
  delete from public.filter_presets where user_id = old.id;

  delete from public.pair_filter_states where user_id = old.id;
  delete from public.swipes where user_id = old.id or dish_id in (
    select id from public.dishes where owner_id = old.id and is_custom
  );
  delete from public.matches where user_id = old.id or dish_id in (
    select id from public.dishes where owner_id = old.id and is_custom
  );
  delete from public.solo_swipe_sessions where user_id = old.id;
  delete from public.dishes where owner_id = old.id and is_custom;

  -- Retain the remaining member's history and close the pair. An empty
  -- session is removed together with its dependent rows.
  update public.couple_sessions
  set status = 'closed',
      closed_at = coalesce(closed_at, now()),
      created_by = case when created_by = old.id
                        then (array_remove(member_ids, old.id))[1]
                        else created_by end,
      member_ids = array_remove(member_ids, old.id),
      pair_key = null,
      prepared_deck_dish_ids = '{}',
      prepared_deck_filters_hash = null,
      prepared_deck_meta = '{}',
      restart_state = '{}',
      pair_lifecycle_state = '{}'
  where (old.id = any(member_ids) or created_by = old.id)
    and cardinality(array_remove(member_ids, old.id)) > 0;

  update public.couple_invitations set previous_couple_session_id = null
  where previous_couple_session_id in (
    select id from public.couple_sessions where created_by = old.id
  );
  update public.couple_invitations set new_couple_session_id = null
  where new_couple_session_id in (
    select id from public.couple_sessions where created_by = old.id
  );
  delete from public.swipes where couple_session_id in (
    select id from public.couple_sessions where created_by = old.id
  );
  delete from public.matches where couple_session_id in (
    select id from public.couple_sessions where created_by = old.id
  );
  delete from public.couple_sessions where created_by = old.id;

  return old;
end;
$$;

revoke all on function foodmatch_private.clean_deleted_foodmatch_profile() from public, anon, authenticated;
create trigger clean_deleted_foodmatch_profile
before delete on public.profiles
for each row execute function foodmatch_private.clean_deleted_foodmatch_profile();

commit;

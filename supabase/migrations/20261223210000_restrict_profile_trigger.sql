-- Profile creation is invoked by the auth.users trigger, never by client RPC.
revoke execute on function public.handle_new_auth_user() from public, anon, authenticated;

-- Historical Final Swipe rounds can outlive a session. Remove both the
-- member array and any linked reward ledger entries before deleting a profile.
create function foodmatch_private.clean_final_swipe_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.final_swipe_rewards
  where user_id = old.id
     or session_id in (
       select id from public.couple_sessions where old.id = any(member_ids)
     )
     or pair_key in (
       select pair_key from public.final_swipe_rounds where member_ids @> array[old.id]
     )
     or consumed_round_id in (
       select id from public.final_swipe_rounds where member_ids @> array[old.id]
     );
  delete from public.final_swipe_rounds where member_ids @> array[old.id];
  return old;
end;
$$;
revoke all on function foodmatch_private.clean_final_swipe_profile() from public, anon, authenticated;
create trigger clean_account_final_swipe before delete on public.profiles
for each row execute function foodmatch_private.clean_final_swipe_profile();

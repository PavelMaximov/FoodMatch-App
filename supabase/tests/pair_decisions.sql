begin;
select plan(4);
select has_table('public','pair_decisions','shared choices exist');
select ok((select relrowsecurity from pg_class where oid='public.pair_decisions'::regclass),'RLS enabled');
select ok(not has_table_privilege('anon','public.pair_decisions','select,insert,update,delete'),'anonymous access denied');
select ok(not has_table_privilege('authenticated','public.pair_decisions','select,insert,update,delete'),'direct client access denied');
select * from finish();
rollback;

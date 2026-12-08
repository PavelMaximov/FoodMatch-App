import 'dotenv/config';
import { connect } from './supabaseImportUtils';

const backendOnlyTables = ['user_subscriptions','rewarded_feature_grants','shared_shopping_list_items','final_swipe_rounds','final_swipe_rewards','pair_decisions','dish_tags','dish_sections','dish_components','dish_component_measurements','dish_instructions','ingredients'];
const tables = ['profiles','dishes','user_saved_dishes','solo_swipe_sessions','couple_sessions','pair_filter_states','swipes','matches','couple_invitations','filter_presets', ...backendOnlyTables];
async function main() {
  const db = await connect();
  try {
    const enabled = await db.query<{ relname: string }>(`select relname from pg_class where relnamespace='public'::regnamespace and relrowsecurity and relname=any($1)`, [tables]);
    const policies = await db.query<{ tablename: string }>(`select distinct tablename from pg_policies where schemaname='public' and tablename=any($1)`, [tables]);
    const missingRls = tables.filter((table) => !enabled.rows.some((row) => row.relname === table));
    const missingPolicies = tables.filter((table) => !backendOnlyTables.includes(table) && !policies.rows.some((row) => row.tablename === table));
    if (missingRls.length || missingPolicies.length) throw new Error(`RLS readiness failed. Disabled: ${missingRls.join(', ') || 'none'}; without policies: ${missingPolicies.join(', ') || 'none'}`);
    const grants = await db.query(`
      select t.table_name,r.role_name from unnest($1::text[]) as t(table_name)
      cross join (values ('anon'),('authenticated')) as r(role_name)
      where has_table_privilege(r.role_name, 'public.' || quote_ident(t.table_name),
              'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
         or has_any_column_privilege(r.role_name, 'public.' || quote_ident(t.table_name),
              'SELECT,INSERT,UPDATE,REFERENCES')`, [backendOnlyTables]);
    const columnGrants = await db.query(`
      select r.role_name from (values ('anon'),('authenticated')) as r(role_name)
      where has_table_privilege(r.role_name,'public.dishes','INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
         or has_any_column_privilege(r.role_name,'public.dishes','INSERT,UPDATE,REFERENCES')`);
    if (grants.rows.length || columnGrants.rows.length) {
      console.table([...grants.rows, ...columnGrants.rows]);
      throw new Error('Unsafe client grants remain on backend-only tables or catalog mutations');
    }
    console.log(`RLS check passed: ${tables.length} tables enabled; backend-only tables denied by default`);
  } finally { await db.end(); }
}
main().catch((error) => { console.error(error instanceof Error ? error.message : error); process.exitCode = 1; });

import assert from 'assert/strict';
import { SupabaseProfileService } from '../modules/auth/services/supabaseProfileService';
import { catalogPageQuery } from '../modules/dishes/services/catalogPageQuery';
import { DishService } from '../modules/dishes/services/dishService';
import { MatchQueryService } from '../modules/matches/services/matchQueryService';
import { PostgresDishRepository, postgresDishes } from '../infrastructure/postgres/repositories/PostgresCatalogRepositories';
import { domainRepositories } from '../infrastructure/repositories/domainRepositories';
import * as db from '../shared/db/postgresClient';
import { measureDatabase, requestMetrics } from '../shared/db/requestMetrics';

async function main() {
  const profile = { id:'alice',email:'a@example.invalid',display_name:'Alice',avatar_url:null,measurement_system_preference:'auto',created_at:'2026-01-01',updated_at:'2026-01-01' };
  const sql: string[] = [];
  const profiles = new SupabaseProfileService((async (text: string) => {
    sql.push(text); return {rows:[profile]};
  }) as any);
  await profiles.ensureProfile({id:'alice',email:profile.email,user_metadata:{}} as any);
  assert.equal(sql.length,1);
  assert(sql[0].startsWith('select '), 'unchanged profiles never issue a write');
  let calls = 0;
  let release!: () => void;
  const gate = new Promise<void>(resolve => release = resolve);
  (profiles as any).verifyRemoteToken = async () => { calls++; await gate; return {id:'alice'}; };
  const first = profiles.verifyAccessToken('token');
  const concurrent = profiles.verifyAccessToken('token');
  assert.equal(calls,1);
  release(); await Promise.all([first,concurrent]);
  await profiles.verifyAccessToken('token');
  assert.equal(calls,2,'later requests revalidate, no stale authorization cache');
  (profiles as any).verifyRemoteToken = async () => { throw Error('revoked'); };
  await assert.rejects(profiles.verifyAccessToken('token'));
  await assert.rejects(profiles.verifyAccessToken('token'));
  console.log('PASS profile reads, concurrent Auth deduplication and revocation without TTL caching');

  const injected = "%' OR true --";
  const query = catalogPageQuery('alice',{limit:20,offset:40,search:injected,cuisine:['German'],diet:['Vegan'],maxCookTime:30,sort:'cookTime'});
  assert(!query.text.includes(injected));
  assert(query.values.includes(injected));
  assert(query.text.includes("d.visibility='public' or d.owner_id=$1"));
  assert(query.text.includes('limit $') && query.text.includes('offset $'));
  assert(query.text.includes('count(*)::int') && query.text.includes('jsonb_each_text'));
  assert.deepEqual(query.values.at(-2),20); assert.equal(query.values.at(-1),40);
  let detailSql = '';
  const dishes = new PostgresDishRepository((async (text: string) => {detailSql=text;return {rows:[]};}) as any);
  await dishes.getByPublicId('id',{details:false});
  assert(!detailSql.includes('dish_components'),'swipe validation skips full recipe hydration');
  await dishes.getByPublicId('id');
  assert(detailSql.includes('dish_components'),'recipe details retain full ingredients');

  const realQuery = db.queryPostgres;
  const realIds = postgresDishes.getByIds;
  const realSession = domainRepositories.coupleSessions.findActiveForUser;
  const realMatches = domainRepositories.matches.listForCouple;
  let hydrations = 0;
  let updatedAt = '2026-01-01';
  let rows = [{id:'m1',dishId:'d1',mode:'paired',coupleSessionId:'pair',createdAt:'2026-01-01'}];
  try {
    (db as any).queryPostgres = async (text: string) => {
      if (text.startsWith('select id,updated_at')) return {rows:[{id:'d1',updated_at:updatedAt}]};
      assert(text.startsWith('with filtered'));
      return {rows:[{total:7,items:[]}]};
    };
    const page = await new DishService().listDishesPage('alice',{limit:20,offset:40});
    assert.equal(page.total,7);assert.equal(page.hasMore,false);assert.deepEqual(page.items,[]);
    postgresDishes.getByIds = async () => { hydrations++;return [{id:'d1',_id:'d1',name:'Dish'}] as any; };
    domainRepositories.coupleSessions.findActiveForUser = async () => ({id:'pair'}) as any;
    domainRepositories.matches.listForCouple = async () => rows as any;
    const service = new MatchQueryService();
    const snapshot = await service.getMyMatches('alice','paired',{sessionId:'pair',snapshot:true});
    assert.equal(hydrations,1);assert.equal(snapshot.matches.length,1);
    const unchanged = await service.getMyMatches('alice','paired',{sessionId:'pair',snapshot:true,knownRevision:snapshot.revision});
    assert.equal(unchanged.unchanged,true);assert.equal(hydrations,1);
    updatedAt = '2026-02-01';
    const updated = await service.getMyMatches('alice','paired',{sessionId:'pair',snapshot:true,knownRevision:snapshot.revision});
    assert.notEqual(updated.revision,snapshot.revision);assert.equal(hydrations,2);
    rows = [];
    const removed = await service.getMyMatches('alice','paired',{sessionId:'pair',snapshot:true,knownRevision:updated.revision});
    assert.deepEqual(removed.matches,[]);
    await assert.rejects(service.getMyMatches('alice','paired',{sessionId:'outsider',snapshot:true}));
    domainRepositories.coupleSessions.findActiveForUser = async () => null;
    await assert.rejects(service.getMyMatches('alice','paired',{sessionId:'pair',snapshot:true,knownRevision:snapshot.revision}));
  } finally {
    (db as any).queryPostgres = realQuery;postgresDishes.getByIds = realIds;
    domainRepositories.coupleSessions.findActiveForUser = realSession;
    domainRepositories.matches.listForCouple = realMatches;
  }
  console.log('PASS bounded SQL pagination, parameterized filters, empty pages, lightweight swipes and scoped match revisions');
  const metrics={queries:0,databaseMs:0,authMs:0};
  await requestMetrics.run(metrics,async()=>{
    await measureDatabase(async()=>1);
    await assert.rejects(measureDatabase(async()=>{throw Error('db failure');}));
  });
  assert.equal(metrics.queries,2);assert(metrics.databaseMs>=0);
  console.log('PASS request metrics count failed queries without retaining SQL or credentials');
}
main().catch(error=>{console.error(error);process.exitCode=1;});

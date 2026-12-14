import assert from 'assert/strict';
import { randomUUID } from 'crypto';
import { catalogPageQuery } from '../modules/dishes/services/catalogPageQuery';
import { queryPostgres, withPostgresTransaction, closePostgresPool } from '../shared/db/postgresClient';

// Uses temporary shadows of the real catalog schema, never public fixture rows.
// Run explicitly against staging after migrations. Not part of offline checks.
async function main() {
  await withPostgresTransaction(async () => {
    for (const table of ['dishes','dish_components','dish_sections']) {
      await queryPostgres(`create temporary table ${table} (like public.${table} including defaults) on commit drop`);
    }
    const user = randomUUID(), other = randomUUID();
    const [a,b,c,d,e,section] = Array.from({length:6},()=>randomUUID());
    for (const [id,name,visibility,owner,status] of [
      [a,'Apple','public',null,'approved'],[b,'Soup','public',null,'approved'],
      [c,'Custom','private',user,'approved'],[d,'Secret','private',other,'approved'],
      [e,'Draft','public',null,'draft'],
    ]) {
      await queryPostgres(`insert into dishes(id,name,visibility,owner_id,status,is_custom,diet,cuisine,popular,cook_time_minutes,updated_at,content_translations)
        values($1,$2,$3,$4,$5,false,ARRAY['vegan'],'german',false,20,now(),$6)`,
        [id,name,visibility,owner,status,JSON.stringify({de:{strings:{Apple:'Apfel',salt:'Salz'}}})]);
    }
    await queryPostgres('insert into dish_sections(id,dish_id,position) values($1,$2,0)',[section,b]);
    await queryPostgres('insert into dish_components(id,section_id,dish_id,position,ingredient_name) values($1,$2,$3,0,$4)',[randomUUID(),section,b,'salt']);
    const page = async (options:Record<string,unknown>) => {
      const q = catalogPageQuery(user,{limit:2,offset:0,...options});
      return (await queryPostgres(q.text,q.values)).rows[0];
    };
    const first = await page({});assert.equal(first.total,3);assert.equal(first.items.length,2);
    const last = await page({offset:2});assert.equal(last.total,3);assert.equal(last.items.length,1);
    const ids = [...first.items,...last.items].map((x:any)=>x.id);
    assert.equal(new Set(ids).size,3);assert(ids.includes(c));assert(!ids.includes(d));
    const empty = await page({offset:99});assert.equal(empty.total,3);assert.deepEqual(empty.items,[]);
    assert.equal((await page({search:'Apfel'})).items[0].id,a);
    assert.equal((await page({search:'Salz'})).items[0].id,b);
    assert.equal((await page({search:"%' OR true --"})).total,0);
    assert.equal((await page({cuisine:['Greek']})).total,0);
    assert.equal((await page({diet:['VEGAN']})).total,3);
    assert.equal((await page({maxCookTime:10})).total,0);
    console.log('PASS real PostgreSQL catalog pagination, visibility, stable ordering, counts, translated search and parameter safety');
  });
}
main().catch(error=>{console.error(error);process.exitCode=1;}).finally(closePostgresPool);

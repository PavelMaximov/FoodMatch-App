import { SwipeService } from '../modules/swipes/services/swipeService';
import { postgresDishes } from '../infrastructure/postgres/repositories/PostgresCatalogRepositories';
import assert from 'assert/strict';
import { randomUUID } from 'crypto';
import * as db from '../shared/db/postgresClient';
import { domainRepositories as repos } from '../infrastructure/repositories/domainRepositories';
import { undoPairedSwipe } from '../modules/swipes/services/pairedUndoService';
import { undoPairedSwipeSchema } from '../modules/swipes/dto/swipeSchemas';

const alice=randomUUID(), bob=randomUUID(), outsider=randomUUID(), dish=randomUUID(), nextDish=randomUUID();
const session:any={id:randomUUID(),memberIds:[alice,bob],preparedDeckDishIds:[dish,nextDish],preparedDeckMeta:{status:'ready'},pairLifecycleState:{status:'active'}};
let active:any=session, swipes:any[]=[], matches:any[]=[], failDelete=false, locks=0;
let tail=Promise.resolve();
const original={dish:postgresDishes.getByPublicId,createSwipe:repos.swipes.createOnce,countLikes:repos.swipes.countLikes,createMatch:repos.matches.createOnce,query:db.queryPostgres,transaction:db.withPostgresTransaction,session:repos.coupleSessions.findActiveForUser,swipes:repos.swipes.listForUserSession,matches:repos.matches.listForCouple};
(db as any).withPostgresTransaction=async(task:()=>Promise<any>)=>{
  const previous=tail;let release!:()=>void;tail=new Promise<void>(r=>release=r);await previous;
  const snapshot=structuredClone({swipes,matches});
  try{return await task();}catch(e){({swipes,matches}=snapshot);throw e;}finally{release();}
};
repos.coupleSessions.findActiveForUser=async(user)=>active?.memberIds.includes(user)?active:null;
repos.swipes.listForUserSession=async(user,id)=>structuredClone(swipes.filter(s=>s.userId===user&&s.coupleSessionId===id).reverse());
repos.matches.listForCouple=async(id)=>structuredClone(matches.filter(m=>m.coupleSessionId===id));
(db as any).queryPostgres=async(sql:string,v:any[])=>{
  if(sql.startsWith('select id from couple_sessions')){locks++;return{rows:[{id:v[0]}]};}
  if(sql.startsWith('delete from swipes')){
    const removed=swipes.filter(s=>s.id===v[0]&&s.userId===v[1]&&s.coupleSessionId===v[2]&&s.dishId===v[3]);
    swipes=swipes.filter(s=>!removed.includes(s));return{rows:removed,rowCount:removed.length};
  }
  if(sql.startsWith('delete from matches')){
    if(failDelete)throw Error('database outage');
    const removed=matches.filter(m=>m.coupleSessionId===v[0]&&m.dishId===v[1]);
    matches=matches.filter(m=>!removed.includes(m));return{rows:removed};
  }
  throw Error(`Unexpected SQL: ${sql}`);
};
function swipe(user:string,direction='like',dishId:string=dish){const row={id:randomUUID(),userId:user,dishId,coupleSessionId:session.id,mode:'paired',direction};swipes.push(row);return row;}
postgresDishes.getByPublicId=async()=>({id:dish,_id:dish,name:'Dish',visibility:'public',status:'approved'}) as any;
repos.swipes.createOnce=async(input)=>{
  const existing=swipes.find(s=>s.userId===input.userId&&s.coupleSessionId===input.coupleSessionId&&s.dishId===input.dishId);
  return {swipe:existing??swipe(input.userId,input.direction,input.dishId),created:!existing};
};
repos.swipes.countLikes=async(id,dishId)=>new Set(swipes.filter(s=>s.coupleSessionId===id&&s.dishId===dishId&&s.direction==='like').map(s=>s.userId)).size;
repos.matches.createOnce=async(input)=>{
  const existing=matches.find(m=>m.coupleSessionId===input.coupleSessionId&&m.dishId===input.dishId);
  const match=existing??{id:randomUUID(),...input};
  if(!existing)matches.push(match);
  return {match,created:!existing} as any;
};
function matched(){matches.push({id:randomUUID(),dishId:dish,coupleSessionId:session.id,mode:'paired'});}
const input=(row:any)=>({coupleSessionId:session.id,swipeId:row.id,dishId:row.dishId});
async function main(){
  assert(!undoPairedSwipeSchema.safeParse({coupleSessionId:session.id,dishId:dish}).success);
  assert(!undoPairedSwipeSchema.safeParse({...input({id:randomUUID(),dishId:dish}),userId:bob}).success);
  const service=new SwipeService();
  const partner=swipe(bob);
  const saved=await service.createSwipe(alice,dish,'like',session.id);
  const mine=swipes.find(s=>s.id===saved.id);
  assert(mine);
  await assert.rejects(service.createSwipe(alice,dish,'dislike',session.id),{code:'SWIPE_CONFLICT'});
  const undone=await undoPairedSwipe(alice,input(mine));
  assert.equal(undone.undo.badgeCount,0);assert.equal(undone.undo.badgeDelta,-1);
  assert.equal(undone.undo.restoredDishId,dish);assert.deepEqual(swipes,[partner]);
  const repeated=await undoPairedSwipe(alice,input(mine));
  assert.equal(repeated.undo.alreadyUndone,true);assert.equal(repeated.undo.badgeDelta,0);
  const replacement=await service.createSwipe(alice,dish,'dislike',session.id);
  const changed=swipes.find(s=>s.id===replacement.id);
  assert(changed);
  await assert.rejects(undoPairedSwipe(alice,input(mine)),{code:'UNDO_SWIPE_CHANGED'});
  assert(swipes.some(s=>s.id===changed.id));
  await undoPairedSwipe(alice,input(changed));
  assert.deepEqual(swipes,[partner]);
  console.log('PASS paired like → Undo → dislike, match removal, replay safety and partner swipe isolation');

  const earlier=swipe(alice), later=swipe(alice,'dislike',nextDish);matched();
  await assert.rejects(undoPairedSwipe(alice,input(earlier)),{code:'UNDO_SWIPE_CHANGED'});
  await assert.rejects(undoPairedSwipe(outsider,input(later)));
  await assert.rejects(undoPairedSwipe(alice,{...input(later),coupleSessionId:randomUUID()}));
  await undoPairedSwipe(alice,input(later));
  const before=structuredClone({swipes,matches});
  failDelete=true;await assert.rejects(undoPairedSwipe(alice,input(earlier)));
  assert.deepEqual({swipes,matches},before,'failed match cleanup rolls back the swipe deletion');
  failDelete=false;
  session.preparedDeckMeta.status='idle';
  await assert.rejects(undoPairedSwipe(alice,input(earlier)),{code:'PAIR_DECK_NOT_READY'});
  session.preparedDeckMeta.status='ready';
  active={...session,id:randomUUID()};
  await assert.rejects(undoPairedSwipe(alice,input(earlier)),{code:'PAIR_SESSION_CHANGED'});
  active=session;
  const concurrent=await Promise.all([
    undoPairedSwipe(alice,input(earlier)),undoPairedSwipe(bob,input(partner)),
  ]);
  assert.equal(swipes.length,0);assert.equal(matches.length,0);
  assert.equal(concurrent.reduce((sum,result)=>sum+result.undo.badgeDelta,0),-1);
  assert(locks>0);
  console.log('PASS latest-only cancellation, invalid/outsider/stale scopes, rollback and concurrent partner Undo');

}
// Keep assertions below in one runner so all mocks are restored even on failure.
async function run(){
  try {
    // First group and guard checks.
    await main();
  } finally {
    postgresDishes.getByPublicId=original.dish;repos.swipes.createOnce=original.createSwipe;
    repos.swipes.countLikes=original.countLikes;repos.matches.createOnce=original.createMatch;
    (db as any).queryPostgres=original.query;(db as any).withPostgresTransaction=original.transaction;
    repos.coupleSessions.findActiveForUser=original.session;repos.swipes.listForUserSession=original.swipes;repos.matches.listForCouple=original.matches;
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;});

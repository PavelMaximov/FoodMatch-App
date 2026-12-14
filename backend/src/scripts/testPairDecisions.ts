import assert from 'assert/strict';
import { createHmac, randomUUID } from 'crypto';
import * as db from '../shared/db/postgresClient';
import * as guard from '../modules/couples/services/pairSessionGuard';
import { domainRepositories } from '../infrastructure/repositories/domainRepositories';
import { pairDecision, resumeFinalSwipe } from '../modules/couples/services/pairDecisionService';
import { entitlementService, EntitlementService } from '../modules/entitlements/services/entitlementService';
import { pairIdentity, weekStart, testRewardedEnabled } from '../modules/entitlements/services/finalSwipeAccess';
import { createFinalSwipeChallenge, verifyFinalSwipeReward } from '../modules/entitlements/services/finalSwipeRewardService';
const alice = randomUUID(), bob = randomUUID();
const session: {
    id: string;
    memberIds: string[];
    preparedDeckGeneration: number;
} = { id: randomUUID(), memberIds: [alice, bob], preparedDeckGeneration: 1 };
let premium = new Set<string>();
const realEntitlements = new EntitlementService({
    findSubscription: async (user) => premium.has(user) ? { tier: 'premium', status: 'active', provider: null, productId: null, currentPeriodStart: null, expiresAt: new Date(Date.now() + 86400000), trialEndsAt: null, updatedAt: new Date() } : null,
    findActiveGrants: async () => [],
});
(entitlementService as any).resolvePairFeature = realEntitlements.resolvePairFeature.bind(realEntitlements);
let stored: any = null, rounds: any[] = [], rewards: any[] = [];
let tail = Promise.resolve();
let tick = Date.now();
let active = true;
let rowLocks = 0;
const now = () => new Date(++tick).toISOString();
(db as any).withPostgresTransaction = async (task: () => Promise<unknown>) => {
    const previous = tail;
    let release!: () => void;
    tail = new Promise<void>(resolve => release = resolve);
    await previous;
    const snapshot = JSON.stringify({ stored, rounds, rewards });
    try {
        return await task();
    }
    catch (e) {
        ({ stored, rounds, rewards } = JSON.parse(snapshot));
        throw e;
    }
    finally {
        release();
    }
};
(guard as any).lockActivePair = async (user: string, scope: any) => { assert(active && session.memberIds.includes(user)); assert.equal(scope.sessionId, session.id); return session; };
(domainRepositories.coupleSessions as any).findById = async () => active ? session : null;
(domainRepositories.coupleSessions as any).findActiveForUser = async (user: string) => active && session.memberIds.includes(user) ? session : null;
(db as any).queryPostgres = async (sql: string, v: any[]) => {
    let rows: any[] = [];
    if (sql.includes('for update')) rowLocks++;
    if (sql.includes('pg_advisory_xact_lock') || sql.startsWith('select id from couple_sessions'))
        return { rows };
    if (sql.startsWith('select count(*)'))
        rows = [{ used: rewards.filter(r => r.pair_key === v[0] && r.week_start === v[1] && r.verified_at).length }];
    else if (sql.startsWith('select * from final_swipe_rounds where original'))
        rows = rounds.filter(r => r.original_session_id === v[0] && r.member_ids.includes(v[1]) && (!v[2] || r.id === v[2])).slice(-1);
    else if (sql.startsWith('select * from final_swipe_rounds where id'))
        rows = rounds.filter(r => r.id === v[0]);
    else if (sql.startsWith('select original_session_id'))
        rows = rounds.filter(r => r.member_ids.includes(v[0]) && r.state.status === 'voting').slice(-1).map(r => ({ session_id: r.original_session_id, round_id: r.id }));
    else if (sql.startsWith('select state'))
        rows = stored ? [stored] : [];
    else if (sql.startsWith('select distinct'))
        rows = ['dish-a', 'dish-b'].map(dish_id => ({ dish_id }));
    else if (sql.startsWith('select id from final_swipe_rewards where pair'))
        rows = rewards.filter(r => r.pair_key === v[0] && r.verified_at && !r.consumed_round_id && new Date(r.expires_at) > new Date()).slice(0, 1);
    else if (sql.startsWith('select * from final_swipe_rewards'))
        rows = rewards.filter(r => r.id === v[0]);
    else if (sql.startsWith('insert into final_swipe_rewards')) {
        const r = { id: randomUUID(), pair_key: v[0], user_id: v[1], session_id: v[2], week_start: v[3], expires_at: new Date(Date.now() + 900000).toISOString() };
        rewards.push(r);
        rows = [r];
    }
    else if (sql.startsWith('update final_swipe_rewards set verified')) {
        const r = rewards.find(r => r.id === v[0]);
        Object.assign(r, { verified_at: now(), provider_event_id: v[1], expires_at: new Date(Date.now() + 604800000).toISOString() });
    }
    else if (sql.startsWith('update final_swipe_rewards set consumed'))
        rewards.find(r => r.id === v[0]).consumed_round_id = v[1];
    else if (sql.startsWith('insert into final_swipe_rounds'))
        rounds.push({ id: v[0], session_id: v[1], original_session_id: v[1], pair_key: v[2], member_ids: v[3], state: JSON.parse(v[4]), access_source: v[5], updated_at: now() });
    else if (sql.startsWith('update final_swipe_rounds set session_id')) {
        for (const r of rounds)
            if (r.session_id === v[0] && r.pair_key !== v[1])
                r.session_id = null;
    }
    else if (sql.startsWith('update final_swipe_rounds')) {
        const r = rounds.find(r => r.id === v[0]);
        r.state = JSON.parse(v[1]);
        r.updated_at = now();
    }
    else if (sql.startsWith('insert into pair_decisions'))
        stored = { state: JSON.parse(v[1]), updated_at: now() };
    else
        throw Error(`Unexpected SQL or attempted source mutation: ${sql}`);
    return { rows: JSON.parse(JSON.stringify(rows)) };
};
const scope = () => ({ sessionId: session.id });
async function start(user = alice) { const view = await pairDecision(user, scope()); return pairDecision(user, { ...scope(), action: 'start', roundId: view.decision?.id ?? null, revision: view.decision?.revision ?? 0 }); }
async function vote(user: string, round: any, id: string, like: boolean) { return pairDecision(user, { ...scope(), action: 'vote', roundId: round.id, revision: round.revision, dishId: id, like }); }
async function complete(round: any) { for (const user of session.memberIds)
    for (const id of round.dishIds)
        await vote(user, round, id, true); }
async function main() {
    assert.equal(pairIdentity([alice, bob]), pairIdentity([bob, alice]));
    assert.equal(weekStart(new Date('2026-12-06T23:59:59Z')), '2026-11-30');
    assert.equal(weekStart(new Date('2026-12-07T00:00:00Z')), '2026-12-07');
    await assert.rejects(start());
    let view = await pairDecision(alice, scope());
    assert.equal(view.access!.allowed, false);
    const free = await pairDecision(alice, { ...scope(), action: 'random', roundId: null, revision: 0 });
    assert(free.decision!.winnerId);
    assert.equal(rewards.length, 0);
    for (const subscriber of [alice, bob]) {
        premium = new Set([subscriber]);
        const round = (await start()).decision!;
        const beforePoll = rowLocks;
        assert.equal((await pairDecision(bob, scope())).access!.allowed, true);
        assert.equal(rowLocks,beforePoll,'ordinary active-round polls must not acquire row locks');
        assert.equal((await realEntitlements.resolveEffectiveEntitlements(subscriber === alice ? bob : alice)).isPremium, false);
        premium.clear();
        await complete(round);
        assert.equal(rounds.at(-1).state.status, 'selected');
    }
    console.log('PASS either partner Premium, no personal benefit inheritance, free random and expiry during round');
    process.env.NODE_ENV = 'test';
    process.env.FINAL_SWIPE_TEST_ADS = '1';
    process.env.FINAL_SWIPE_TEST_SECRET = 'x'.repeat(32);
    for (let i = 0; i < 2; i++) {
        const challenge = await createFinalSwipeChallenge(alice, session.id);
        await assert.rejects(verifyFinalSwipeReward(alice, session.id, challenge.challengeId, 'invalid'));
        assert.equal(rewards.filter(r => r.verified_at).length, i, 'failed playback/verification costs nothing');
        const proof = createHmac('sha256', process.env.FINAL_SWIPE_TEST_SECRET).update(challenge.challengeId).digest('hex');
        await verifyFinalSwipeReward(alice, session.id, challenge.challengeId, proof);
        await verifyFinalSwipeReward(alice, session.id, challenge.challengeId, proof);
        const [a, b] = await Promise.all([start(), start(bob)]);
        assert.equal(a.decision!.id, b.decision!.id);
        await complete(a.decision!);
    }
    await assert.rejects(createFinalSwipeChallenge(bob, session.id));
    await assert.rejects(start(bob));
    session.id = randomUUID();
    stored = null;
    assert.equal(((await pairDecision(alice, scope())).access as any).rewardedRemaining, 0, 'new session cannot reset pair quota');
    console.log('PASS rewarded verification, idempotency, shared weekly cap, concurrent start and session replacement');
    premium.add(bob);
    const round = (await start()).decision!;
    premium.clear();
    assert.equal((await resumeFinalSwipe(alice)).sessionId, session.id);
    session.memberIds = [alice];
    for (const id of round.dishIds)
        await vote(alice, round, id, true);
    assert.equal(rounds.at(-1).state.status, 'selected', 'remaining member can finish after subscriber leaves');
    session.memberIds = [alice, bob];
    premium.add(alice);
    const orphaned = (await start()).decision!;
    premium.clear(); active = false;
    assert.equal((await pairDecision(alice, {...scope(),roundId:orphaned.id})).decision!.id, orphaned.id);
    await complete(orphaned);
    assert.equal(rounds.at(-1).state.status,'selected','deleted source session does not revoke a funded round');
    await assert.rejects(pairDecision(randomUUID(), scope()));
    process.env.NODE_ENV = 'production';
    assert.equal(testRewardedEnabled(), false);
    console.log('PASS durable resume, departed subscriber completion, outsider denial, production test-provider denial; no writes to Likes/matches/deck');
}
main().catch(e => { console.error(e); process.exitCode = 1; });

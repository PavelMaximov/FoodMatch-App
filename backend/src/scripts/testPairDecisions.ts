import assert from 'assert/strict';
import { Decision, decisionView, finishDecision } from '../modules/couples/domain/pairDecision';
import * as db from '../shared/db/postgresClient';
import * as guard from '../modules/couples/services/pairSessionGuard';
import { pairDecision } from '../modules/couples/services/pairDecisionService';
const session = { id: 'session', memberIds: ['alice', 'bob'], preparedDeckGeneration: 1 };
let stored: Decision | null = null;
let matches = ['dish-a', 'dish-b'];
let tail = Promise.resolve();
(db as any).withPostgresTransaction = async (task: () => Promise<unknown>) => {
    const previous = tail;
    let release!: () => void;
    tail = new Promise<void>(resolve => release = resolve);
    await previous;
    try {
        return await task();
    }
    finally {
        release();
    }
};
(guard as any).lockActivePair = async (user: string, scope: {
    sessionId: string;
}) => {
    assert(session.memberIds.includes(user), 'only members');
    assert.equal(scope.sessionId, session.id, 'stale session rejected');
    return session;
};
(db as any).queryPostgres = async (sql: string, values: unknown[]) => {
    if (sql.startsWith('select state'))
        return { rows: stored ? [{ state: JSON.parse(JSON.stringify(stored)) }] : [] };
    if (sql.startsWith('select distinct'))
        return { rows: matches.map(dish_id => ({ dish_id })) };
    if (sql.startsWith('insert into pair_decisions')) {
        stored = JSON.parse(values[1] as string);
        return { rows: [] };
    }
    throw Error('Unexpected SQL');
};
async function main() {
    const scope = { sessionId: session.id };
    const start = { ...scope, action: 'start' as const, roundId: null, revision: 0 };
    const [a, b] = await Promise.all([pairDecision('alice', start), pairDecision('bob', start)]);
    assert.equal(a.decision!.id, b.decision!.id, 'simultaneous start joins one round');
    const state = a.decision!;
    matches.push('new-match');
    const vote = (user: string, dishId: string, like: boolean) => pairDecision(user, { ...scope, action: 'vote', roundId: state.id, revision: state.revision, dishId, like });
    await assert.rejects(vote('alice', 'new-match', true));
    await vote('alice', 'dish-a', true);
    await vote('alice', 'dish-b', false);
    assert.equal(stored!.status, 'voting', 'wait for both');
    assert.equal(decisionView(stored, 'bob')!.myVotes['dish-a'], undefined, 'partner votes private');
    await vote('alice', 'dish-a', true); // safe retry
    await assert.rejects(vote('alice', 'dish-a', false));
    await vote('bob', 'dish-a', true);
    await vote('bob', 'dish-b', true);
    assert.equal(stored!.winnerId, 'dish-a', 'only mutual choice wins');
    const replay = await vote('bob', 'dish-b', true);
    assert.equal(replay.decision!.winnerId, 'dish-a', 'last vote retry returns committed result');
    const random = { ...scope, action: 'random' as const, roundId: stored!.id, revision: stored!.revision };
    const [r1, r2] = await Promise.all([pairDecision('alice', random), pairDecision('bob', random)]);
    assert.equal(r1.decision!.id, r2.decision!.id, 'simultaneous random has one winner');
    assert.equal(r1.decision!.winnerId, r2.decision!.winnerId);
    await assert.rejects(vote('alice', 'dish-a', true), 'old round cannot write');
    session.preparedDeckGeneration++;
    assert.equal((await pairDecision('alice', scope)).decision, null, 'deck replacement invalidates choice');
    await assert.rejects(pairDecision('outsider', scope));
    await assert.rejects(pairDecision('alice', { sessionId: 'old-session' }));
    const noConsensus: Decision = { ...state, votes: { alice: { 'dish-a': true, 'dish-b': false }, bob: { 'dish-a': false, 'dish-b': true } } };
    finishDecision(noConsensus);
    assert.equal(noConsensus.status, 'no_consensus');
    assert.equal(noConsensus.winnerId, null);
    session.memberIds = ['alice'];
    await assert.rejects(pairDecision('alice', scope), 'departed partner blocks round');
    session.memberIds = ['alice', 'bob'];
    matches = [];
    stored = null;
    await assert.rejects(pairDecision('alice', start), 'empty matches');
    matches = ['only'];
    const single = await pairDecision('alice', start);
    assert.equal(single.decision!.winnerId, 'only');
    console.log('PASS pair decisions: snapshots, two-person completion, private votes, retries, concurrency, stale rounds, membership and empty/single matches');
}
main().catch(error => { console.error(error); process.exitCode = 1; });

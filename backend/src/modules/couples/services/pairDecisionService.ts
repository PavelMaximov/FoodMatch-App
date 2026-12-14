import { finalSwipeAccess, lockPairQuota } from '../../entitlements/services/finalSwipeAccess';
import { domainRepositories } from '../../../infrastructure/repositories/domainRepositories';
import { randomUUID } from 'crypto';
import { AppError } from '../../../core/errors/AppError';
import { queryPostgres, withPostgresTransaction } from '../../../shared/db/postgresClient';
import { lockActivePair } from './pairSessionGuard';
import { Decision, choose, decisionView, finishDecision } from '../domain/pairDecision';
type Action = {
    sessionId: string;
    action?: 'start' | 'random' | 'vote';
    roundId?: string | null;
    revision?: number;
    dishId?: string;
    like?: boolean;
};
export async function pairDecision(user: string, input: Action) {
    return withPostgresTransaction(async () => {
        // A persisted round owns its completion permission, independently of
        // current subscription, membership or a deleted source session.
        const saved = await queryPostgres('select * from final_swipe_rounds where original_session_id=$1 and $2=any(member_ids) and ($3::uuid is null or id=$3) order by created_at desc limit 1', [input.sessionId, user, (!input.action || input.action === 'vote') ? input.roundId ?? null : null]);
        let persisted = saved.rows[0];
        // A normal poll is a read. Acquire locks only when it can finish a
        // round after partner departure; then re-read under the existing locks.
        if (!input.action && persisted?.state.status === 'voting') {
            const state = persisted.state as Decision;
            const live = await domainRepositories.coupleSessions.findById(input.sessionId);
            const remaining = live ? state.members.filter(id => live.memberIds.includes(id)) : state.members;
            const required = remaining.length ? remaining : state.members;
            const canFinish = required.every(member => state.dishIds.every(id => typeof state.votes[member]?.[id] === 'boolean'));
            if (!canFinish) return { decision: decisionView(state, user), access: {feature:'final_swipe',allowed:true,activeRound:true} };
        }
        if (((!input.action && persisted?.state.status === 'voting') || input.action === 'vote') && persisted) {
            await queryPostgres('select id from couple_sessions where id=$1 for update', [input.sessionId]);
            const locked = await queryPostgres('select * from final_swipe_rounds where id=$1 for update', [persisted.id]);
            persisted = locked.rows[0];
            const state = persisted.state as Decision;
            if (!input.action) {
                const live = await domainRepositories.coupleSessions.findById(input.sessionId);
                const required = live ? state.members.filter(id => live.memberIds.includes(id)) : state.members;
                const completion = { ...state, members: required.length ? required : state.members };
                if (state.status === 'voting')
                    finishDecision(completion);
                if (completion.status !== state.status) {
                    state.status = completion.status;
                    state.winnerId = completion.winnerId;
                    await queryPostgres('update final_swipe_rounds set state=$2,updated_at=now() where id=$1', [state.id, JSON.stringify(state)]);
                }
                return { decision: decisionView(state, user), access: { feature: 'final_swipe', allowed: state.status === 'voting', activeRound: state.status === 'voting' } };
            }
            if (state.id !== input.roundId)
                throw new AppError('This round has changed.', 409, 'DECISION_CHANGED');
            if (state.status !== 'voting') {
                if (state.votes[user]?.[input.dishId!] === input.like)
                    return { decision: decisionView(state, user) };
                throw new AppError('This round has ended.', 409, 'DECISION_CHANGED');
            }
            if (!state.dishIds.includes(input.dishId!))
                throw new AppError('Dish is not in this round.', 400);
            const votes = state.votes[user] ??= {};
            if (typeof votes[input.dishId!] === 'boolean' && votes[input.dishId!] !== input.like)
                throw new AppError('This vote is already saved.', 409);
            votes[input.dishId!] = input.like!;
            const live = await domainRepositories.coupleSessions.findById(input.sessionId);
            const remaining = live ? state.members.filter(id => live.memberIds.includes(id)) : state.members;
            const completion = { ...state, members: remaining.length ? remaining : state.members };
            finishDecision(completion);
            state.status = completion.status;
            state.winnerId = completion.winnerId;
            await queryPostgres('update final_swipe_rounds set state=$2,updated_at=now() where id=$1', [state.id, JSON.stringify(state)]);
            return { decision: decisionView(state, user) };
        }
        const session = input.action
            ? await lockActivePair(user, { sessionId: input.sessionId })
            : await domainRepositories.coupleSessions.findActiveForUser(user);
        if (!session || session.id !== input.sessionId)
            throw new AppError('This pair session is no longer active.', 409, 'PAIR_SESSION_CHANGED');
        if (session.memberIds.length !== 2)
            throw new AppError('Both partners must be in the session.', 409, 'PAIR_REQUIRED');
        const generation = session.preparedDeckGeneration;
        const stored = await queryPostgres('select state,updated_at from pair_decisions where session_id=$1', [session.id]);
        const cached: Decision | null = stored.rows[0]?.state ?? null;
        let state: Decision | null = persisted && (!cached || new Date(persisted.updated_at) >= new Date(stored.rows[0].updated_at)) ? persisted.state : cached;
        if (state && (state.generation !== generation || [...state.members].sort().join() !== [...session.memberIds].sort().join()))
            state = null;
        if (!persisted && state?.status === 'voting')
            state = null;
        // Never replace an unfinished Final Swipe with a random pick or reset.
        if (persisted?.state.status === 'voting' && input.action === 'start') {
            return { decision: decisionView(persisted.state, user), access: { feature: 'final_swipe', allowed: true, activeRound: true } };
        }
        const access = !input.action ? await finalSwipeAccess(session.memberIds) : undefined;
        if (!input.action)
            return { decision: decisionView(state, user), access };
        // A replay or a simultaneous partner action observes the committed choice.
        if (input.action !== 'vote' && ((state?.id ?? null) !== (input.roundId ?? null) || (state?.revision ?? 0) !== input.revision))
            return { decision: decisionView(state, user) };
        if (input.action === 'vote') {
            throw new AppError('This round is no longer available.', 409, 'DECISION_CHANGED');
        }
        else {
            const rows = await queryPostgres("select distinct m.dish_id from matches m join dishes d on d.id=m.dish_id where m.couple_session_id=$1 and m.mode='paired' order by m.dish_id", [session.id]);
            const ids = rows.rows.map(row => row.dish_id as string);
            if (!ids.length)
                throw new AppError('Keep swiping together to find matches first.', 409, 'NO_PAIR_MATCHES');
            let source: 'premium' | 'rewarded' = 'premium';
            let rewardId: string | undefined;
            let pairKey: string | undefined;
            if (input.action === 'start') {
                pairKey = await lockPairQuota(session.memberIds);
                const gate = await finalSwipeAccess(session.memberIds);
                if (!gate.allowed)
                    throw new AppError('Final Swipe requires Premium or a rewarded unlock.', 403, 'FINAL_SWIPE_REQUIRED', { feature: 'final_swipe' });
                source = gate.premium ? 'premium' : 'rewarded';
                rewardId = gate.rewardId;
            }
            const previous = state?.winnerId;
            state = { id: randomUUID(), revision: (state?.revision ?? 0) + 1, generation, members: session.memberIds, dishIds: ids, votes: {}, status: input.action === 'random' || ids.length === 1 ? 'selected' : 'voting', winnerId: null };
            if (state.status === 'selected')
                state.winnerId = choose(ids, previous);
            if (input.action === 'start') {
                await queryPostgres('update final_swipe_rounds set session_id=null where session_id=$1 and pair_key<>$2', [session.id, pairKey]);
                await queryPostgres('insert into final_swipe_rounds(id,session_id,original_session_id,pair_key,member_ids,state,access_source) values($1,$2,$2,$3,$4,$5,$6)', [state.id, session.id, pairKey, session.memberIds, JSON.stringify(state), source]);
                if (source === 'rewarded')
                    await queryPostgres('update final_swipe_rewards set consumed_round_id=$2 where id=$1 and consumed_round_id is null', [rewardId, state.id]);
            }
        }
        await queryPostgres('insert into pair_decisions(session_id,state) values($1,$2) on conflict(session_id) do update set state=excluded.state,updated_at=now()', [session.id, JSON.stringify(state)]);
        return { decision: decisionView(state, user) };
    });
}
export async function resumeFinalSwipe(user: string) {
    const result = await queryPostgres("select original_session_id as session_id,id as round_id from final_swipe_rounds where $1=any(member_ids) and state->>'status'='voting' order by updated_at desc limit 1", [user]);
    return { sessionId: result.rows[0]?.session_id ?? null, roundId: result.rows[0]?.round_id ?? null };
}

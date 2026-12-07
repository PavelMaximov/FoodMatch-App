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
        const session = await lockActivePair(user, { sessionId: input.sessionId });
        if (session.memberIds.length !== 2)
            throw new AppError('Both partners must be in the session.', 409, 'PAIR_REQUIRED');
        const generation = session.preparedDeckGeneration;
        const stored = await queryPostgres('select state from pair_decisions where session_id=$1', [session.id]);
        let state: Decision | null = stored.rows[0]?.state ?? null;
        if (state && (state.generation !== generation || [...state.members].sort().join() !== [...session.memberIds].sort().join()))
            state = null;
        if (!input.action)
            return { decision: decisionView(state, user) };
        // A replay or a simultaneous partner action observes the committed choice.
        if (input.action !== 'vote' && ((state?.id ?? null) !== (input.roundId ?? null) || (state?.revision ?? 0) !== input.revision))
            return { decision: decisionView(state, user) };
        if (input.action === 'vote') {
            if (!state || state.id !== input.roundId)
                throw new AppError('This round has ended. Refresh your choice.', 409, 'DECISION_CHANGED');
            if (state.status !== 'voting') {
                if (state.votes[user]?.[input.dishId!] === input.like)
                    return { decision: decisionView(state, user) };
                throw new AppError('This round has ended. Refresh your choice.', 409, 'DECISION_CHANGED');
            }
            if (!state.dishIds.includes(input.dishId!))
                throw new AppError('Dish is not in this round.', 400);
            const votes = state.votes[user] ??= {};
            if (typeof votes[input.dishId!] === 'boolean' && votes[input.dishId!] !== input.like)
                throw new AppError('This vote is already saved.', 409);
            votes[input.dishId!] = input.like!;
            finishDecision(state);
        }
        else {
            if (input.action === 'start' && state?.status === 'voting')
                return { decision: decisionView(state, user) };
            const rows = await queryPostgres("select distinct m.dish_id from matches m join dishes d on d.id=m.dish_id where m.couple_session_id=$1 and m.mode='paired' order by m.dish_id", [session.id]);
            const ids = rows.rows.map(row => row.dish_id as string);
            if (!ids.length)
                throw new AppError('Keep swiping together to find matches first.', 409, 'NO_PAIR_MATCHES');
            const previous = state?.winnerId;
            state = { id: randomUUID(), revision: (state?.revision ?? 0) + 1, generation, members: session.memberIds, dishIds: ids, votes: {}, status: input.action === 'random' || ids.length === 1 ? 'selected' : 'voting', winnerId: null };
            if (state.status === 'selected')
                state.winnerId = choose(ids, previous);
        }
        await queryPostgres('insert into pair_decisions(session_id,state) values($1,$2) on conflict(session_id) do update set state=excluded.state,updated_at=now()', [session.id, JSON.stringify(state)]);
        return { decision: decisionView(state, user) };
    });
}

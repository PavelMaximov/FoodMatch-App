import { randomInt } from 'crypto';
export type Decision = {
    id: string;
    revision: number;
    generation: number;
    members: string[];
    dishIds: string[];
    votes: Record<string, Record<string, boolean>>;
    status: 'voting' | 'selected' | 'no_consensus';
    winnerId: string | null;
};
export function choose(ids: string[], previous?: string | null): string {
    const candidates = ids.length > 1 ? ids.filter(id => id !== previous) : ids;
    return candidates[randomInt(candidates.length)];
}
export function finishDecision(state: Decision): void {
    if (!state.members.every(user => state.dishIds.every(id => typeof state.votes[user]?.[id] === 'boolean')))
        return;
    const mutual = state.dishIds.filter(id => state.members.every(user => state.votes[user][id]));
    state.status = mutual.length ? 'selected' : 'no_consensus';
    state.winnerId = mutual.length ? choose(mutual) : null;
}
export function decisionView(state: Decision | null, user: string) {
    if (!state)
        return null;
    const { votes, ...publicState } = state;
    return { ...publicState, myVotes: votes[user] ?? {}, completedCount: state.members.filter(member => state.dishIds.every(id => typeof votes[member]?.[id] === 'boolean')).length };
}

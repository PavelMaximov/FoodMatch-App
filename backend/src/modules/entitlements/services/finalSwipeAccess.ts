import { createHash, createHmac, timingSafeEqual } from 'crypto';
import { AppError } from '../../../core/errors/AppError';
import { queryPostgres } from '../../../shared/db/postgresClient';
import { entitlementService } from './entitlementService';
export const FINAL_SWIPE_WEEKLY_LIMIT = 2;
export function pairIdentity(members: string[]): string {
    if (new Set(members).size !== 2)
        throw new AppError('Both partners are required.', 409, 'PAIR_REQUIRED');
    return createHash('sha256').update([...members].sort().join(':')).digest('hex');
}
export function weekStart(now = new Date()): string {
    const date = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
    date.setUTCDate(date.getUTCDate() - (date.getUTCDay() + 6) % 7);
    return date.toISOString().slice(0, 10);
}
export async function lockPairQuota(members: string[]) {
    const key = pairIdentity(members);
    await queryPostgres('select pg_advisory_xact_lock(hashtext($1))', [`final-swipe:${key}`]);
    return key;
}
export async function finalSwipeAccess(members: string[], activeRound = false) {
    const key = pairIdentity(members);
    const premium = await entitlementService.resolvePairFeature(members, 'final_swipe');
    const rows = await queryPostgres('select count(*)::int as used from final_swipe_rewards where pair_key=$1 and week_start=$2 and verified_at is not null', [key, weekStart()]);
    const remaining = Math.max(0, FINAL_SWIPE_WEEKLY_LIMIT - Number(rows.rows[0]?.used ?? 0));
    const grants = await queryPostgres('select id from final_swipe_rewards where pair_key=$1 and verified_at is not null and consumed_round_id is null and expires_at>now() order by created_at limit 1', [key]);
    return { feature: 'final_swipe', premium, activeRound, allowed: activeRound || premium || !!grants.rows[0], rewardId: grants.rows[0]?.id as string | undefined, rewardedRemaining: remaining, adsAvailable: testRewardedEnabled() };
}
// A real provider must verify signed server-side completion events. Client SDK
// callbacks alone are never sufficient. This adapter is test-environment only.
export interface RewardVerifier {
    verify(challengeId: string, proof: string): Promise<string>;
}
export function testRewardedEnabled(): boolean {
    return process.env.NODE_ENV === 'test' && process.env.FINAL_SWIPE_TEST_ADS === '1' && (process.env.FINAL_SWIPE_TEST_SECRET?.length ?? 0) >= 32;
}
export class TestRewardVerifier implements RewardVerifier {
    async verify(id: string, proof: string) {
        if (!testRewardedEnabled())
            throw new AppError('Rewarded ads are not available yet.', 503, 'ADS_UNAVAILABLE');
        const expected = createHmac('sha256', process.env.FINAL_SWIPE_TEST_SECRET!).update(id).digest('hex');
        const actual = Buffer.from(proof);
        const trusted = Buffer.from(expected);
        if (actual.length !== trusted.length || !timingSafeEqual(actual, trusted))
            throw new AppError('Reward completion could not be verified.', 403, 'INVALID_REWARD');
        return `test:${id}`;
    }
}

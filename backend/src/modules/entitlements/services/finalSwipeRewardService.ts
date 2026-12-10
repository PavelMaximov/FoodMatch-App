import { createHmac } from 'crypto';
import { AppError } from '../../../core/errors/AppError';
import { queryPostgres, withPostgresTransaction } from '../../../shared/db/postgresClient';
import { lockActivePair } from '../../couples/services/pairSessionGuard';
import { finalSwipeAccess, lockPairQuota, RewardVerifier, TestRewardVerifier, testRewardedEnabled, weekStart } from './finalSwipeAccess';
export async function createFinalSwipeChallenge(user: string, sessionId: string) {
    return withPostgresTransaction(async () => {
        const session = await lockActivePair(user, { sessionId });
        const key = await lockPairQuota(session.memberIds);
        const access = await finalSwipeAccess(session.memberIds);
        if (!access.adsAvailable)
            throw new AppError('Rewarded ads are not available yet.', 503, 'ADS_UNAVAILABLE');
        if (access.rewardedRemaining < 1)
            throw new AppError('The pair weekly limit has been reached.', 403, 'REWARD_LIMIT');
        const result = await queryPostgres("insert into final_swipe_rewards(pair_key,user_id,session_id,week_start,expires_at) values($1,$2,$3,$4,now()+interval '15 minutes') returning id", [key, user, sessionId, weekStart()]);
        return { challengeId: result.rows[0].id };
    });
}
export async function verifyFinalSwipeReward(user: string, sessionId: string, challenge: string, proof: string, verifier: RewardVerifier = new TestRewardVerifier()) {
    // Verification failures do not reserve or consume a weekly attempt.
    const event = await verifier.verify(challenge, proof);
    return withPostgresTransaction(async () => {
        const session = await lockActivePair(user, { sessionId });
        const key = await lockPairQuota(session.memberIds);
        const row = (await queryPostgres('select * from final_swipe_rewards where id=$1 for update', [challenge])).rows[0];
        if (!row || row.user_id !== user || row.session_id !== sessionId || row.pair_key !== key)
            throw new AppError('Invalid reward challenge.', 403);
        if (row.verified_at)
            return finalSwipeAccess(session.memberIds);
        if (new Date(row.expires_at) <= new Date() || weekStart(new Date(row.week_start)) !== weekStart())
            throw new AppError('Reward challenge expired.', 409);
        const access = await finalSwipeAccess(session.memberIds);
        if (access.rewardedRemaining < 1)
            throw new AppError('The pair weekly limit has been reached.', 403, 'REWARD_LIMIT');
        await queryPostgres("update final_swipe_rewards set verified_at=now(),expires_at=now()+interval '7 days',provider_event_id=$2 where id=$1", [challenge, event]);
        return finalSwipeAccess(session.memberIds);
    });
}
export async function testCompletionProof(user: string, challenge: string) {
    if (!testRewardedEnabled())
        throw new AppError('Not found.', 404);
    const row = (await queryPostgres('select id from final_swipe_rewards where id=$1 and user_id=$2 and expires_at>now()', [challenge, user])).rows[0];
    if (!row)
        throw new AppError('Invalid challenge.', 403);
    return { proof: createHmac('sha256', process.env.FINAL_SWIPE_TEST_SECRET!).update(challenge).digest('hex') };
}

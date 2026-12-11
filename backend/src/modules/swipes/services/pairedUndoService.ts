import { AppError } from '../../../core/errors/AppError';
import { domainRepositories } from '../../../infrastructure/repositories/domainRepositories';
import { queryPostgres, withPostgresTransaction } from '../../../shared/db/postgresClient';
import { lockActivePair } from '../../couples/services/pairSessionGuard';

export type PairedUndoInput = { coupleSessionId: string; swipeId: string; dishId: string };

export async function undoPairedSwipe(userId: string, input: PairedUndoInput) {
  return withPostgresTransaction(async () => {
    const session = await lockActivePair(userId, {sessionId: input.coupleSessionId});
    if (session.memberIds.length !== 2 || session.preparedDeckMeta.status !== 'ready' ||
        !['active','idle',undefined].includes(session.pairLifecycleState.status as any)) {
      throw new AppError('The shared deck is not ready.',409,'PAIR_DECK_NOT_READY');
    }
    if (!session.preparedDeckDishIds.includes(input.dishId))
      throw new AppError('This dish is not in your current shared deck.',409,'DISH_NOT_IN_PAIR_DECK');
    const swipes = await domainRepositories.swipes.listForUserSession(userId,session.id,'paired');
    const target = swipes.find(swipe => swipe.id === input.swipeId);
    if (target && (target.dishId !== input.dishId || swipes[0]?.id !== target.id))
      throw new AppError('Only your latest swipe can be undone.',409,'UNDO_SWIPE_CHANGED');
    // Retry an acknowledged/ambiguous deletion safely. An old request must
    // never remove a new swipe for this dish or another user's latest action.
    if (!target && swipes.some(swipe => swipe.dishId === input.dishId))
      throw new AppError('This swipe has changed. Refresh and try again.',409,'UNDO_SWIPE_CHANGED');
    let removedMatchId: string | null = null;
    if (target) {
      const deleted = await queryPostgres(
        "delete from swipes where id=$1 and user_id=$2 and couple_session_id=$3 and mode='paired' and dish_id=$4",
        [target.id,userId,session.id,target.dishId],
      );
      if (deleted.rowCount !== 1)
        throw new AppError('This swipe has changed. Refresh and try again.',409,'UNDO_SWIPE_CHANGED');
      if (target.direction === 'like') {
        const removed = await queryPostgres(
          "delete from matches where couple_session_id=$1 and dish_id=$2 and mode='paired' returning id",
          [session.id,target.dishId],
        );
        removedMatchId = removed.rows[0]?.id ?? null;
      }
    }
    const matches = await domainRepositories.matches.listForCouple(session.id);
    return {undo:{
      success:true, alreadyUndone:!target, mode:'paired',
      sessionId:session.id, swipeId:input.swipeId, restoredDishId:input.dishId,
      removedMatchId, badgeCount:matches.length, badgeDelta:removedMatchId ? -1 : 0,
    }};
  });
}

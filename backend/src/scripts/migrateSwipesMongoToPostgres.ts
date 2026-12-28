/** Migration-only script. Not imported by runtime app code. */
import { connectDatabase } from '../config/database';
import { CoupleSessionModel } from '../modules/couples/models/CoupleSession';
import { SwipeModel } from '../modules/swipes/models/Swipe';
import { closePostgresPool, queryPostgres } from '../shared/db/postgresClient';
import { dishUuid, migrationSummary, requireUserUuid } from './migration/sessionMigrationSupport';

async function run() {
  await connectDatabase();
  let read = 0, written = 0, skipped = 0;
  for (const swipe of await SwipeModel.find().lean()) {
    read++;
    try {
      const userId = await requireUserUuid(swipe.userId);
      const dishId = await dishUuid(swipe.dishId);
      if (!dishId) throw Error('dish mapping missing');
      const legacy = await CoupleSessionModel.findById(swipe.coupleId).select('inviteCode').lean();
      const session = await queryPostgres<{ id: string }>(
        'select id from couple_sessions where invite_code=$1',
        [legacy?.inviteCode],
      );
      if (!session.rows[0]) throw Error('session mapping missing');
      await queryPostgres(
        "insert into swipes(user_id,dish_id,mode,direction,couple_session_id,created_at) values($1,$2,'paired',$3,$4,$5) on conflict do nothing",
        [userId, dishId, swipe.direction, session.rows[0].id, swipe.createdAt],
      );
      written++;
    } catch (error) {
      skipped++;
      console.warn(error);
    }
  }
  migrationSummary('swipes', read, written, skipped);
}

run().finally(closePostgresPool);

import { createHash } from 'crypto';
import { queryPostgres } from '../../../shared/db/postgresClient';
import { AppError } from '../../../core/errors/AppError';
import { domainRepositories } from '../../../infrastructure/repositories/domainRepositories';
import { loadDishesById } from '../../../shared/db/dishIdMapping';
import { toDishDto } from '../../dishes/dto/dishDto';
export class MatchQueryService {
  async getMyMatches(userId: string, mode: 'solo' | 'paired' | 'all' | undefined, options: {scope?: 'current' | 'all'; sessionId?: string; snapshot: true; knownRevision?: string}): Promise<any>;
  async getMyMatches(userId: string, mode?: 'solo' | 'paired' | 'all', options?: {scope?: 'current' | 'all'; sessionId?: string}): Promise<any[]>;
  async getMyMatches(
    userId: string,
    mode: 'solo' | 'paired' | 'all' = 'all',
    options: { scope?: 'current' | 'all'; sessionId?: string; knownRevision?: string; snapshot?: boolean } = {},
  ): Promise<any> {
    if (mode === 'all') {
      const pair = await domainRepositories.coupleSessions.findActiveForUser(userId);
      mode = pair ? 'paired' : 'solo';
    }
    let rows;
    let resolvedSoloSessionId: string | undefined;
    if (mode === 'paired') {
      const session = await domainRepositories.coupleSessions.findActiveForUser(userId);
      if (options.sessionId && options.sessionId !== session?.id) {
        throw new AppError('This pair session is no longer current.', 409, 'PAIR_SESSION_CHANGED');
      }
      if (!session) return options.snapshot ? { matches: [], revision: 'empty' } : [];
      rows = await domainRepositories.matches.listForCouple(session.id);
    } else if (mode === 'solo') {
      const session = options.sessionId
        ? await domainRepositories.soloSessions.findByIdForUser(
            options.sessionId,
            userId,
          )
        : await domainRepositories.soloSessions.findActive(userId);
      if (options.sessionId && !session)
        throw new AppError(
          'This solo session is not available.',
          403,
          'SOLO_SESSION_FORBIDDEN',
        );
      resolvedSoloSessionId = session?.id;
      if (!resolvedSoloSessionId) return options.snapshot ? { matches: [], revision: 'empty' } : [];
      rows = await domainRepositories.matches.listForSoloSession(
        userId,
        resolvedSoloSessionId,
      );
    } else {
      return [];
    }
    let revision: string | undefined;
    if (options.snapshot) {
      const metadata = rows.length ? await queryPostgres(
        'select id,updated_at from dishes where id=any($1::uuid[]) order by id',
        [rows.map(row => row.dishId)],
      ) : { rows: [] };
      revision = createHash('sha256').update(JSON.stringify([rows, metadata.rows])).digest('hex');
      if (revision === options.knownRevision) return { unchanged: true, revision };
    }
    const dishes = await loadDishesById(rows.map((r) => r.dishId));
    const matches = rows
      .map((m) => {
        const dish = toDishDto(dishes.get(m.dishId));
        if (!dish) return null;
        return {
          id: m.id,
          coupleId: m.coupleSessionId,
          sessionId:
            m.mode === 'solo' ? resolvedSoloSessionId : m.coupleSessionId,
          users: m.mode === 'paired' ? [] : [userId],
          dish,
          createdAt: m.createdAt,
          mode: m.mode,
          matchType: m.mode === 'solo' ? 'solo_pick' : 'pair_match',
        };
      })
      .filter(Boolean);
    return options.snapshot ? { matches, revision } : matches;
  }
  async getMySwipeHistory(userId: string) {
    const s = await domainRepositories.coupleSessions.findActiveForUser(userId);
    if (!s) throw new AppError('User has no active session', 404);
    const rows = await domainRepositories.swipes.listForUserSession(
        userId,
        s.id,
        'paired',
      ),
      dishes = await loadDishesById(rows.map((r) => r.dishId));
    return rows
      .map((r) => ({
        id: r.id,
        direction: r.direction,
        createdAt: r.createdAt,
        dish: toDishDto(dishes.get(r.dishId)),
      }))
      .filter((x) => x.dish);
  }
}

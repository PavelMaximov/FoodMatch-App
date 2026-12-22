import { lockActivePair, lockSessionUsers, PairScope } from './pairSessionGuard';
import { AppError } from '../../../core/errors/AppError';
import { generateInviteCode } from '../../../core/utils/inviteCode';
import { PairFilterStateRecord } from '../../../domain/repositories/CoupleSessionRepository';
import { CoupleSessionRecord } from '../../../domain/repositories/types';
import { domainRepositories } from '../../../infrastructure/repositories/domainRepositories';
import {
  queryPostgres,
  withPostgresTransaction,
} from '../../../shared/db/postgresClient';
import { requireAdvancedFilterAccess } from '../../entitlements/services/featureAccessService';
import {
  CoupleFilterStatePayload,
  normalizeCoupleFilterStatePayload,
} from '../domain/coupleFilterPolicy';
export {
  CoupleFilterStatePayload,
  normalizeCoupleFilterStatePayload,
} from '../domain/coupleFilterPolicy';
export type JoinSessionOptions = { replaceEmptyCurrentSession?: boolean };
const inviteLifetimeMs = 24 * 60 * 60 * 1000;
const idle = () => ({
  requestedBy: [],
  status: 'idle',
  generation: 0,
  updatedAt: null,
});
export class CoupleService {
  async getMyActiveSession(userId: string) {
    const s = await domainRepositories.coupleSessions.findActiveForUser(userId);
    return s ? this.dto(s) : null;
  }
  async createSession(userId: string) {
    return withPostgresTransaction(async () => {
      await lockSessionUsers([userId]);
      return this.createSessionLocked(userId);
    });
  }
  private async createSessionLocked(userId: string) {
    if (await domainRepositories.soloSessions.findActive(userId))
      throw new AppError(
        'Please finish or leave your solo session before starting a pair session.',
        409,
        'ACTIVE_SOLO_SESSION_EXISTS',
      );
    if (await domainRepositories.coupleSessions.findActiveForUser(userId))
      throw new AppError(
        'You already have an active swipe session.',
        409,
        'ACTIVE_SESSION_EXISTS',
      );
    const s = await domainRepositories.coupleSessions.create({
      inviteCode: await this.code(),
      createdBy: userId,
      memberIds: [userId],
    });
    return this.dto(s);
  }
  async joinSession(userId: string, code: string, o: JoinSessionOptions = {}) {
    return withPostgresTransaction(async () => {
      const target = await domainRepositories.coupleSessions.findByInviteCode(code.trim().toUpperCase());
      await lockSessionUsers([userId, ...(target?.memberIds ?? [])]);
      await queryPostgres(
        'select id from couple_sessions where invite_code=$1 for update',
        [code.trim().toUpperCase()],
      );
      return this.joinSessionLocked(userId, code, o);
    });
  }
  private async joinSessionLocked(
    userId: string,
    code: string,
    o: JoinSessionOptions = {},
  ) {
    const target = await domainRepositories.coupleSessions.findByInviteCode(
      code.trim().toUpperCase(),
    );
    if (!target)
      throw new AppError('Invalid session code.', 404, 'INVALID_INVITE_CODE');
    if (target.status !== 'active')
      throw new AppError(
        'This session is no longer active.',
        409,
        'SESSION_INACTIVE',
      );
    if (target.memberIds.includes(userId))
      throw new AppError(
        target.createdBy === userId
          ? 'You can’t join your own session.'
          : 'You are already in this session.',
        409,
        target.createdBy === userId
          ? 'CANNOT_JOIN_OWN_SESSION'
          : 'ALREADY_IN_TARGET_SESSION',
      );
    if (target.memberIds.length >= 2)
      throw new AppError('This session is already full.', 409, 'SESSION_FULL');
    if (Date.now() >= target.createdAt.getTime() + inviteLifetimeMs)
      throw new AppError(
        'This invite code has expired. Ask the host to create a new session.',
        410,
        'INVITE_CODE_EXPIRED',
      );
    if (await domainRepositories.soloSessions.findActive(userId))
      throw new AppError(
        'Please finish or leave your solo session before joining a pair session.',
        409,
        'ACTIVE_SOLO_SESSION_EXISTS',
      );
    const active =
      await domainRepositories.coupleSessions.findActiveForUser(userId);
    if (active) {
      if (!o.replaceEmptyCurrentSession)
        throw new AppError(
          'You already have an active swipe session.',
          409,
          'ACTIVE_SESSION_EXISTS',
        );
      if (active.memberIds.length !== 1)
        throw new AppError(
          'Please leave your current session before joining another one.',
          409,
          'ACTIVE_SESSION_HAS_PARTNER',
        );
      await this.closeForHistory(active);
    }
    const members = [...target.memberIds, userId];
    await domainRepositories.coupleSessions.clearFilterStates(target.id);
    const s = await domainRepositories.coupleSessions.update(target.id, {
      memberIds: members,
      pairKey: members.slice().sort().join('_'),
      preparedDeckDishIds: [],
      preparedDeckMeta: { status: 'idle' },
    });
    return this.dto(s!);
  }
  async markPartnerDisconnected(userId: string, scope: PairScope = {}) {
    return withPostgresTransaction(async () => {
      await lockSessionUsers([userId]);
      return this.disconnectLocked(userId, scope);
    });
  }
  private async disconnectLocked(userId: string, scope: PairScope) {
    let s = await domainRepositories.coupleSessions.findActiveForUser(userId);
    if (!s) return { status: 'none' };
    s = await lockActivePair(userId, { ...scope, sessionId: scope.sessionId ?? s.id });
    const generation =
      Number((s.pairLifecycleState as any).generation ?? 0) + 1;
    await domainRepositories.coupleSessions.clearFilterStates(s.id);
    await domainRepositories.coupleSessions.update(s.id, {
      preparedDeckDishIds: [],
      preparedDeckMeta: { status: 'idle' },
      pairLifecycleState: {
        status: 'needs_resync',
        reason: 'partner_logged_out',
        changedBy: userId,
        generation,
        updatedAt: new Date(),
      },
      restartState: idle(),
    });
    return { status: 'needs_resync', sessionId: s.id, generation };
  }
  async markFilterChangeStarted(userId: string) {
    const s = await domainRepositories.coupleSessions.findActiveForUser(userId);
    return s
      ? {
          status: 'local_editing',
          sessionId: s.id,
          generation: (s.pairLifecycleState as any).generation ?? 0,
        }
      : { status: 'none' };
  }
  async commitFilterChange(userId: string) {
    // Saving starts the round; a retry must not reset the partner again.
    const s = await this.require(userId);
    const generation = Number(s.pairLifecycleState.generation ?? 0);
    return {
      status: s.pairLifecycleState.status,
      eventId: String(generation),
      sessionId: s.id,
      generation,
    };
  }
  private async lockFilterSession(userId: string, scope: PairScope = {}) {
    return lockActivePair(userId, scope);
  }
  async leaveSession(userId: string, scope: PairScope = {}) {
    return withPostgresTransaction(async () => {
      await lockSessionUsers([userId]);
      const active = await domainRepositories.coupleSessions.findActiveForUser(userId);
      if (!active) return { message: 'No active session', alreadyLeft: true };
      const session = await lockActivePair(userId, scope);
      await this.closeForHistory(session);
      return { message: 'Left session', left: true, sessionDeleted: false };
    });
  }
  async closeActiveSession(userId: string) {
    const session =
      await domainRepositories.coupleSessions.findActiveForUser(userId);
    if (session) await this.closeForHistory(await lockActivePair(userId, { sessionId: session.id }));
  }

  private async closeForHistory(session: CoupleSessionRecord) {
    // Preserve memberIds, pairKey, paired swipes and mutual matches. Current
    // endpoints resolve status=active; history authorizes the original members.
    await domainRepositories.coupleSessions.update(session.id, {
      status: 'closed',
      closedAt: new Date(),
      preparedDeckDishIds: [],
      preparedDeckFiltersHash: null,
      preparedDeckMeta: { status: 'idle' },
      restartState: idle(),
      pairLifecycleState: idle(),
    });
    await domainRepositories.coupleSessions.clearFilterStates(session.id);
  }
  async resetSession(userId: string) {
    const s = await this.require(userId);
    await Promise.all([
      domainRepositories.swipes.deleteForSession(s.id, 'paired'),
      domainRepositories.matches.deleteForCouple(s.id),
      domainRepositories.coupleSessions.clearFilterStates(s.id),
    ]);
    await domainRepositories.coupleSessions.update(s.id, {
      preparedDeckDishIds: [],
      preparedDeckMeta: { status: 'idle' },
    });
    return { message: 'Session swipes and matches reset', coupleId: s.id };
  }
  async getFilterState(userId: string) {
    return this.filterResponse(await this.require(userId), userId);
  }
  async updateMyFilterState(userId: string, p: CoupleFilterStatePayload, scope: PairScope = {}) {
    await requireAdvancedFilterAccess(
      userId,
      p.choices ?? p.filter ?? p.filters ?? p,
    );
    return withPostgresTransaction(async () => {
      const started = Date.now(),
        s = await this.lockFilterSession(userId, scope),
        filters = normalizeCoupleFilterStatePayload(p);
      const states = await domainRepositories.coupleSessions.listFilterStates(
        s.id,
      );
      if (
        s.preparedDeckMeta.status === 'ready' ||
        (s.pairLifecycleState.status !== 'partner_action_required' &&
          states.length === 2 &&
          states.every((state) => state.confirmed))
      ) {
        for (const state of states) {
          await domainRepositories.coupleSessions.upsertFilterState(s.id, {
            ...state,
            confirmed: false,
            confirmedAt: null,
          });
        }
        await domainRepositories.coupleSessions.update(s.id, {
          pairLifecycleState: {
            status: 'partner_action_required',
            reason: 'filter_change',
            changedBy: userId,
            generation: Number(s.pairLifecycleState.generation ?? 0) + 1,
            updatedAt: new Date(),
          },
        });
      }
      await domainRepositories.coupleSessions.upsertFilterState(s.id, {
        userId,
        filters,
        confirmed: false,
        confirmedAt: null,
      });
      await domainRepositories.coupleSessions.update(s.id, {
        preparedDeckDishIds: [],
        preparedDeckMeta: { status: 'idle' },
      });
      const response = await this.filterResponse(
        (await domainRepositories.coupleSessions.findById(s.id))!,
        userId,
      );
      if (process.env.NODE_ENV !== 'production')
        console.info(`[PairFilterState] save ms=${Date.now() - started}`);
      return response;
    });
  }
  async confirmMyFilterState(userId: string, scope: PairScope = {}) {
    return withPostgresTransaction(async () => {
      const s = await this.lockFilterSession(userId, scope),
        states = await domainRepositories.coupleSessions.listFilterStates(s.id),
        mine = states.find((x) => x.userId === userId);
      await requireAdvancedFilterAccess(userId, mine?.filters ?? {});
      await domainRepositories.coupleSessions.upsertFilterState(s.id, {
        userId,
        filters: mine?.filters ?? {},
        confirmed: true,
        confirmedAt: new Date(),
      });
      return this.filterResponse(s, userId);
    });
  }
  async resetFilterState(userId: string, scope: PairScope = {}) {
    return withPostgresTransaction(async () => {
      const s = await lockActivePair(userId, scope);
      await domainRepositories.coupleSessions.clearFilterStates(s.id);
      await domainRepositories.coupleSessions.update(s.id, {
        preparedDeckDishIds: [],
        preparedDeckMeta: { status: 'idle' },
      });
      return this.filterResponse(s, userId);
    });
  }
  private async filterResponse(s: CoupleSessionRecord, u: string) {
    const states = await domainRepositories.coupleSessions.listFilterStates(
        s.id,
      ),
      mine = states.find((x) => x.userId === u) ?? {
        userId: u,
        filters: {},
        confirmed: false,
        confirmedAt: null,
      },
      partner = states.find((x) => x.userId !== u),
      both = Boolean(partner && mine.confirmed && partner.confirmed);
    return {
      sessionId: s.id,
      generation: Number(s.pairLifecycleState.generation ?? 0),
      myChoices: {
        ...(mine.filters as any),
        confirmed: mine.confirmed,
        updatedAt: mine.confirmedAt,
      },
      partnerChoices: partner
        ? {
            ...(partner.filters as any),
            confirmed: partner.confirmed,
            updatedAt: partner.confirmedAt,
          }
        : null,
      bothConfirmed: both,
      compatibility: this.compat(mine, partner),
      status: both ? 'ready' : 'draft',
      memberCount: s.memberIds.length,
      partnerPresent: s.memberIds.some((x) => x !== u),
      confirmedCount: states.filter((x) => x.confirmed).length,
      requiredConfirmedCount: s.memberIds.length,
    };
  }
  private compat(a: PairFilterStateRecord, b?: PairFilterStateRecord) {
    if (!b) return 0;
    const af = a.filters as any,
      bf = b.filters as any,
      score = (x: string[] = [], y: string[] = [], n: number) =>
        !x.length || !y.length
          ? 0
          : Math.round(
              (x.filter((v) => y.includes(v)).length /
                Math.max(x.length, y.length)) *
                n,
            );
    return Math.min(
      100,
      score(af.cuisines, bf.cuisines, 40) + score(af.moods, bf.moods, 30) + 20,
    );
  }
  private async require(u: string) {
    const s = await domainRepositories.coupleSessions.findActiveForUser(u);
    if (!s)
      throw new AppError(
        'This pair session is no longer active.',
        404,
        'PAIR_SESSION_INACTIVE',
      );
    return s;
  }
  private async code() {
    for (let i = 0; i < 10; i++) {
      const c = generateInviteCode();
      if (!(await domainRepositories.coupleSessions.findByInviteCode(c)))
        return c;
    }
    throw new AppError('Failed to generate unique invite code', 500);
  }
  private async dto(s: CoupleSessionRecord) {
    const profiles = await queryPostgres<{ id: string; display_name: string | null; avatar_url: string | null }>(
      'select id,display_name,avatar_url from profiles where id=any($1::uuid[])',
      [s.memberIds],
    );
    const by = new Map(
      profiles.rows.map((x) => [
        x.id,
        {
          _id: x.id,
          id: x.id,
          displayName: x.display_name,
          avatarUrl: x.avatar_url,
        },
      ]),
    );
    return {
      _id: s.id,
      id: s.id,
      inviteCode: s.inviteCode,
      status: s.status,
      createdBy: s.createdBy,
      members: s.memberIds.map((x) => by.get(x) ?? { _id: x, id: x }),
      preparedDeck: {
        status:
          (s.preparedDeckMeta as any).status ??
          (s.preparedDeckDishIds.length ? 'ready' : 'idle'),
        dishIds: s.preparedDeckDishIds,
        ...s.preparedDeckMeta,
      },
      restartState: s.restartState,
      pairLifecycleState: s.pairLifecycleState,
      createdAt: s.createdAt,
      updatedAt: s.updatedAt,
    };
  }
}

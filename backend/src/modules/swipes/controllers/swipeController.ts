import { undoPairedSwipe } from '../services/pairedUndoService';
import { MatchQueryService } from '../../matches/services/matchQueryService';
import { Response } from 'express';
import { AuthRequest } from '../../../core/middleware/authMiddleware';
import { SwipeService } from '../services/swipeService';
import { SessionResumeService } from '../services/sessionResumeService';

const swipeService = new SwipeService();

export class SwipeController {
  async undo(req: AuthRequest, res: Response) {
    res.json(await undoPairedSwipe(req.user!.id,req.body));
  }

  async resumeState(req: AuthRequest, res: Response) {
    res.json(await new SessionResumeService().getForUser(req.user!.id));
  }

  async create(req: AuthRequest, res: Response) {
    if (process.env.DEBUG_SWIPE_PIPELINE === '1') {
      console.log(
        '[debug][swipeController.create] userId=%s direction=%s hasDishId=%s',
        req.userId,
        req.body?.direction,
        Boolean(req.body?.dishId)
      );
    }
    const { dishId, direction, coupleSessionId } = req.body;
    const swipe = await swipeService.createSwipe(req.user!.id, dishId, direction, coupleSessionId);
    res.status(201).json({ swipe });
  }

  async matches(req: AuthRequest, res: Response) {
    const rawMode = typeof req.query.mode === 'string' ? req.query.mode : 'all';
    const mode = rawMode === 'solo' || rawMode === 'paired' || rawMode === 'all' ? rawMode : 'all';
    const scope = 'current' as const;
    const sessionId = typeof req.query.sessionId === 'string' ? req.query.sessionId : undefined;
    if (req.query.snapshot === '1') {
      const knownRevision = typeof req.query.knownRevision === 'string' ? req.query.knownRevision : undefined;
      res.json(await new MatchQueryService().getMyMatches(req.user!.id, mode, {scope,sessionId,snapshot:true,knownRevision}));
      return;
    }
    if (process.env.NODE_ENV !== 'production') console.info(`[Matches] request user=${req.user!.id} mode=${mode} scope=${scope} sessionId=${sessionId ?? 'none'}`);
    const matches = await swipeService.getMyMatches(req.user!.id, mode, { scope, sessionId });
    if (process.env.NODE_ENV !== 'production') {
      const sessionIds = [...new Set(matches.map((match: any) => match.sessionId).filter(Boolean))];
      console.info(`[Matches] result count=${matches.length} sessionIds=${sessionIds.join(',') || 'none'}`);
      console.info(`[Matches] result dishIds=${matches.slice(0, 5).map((match: any) => match.dish?.id).filter(Boolean).join(',') || 'none'}`);
    }
    res.json({ matches });
  }

  async history(req: AuthRequest, res: Response) {
    const history = await swipeService.getMySwipeHistory(req.user!.id);
    res.json({ history });
  }
}

export const swipeController = new SwipeController();

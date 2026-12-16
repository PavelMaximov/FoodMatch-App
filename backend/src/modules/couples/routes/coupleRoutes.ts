import { z } from 'zod';
import { pairDecision } from '../services/pairDecisionService';
import { AppError } from '../../../core/errors/AppError';
import { Router } from 'express';
import { AuthRequest, authMiddleware } from '../../../core/middleware/authMiddleware';
import { noStore } from '../../../core/middleware/noStore';
import { asyncHandler } from '../../../core/utils/asyncHandler';
import { coupleJoinRateLimiter, coupleRateLimiter } from '../../../core/middleware/rateLimiters';
import { validateBody } from '../../../shared/validate';
import { coupleController } from '../controllers/coupleController';
import { joinCoupleSchema, pairScopeSchema, updateCoupleFilterStateSchema } from '../dto/coupleSchemas';

const router = Router();

router.post('/create', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.create.bind(coupleController)));
router.post(
  '/join',
  authMiddleware,
  noStore,
  coupleRateLimiter,
  coupleJoinRateLimiter,
  validateBody(joinCoupleSchema),
  asyncHandler(coupleController.join.bind(coupleController)),
);
router.get('/me', authMiddleware, noStore, asyncHandler(coupleController.me.bind(coupleController)));
router.post('/leave', authMiddleware, coupleRateLimiter, validateBody(pairScopeSchema), asyncHandler(coupleController.leave.bind(coupleController)));
router.post('/reset', authMiddleware, coupleRateLimiter, asyncHandler(coupleController.reset.bind(coupleController)));
router.post('/current/partner-disconnect', authMiddleware, noStore, coupleRateLimiter, validateBody(pairScopeSchema), asyncHandler(coupleController.partnerDisconnect.bind(coupleController)));
router.post('/current/filter-change/start', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.startFilterChange.bind(coupleController)));
router.post('/current/filter-change/commit', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.commitFilterChange.bind(coupleController)));
router.post('/continue-as-before', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.continueAsBefore.bind(coupleController)));
router.get('/invitations/pending', authMiddleware, noStore, asyncHandler(coupleController.pendingInvitations.bind(coupleController)));
router.get('/invitations/:id', authMiddleware, noStore, asyncHandler(coupleController.invitationStatus.bind(coupleController)));
router.post('/invitations/:id/accept', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.acceptInvitation.bind(coupleController)));
router.post('/invitations/:id/decline', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.declineInvitation.bind(coupleController)));

router.post('/deck/prepare', authMiddleware, noStore, coupleRateLimiter, asyncHandler(coupleController.prepareDeck.bind(coupleController)));
router.get('/deck', authMiddleware, noStore, asyncHandler(coupleController.getDeck.bind(coupleController)));
router.post('/deck/reset', authMiddleware, coupleRateLimiter, asyncHandler(coupleController.resetDeck.bind(coupleController)));
router.post('/deck/restart-request', authMiddleware, noStore, coupleRateLimiter, validateBody(pairScopeSchema), asyncHandler(coupleController.requestDeckRestart.bind(coupleController)));
router.get('/deck/restart-status', authMiddleware, noStore, asyncHandler(coupleController.getDeckRestartStatus.bind(coupleController)));

router.get('/filter-state', authMiddleware, noStore, asyncHandler(coupleController.getFilterState.bind(coupleController)));
router.put('/filter-state/me', authMiddleware, noStore, coupleRateLimiter, validateBody(updateCoupleFilterStateSchema), asyncHandler(coupleController.updateMyFilterState.bind(coupleController)));
router.post('/filter-state/confirm', authMiddleware, noStore, coupleRateLimiter, validateBody(pairScopeSchema), asyncHandler(coupleController.confirmFilterState.bind(coupleController)));
router.post('/filter-state/reset', authMiddleware, coupleRateLimiter, validateBody(pairScopeSchema), asyncHandler(coupleController.resetFilterState.bind(coupleController)));

const decisionAction = z.object({
  sessionId: z.string().uuid(), action: z.enum(['start','random','vote']),
  roundId: z.string().uuid().nullable(), revision: z.number().int().nonnegative(),
  dishId: z.string().uuid().optional(), like: z.boolean().optional(),
}).strict().refine(value => value.action !== 'vote' || (value.dishId !== undefined && value.like !== undefined));
router.get('/decision', authMiddleware, noStore, asyncHandler(async (req, res) => {
  const id = z.string().uuid().safeParse(req.query.sessionId);
  if (!id.success) throw new AppError('A session ID is required.',400);
  res.json(await pairDecision((req as AuthRequest).user!.id,{sessionId:id.data}));
}));
router.post('/decision', authMiddleware, noStore, coupleRateLimiter, validateBody(decisionAction), asyncHandler(async (req,res) => {
  res.json(await pairDecision((req as AuthRequest).user!.id,req.body));
}));
export default router;

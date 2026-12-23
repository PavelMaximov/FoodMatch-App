import { Request, Response, Router } from 'express';
import { asyncHandler } from '../../../core/utils/asyncHandler';
import { authMiddleware, AuthRequest } from '../../../core/middleware/authMiddleware';
import { authRateLimiter, loginRateLimiter } from '../../../core/middleware/rateLimiters';
import { validateBody } from '../../../shared/validate';
import { z } from 'zod';
import { deleteAccount } from '../services/accountDeletionService';
import { noStore } from '../../../core/middleware/noStore';
import { authController } from '../controllers/authController';
import { loginSchema, measurementPreferenceSchema } from '../dto/authSchemas';

const router = Router();

// The mobile client signs up and verifies directly through Supabase Auth.
// Legacy clients must not create pre-confirmed accounts or get a false success.
function retiredAuthRoute(_req: Request, res: Response) {
  res.status(410).json({ code: 'AUTH_CLIENT_UPDATE_REQUIRED', message: 'Update FoodMatch to continue.' });
}
router.post('/register', noStore, retiredAuthRoute);
router.post('/resend-verification', noStore, retiredAuthRoute);
router.post('/verify-email', noStore, retiredAuthRoute);
router.get('/verify-email', noStore, retiredAuthRoute);
router.post('/login', noStore, loginRateLimiter, validateBody(loginSchema), asyncHandler(authController.login.bind(authController)));
router.post('/refresh', noStore, authRateLimiter, asyncHandler(authController.refresh.bind(authController)));
router.post('/logout', authMiddleware, noStore, asyncHandler(authController.logout.bind(authController)));
router.post('/logout-all', authMiddleware, asyncHandler(authController.logoutAll.bind(authController)));
router.get('/me', authMiddleware, asyncHandler(authController.me.bind(authController)));
router.patch('/me/preferences', authMiddleware, validateBody(measurementPreferenceSchema), asyncHandler(authController.updatePreferences.bind(authController)));
const deletionPassword = z.string().min(1).max(1024);
router.post('/me/delete-account', authMiddleware, noStore, loginRateLimiter,
  validateBody(z.object({ password: deletionPassword })),
  asyncHandler(async (req: AuthRequest, res) => {
    await deleteAccount(req.profile!.email, req.body.password, req.userId!);
    res.json({ success: true });
  }),
);
router.post('/delete-account', noStore, loginRateLimiter,
  validateBody(loginSchema.extend({ password: deletionPassword })),
  asyncHandler(async (req, res) => {
    await deleteAccount(req.body.email, req.body.password);
    res.json({ success: true });
  }),
);

export default router;

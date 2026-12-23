import { Request, Response } from 'express';
import { AuthRequest } from '../../../core/middleware/authMiddleware';
import { AuthService } from '../services/authService';

const authService = new AuthService();
const metadata = (req: Request) => ({ ip: req.ip, userAgent: req.get('user-agent') });

export class AuthController {
  async login(req: Request, res: Response) {
    const { email, password } = req.body;
    res.json(await authService.login(email, password, metadata(req)));
  }
  async refresh(req: Request, res: Response) { res.json(await authService.refresh(req.body.refreshToken, metadata(req))); }
  async logout(req: AuthRequest, res: Response) { res.json(await authService.logout(req.accessToken!)); }
  async logoutAll(req: AuthRequest, res: Response) { res.json(await authService.logoutAll(req.accessToken!)); }
  async me(req: AuthRequest, res: Response) { res.json(await authService.supabaseMe(req)); }
  async updatePreferences(req: AuthRequest, res: Response) {
    res.json(await authService.updateSupabasePreferences(req, req.body.measurementSystemPreference));
  }
}
export const authController = new AuthController();

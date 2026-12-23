import { createClient } from '@supabase/supabase-js';import { env } from '../../../config/env';import { supabaseConfig } from '../../../config/supabase';import { AppError } from '../../../core/errors/AppError';import { AuthRequest } from '../../../core/middleware/authMiddleware';import { getSupabaseAdminClient } from '../../../shared/db/supabaseAdminClient';import { MeasurementPreference,supabaseProfileService } from './supabaseProfileService';
export class AuthService{
 async supabaseMe(req:AuthRequest){if(!req.authUser||!req.profile)throw new AppError('Unauthorized',401);return{user:supabaseProfileService.toUserDto(req.profile,req.authUser),requireEmailVerification:env.REQUIRE_EMAIL_VERIFICATION&&!req.authUser.email_confirmed_at};}
 async updateSupabasePreferences(req:AuthRequest,p:MeasurementPreference){if(!req.authUser)throw new AppError('Unauthorized',401);const profile=await supabaseProfileService.updatePreference(req.authUser,p);return{user:supabaseProfileService.toUserDto(profile,req.authUser)};}
 async login(email:string,password:string,..._rest:any[]){if(!supabaseConfig.anonKey)throw new AppError('Authentication service is not ready',503);const client=createClient(supabaseConfig.url,supabaseConfig.anonKey,{auth:{persistSession:false}});const {data,error}=await client.auth.signInWithPassword({email:email.trim().toLowerCase(),password});if(error||!data.session||!data.user)throw new AppError('Invalid credentials',401);const profile=await supabaseProfileService.ensureProfile(data.user);return{token:data.session.access_token,accessToken:data.session.access_token,refreshToken:data.session.refresh_token,user:supabaseProfileService.toUserDto(profile,data.user),requireEmailVerification:env.REQUIRE_EMAIL_VERIFICATION&&!data.user.email_confirmed_at};}
 async refresh(refreshToken:string,..._rest:any[]){if(!refreshToken||!supabaseConfig.anonKey)throw new AppError('Refresh token is required',400);const client=createClient(supabaseConfig.url,supabaseConfig.anonKey,{auth:{persistSession:false}});const {data,error}=await client.auth.refreshSession({refresh_token:refreshToken});if(error||!data.session||!data.user)throw new AppError('Invalid refresh token',401);const profile=await supabaseProfileService.ensureProfile(data.user);return{token:data.session.access_token,accessToken:data.session.access_token,refreshToken:data.session.refresh_token,user:supabaseProfileService.toUserDto(profile,data.user)};}

 async logout(accessToken: string) {
   return this.signOut(accessToken, 'local');
 }

 async logoutAll(accessToken: string) {
   return this.signOut(accessToken, 'global');
 }

 private async signOut(accessToken: string, scope: 'local' | 'global') {
   if (!accessToken) throw new AppError('Unauthorized', 401);
   const { error } = await getSupabaseAdminClient().auth.admin.signOut(accessToken, scope);
   if (error) throw new AppError('Could not sign out', 502, 'SIGN_OUT_FAILED');
   return { success: true };
 }
}

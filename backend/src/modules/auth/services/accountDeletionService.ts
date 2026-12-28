import { createClient } from '@supabase/supabase-js';
import { supabaseConfig } from '../../../config/supabase';
import { AppError } from '../../../core/errors/AppError';
import { queryPostgres } from '../../../shared/db/postgresClient';
import { getSupabaseAdminClient } from '../../../shared/db/supabaseAdminClient';
import { deleteAccountImages, withAccountMediaLock } from '../../uploads/services/cloudinaryService';

export async function deleteAccount(email: string, password: string, expectedUserId?: string): Promise<void> {
  if (!supabaseConfig.anonKey) throw new AppError('Authentication service is not ready', 503);
  const verifier = createClient(supabaseConfig.url, supabaseConfig.anonKey, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
  const { data, error } = await verifier.auth.signInWithPassword({ email, password });
  if (error || !data.session || !data.user) {
    if (error?.status === 429) throw new AppError('Too many attempts. Please try again later.', 429, 'RATE_LIMITED');
    if (error && (error.status === 0 || (error.status ?? 500) >= 500)) {
      throw new AppError('Authentication service is not ready', 503);
    }
    throw new AppError('Check your account credentials and try again.', 400, 'ACCOUNT_CREDENTIALS_INVALID');
  }

  const userId = data.user.id;
  let deleted = false;
  try {
    if (expectedUserId && userId !== expectedUserId) {
      throw new AppError('Check your account credentials and try again.', 400, 'ACCOUNT_CREDENTIALS_INVALID');
    }

    await withAccountMediaLock(userId, async () => {
      const migration = await queryPostgres<{ ready: boolean }>(
        "select to_regprocedure('foodmatch_private.clean_deleted_foodmatch_profile()') is not null as ready",
      );
      if (!migration.rows[0]?.ready) {
        throw new AppError('Account deletion is temporarily unavailable.', 503, 'ACCOUNT_DELETION_NOT_READY');
      }
      await deleteAccountImages(userId);
      const { error: deletionError } = await getSupabaseAdminClient().auth.admin.deleteUser(userId);
      if (deletionError) {
        console.error('[AccountDeletion] Supabase could not delete user', { status: deletionError.status });
        throw new AppError('Could not delete your account. Please try again.', 502, 'ACCOUNT_DELETION_FAILED');
      }
      deleted = true;
    });
  } finally {
    if (!deleted) await verifier.auth.signOut({ scope: 'local' }).catch(() => undefined);
  }
}

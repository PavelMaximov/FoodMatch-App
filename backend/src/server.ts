import { createApp } from './app/createApp';
import { env } from './config/env';
import { logSupabaseConfigDiagnostics } from './config/supabase';
import { queryPostgres } from './shared/db/postgresClient';

async function bootstrap() {
  logSupabaseConfigDiagnostics();
  console.info(`[DomainStore] active=${env.DATA_STORE}`);
  console.info(`[Runtime] nodeEnv=${env.NODE_ENV}`);
  await queryPostgres('select 1');
  console.info('[Database] postgres connected');
  console.info('[MongoDB] runtime disabled');

  const app = createApp();
  app.listen(env.PORT, env.HOST, () => {
    console.log(`Server listening on ${env.HOST}:${env.PORT}`);
  });
}

bootstrap().catch(() => {
  console.error('Failed to start server. Check database connectivity and server configuration.');
  process.exit(1);
});

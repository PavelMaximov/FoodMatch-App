# Backend environment

Start with [the local example](../backend/.env.example). Set variables in the hosting service's environment for production. Redeploy after editing values.

| Setting | Meaning |
| --- | --- |
| NODE_ENV, DATA_STORE | Use production and supabase for deployment |
| PORT, HOST | Hosting service port and 0.0.0.0 |
| SUPABASE_URL, SUPABASE_ANON_KEY | Project root and public client key |
| SUPABASE_SERVICE_ROLE_KEY, SUPABASE_DB_URL | Server secrets for that same project |
| CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY, CLOUDINARY_API_SECRET | Required for photo upload and cleanup |
| CORS_ORIGINS | Explicit comma-separated HTTPS origins in production |
| FRONTEND_URL | Optional additional trusted web origin. Remove any development value in production |
| REQUIRE_EMAIL_VERIFICATION | Use true or false to match the Supabase sign-up settings |
| TRUST_PROXY_HOPS | Default 0. Configure only for a verified reverse proxy path |

MongoDB settings apply only to historical import tools. For rollout and recovery see [deployment](release-guide.ru.md).

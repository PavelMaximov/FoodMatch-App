# FoodMatch API

Express and TypeScript with Supabase Auth and PostgreSQL. Use Node.js 24. From this directory run `npm ci`, copy `.env.example` to `.env` and fill in the [environment settings](../docs/backend_env_checklist.md). Run `npm run dev` for local work. Check `GET /api/health` after startup.

Run `npm run check:backend` before submitting changes. This builds the app and runs validation, service and HTTP tests, including purchase and translation checks. Live tests require a separate test environment.

The app signs up, confirms email and resets passwords through Supabase Auth. The retired Express registration and email confirmation routes respond with HTTP 410. Local and global sign-out routes require a bearer token. All dish endpoints require authentication. See the [route registry](src/app/routes.ts) and [deployment guide](../docs/release-guide.ru.md).

## Media storage strategy

FoodMatch stores dynamic/content media in Cloudinary and keeps static UI assets bundled with Flutter for offline reliability.

### Backend Cloudinary configuration

Set these backend-only environment variables; never expose `CLOUDINARY_API_SECRET` to Flutter:

- `CLOUDINARY_CLOUD_NAME`
- `CLOUDINARY_API_KEY`
- `CLOUDINARY_API_SECRET`

### Cloudinary folders

- `foodmatch/users/avatars` — authenticated user avatar uploads.
- `foodmatch/dishes/custom` — user-uploaded custom dish photos.
- `foodmatch/dishes/catalog` — manually managed catalog dish images for `dishes.imageUrl`.
- `foodmatch/app/banners` — optional remote app banners.
- `foodmatch/app/promos` — optional remote promotional images.

### Catalog dish images

Existing catalog `imageUrl` values remain valid and do not require migration. New catalog images can be uploaded manually to Cloudinary under `foodmatch/dishes/catalog`, then the returned `secure_url` can be stored in `dishes.imageUrl`. A future admin-only upload endpoint or migration script can automate this when admin roles exist.

### Flutter static assets

Flutter should continue bundling core UI media locally in `assets/icons/`, `assets/logos/`, `assets/media/`, and `assets/images/`, including logos, bottom navigation icons, empty states, default avatar placeholders, default dish placeholders, and decorative SVG/PNG assets. Static UI assets should not be uploaded to Cloudinary.

## Historical MongoDB import

These scripts are for verified legacy exports. The live catalogue is in PostgreSQL. Importing old data over a curated catalogue can overwrite corrected ingredients, translations and timings. Use a disposable target to validate any conversion.

All catalog commands accept `--source`, `--limit`, `--dish-id`, `--slug`, and
`--verbose`; migration additionally accepts `--dry-run` and `--fail-fast`.
Migration and validation accept `--fail-on-stale`. Migration also supports
`--archive-stale`; destructive cleanup requires both `--delete-stale` and
`--confirm-delete-stale`. Stale cleanup is rejected for limited/filtered runs,
and every cleanup query excludes custom, non-public, and user-owned dishes.
Migration uses one PostgreSQL transaction per dish. It upserts the scalar row,
resolves ingredients by the application's normalized key, then deletes and
rebuilds only that dish's children. A failed dish is rolled back and reported;
other dishes continue unless `--fail-fast` is set. No command globally truncates
catalog tables.

Validation performs scoped global counts and per-dish canonical/hash comparisons
for scalars, tags, sections, components, measurements, ingredient links, and
instructions. It writes JSON and Markdown under `reports/` and exits non-zero on
any supported mismatch. The coverage command classifies every observed top-level
Mongo field and records non-catalog migration coverage; unknown fields are
reported as `unsupported_missing_schema` rather than silently discarded.

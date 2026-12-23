# FoodMatch

FoodMatch is a Flutter app for choosing recipes alone or with a partner. The Express API handles the catalogue, sessions, matches and shopping lists. Supabase provides authentication and PostgreSQL. Cloudinary stores uploaded photos.

| Area | Start here |
| --- | --- |
| App | [Flutter setup](food_match/README.md) |
| API | [Backend setup](backend/README.md) |
| Database | [Migrations](supabase/migrations) and [database tests](supabase/tests) |
| Hosting and iOS | [Deployment and TestFlight guide in Russian](docs/release-guide.ru.md) |
| Purchase integration | [Store configuration and remaining work](docs/premium-store-integration.md) |
| Security | [Reporting and data handling](SECURITY.md) |

Use disposable accounts and a development project for tests. The schema migrations do not seed the recipe catalogue. Keep deployment credentials and customer data outside Git.

## Checks

From the repository root, using Node.js 24 and Flutter 3.41.7 with Python 3 available:

```sh
(cd backend && npm ci && npm run check:backend)
(cd food_match && flutter pub get && python3 tool/generate_ui_catalog.py --check && flutter analyze && flutter test)
```

The mobile UI supports English and German. Keep both catalogues in sync when changing visible text. Run the device checks for [account recovery, deletion and invitations](docs/security/account-recovery-invites-qa.md) before shipping.

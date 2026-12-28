# Deployment checklist

- Back up the target database and verify restoration in isolation.
- Review migration history and dry-run the SQL changes before applying them.
- Use matching Auth, PostgreSQL, storage and public API settings. Verify the catalogue separately from the schema.
- Run the checks in the [root README](../README.md) and the [production smoke test](release-guide.ru.md).
- Verify anonymous denials, two-account isolation, invitations, recovery, deletion, catalogues, images and subscription status on test accounts.
- Check privacy and support links, redacted logs, alerts, rate limits and the rollback version.

See [deployment and TestFlight](release-guide.ru.md) for detailed instructions.

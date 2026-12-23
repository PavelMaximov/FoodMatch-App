# Security

Report a security issue privately to the repository owner. Use GitHub's private vulnerability reporting option when available. Include the affected version, platform, impact and a minimal example using test data. Keep passwords, tokens, invitation codes, recovery links and user data out of issues and screenshots.

Maintainers should revoke exposed credentials immediately, identify affected environments and review access logs. Removing a file from the current revision leaves earlier commits intact. Rotate secrets before considering coordinated history cleanup.

Use separate development and production credentials. Review GitHub Actions results, database access and backup restoration before each release. Security reports and raw diagnostics belong in restricted storage.

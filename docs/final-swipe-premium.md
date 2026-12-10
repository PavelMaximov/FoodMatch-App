# Pair Final Swipe access

Pick for us remains a free random choice from current mutual matches. It does not consume rewards or cancel a running Final Swipe. Solo final choice remains unchanged and free in this PR.

Final Swipe access is resolved by the backend EntitlementService pair-feature resolver, not by personal widget flags. Either member's valid Premium covers both within the pair, with no propagation to personal benefits. Start requests recheck under session/pair locks. A funded round has its own durable ledger, votes and result; ordinary Likes/matches/deck are never mutated. Both members finish the snapshot and one repeated mutual like is selected, preserving the existing final-round rules.

Weekly rewarded limit: two verified completions per canonical pair (sorted user IDs hashed), Monday 00:00 UTC reset. Recreating sessions, devices and reinstalling cannot reset it. Invalid, expired or unverified receipts do not count. A successful completion grants one start, atomically consumed with creation of the round; retries are idempotent. Verification and quota updates serialize across sessions for that pair. Unused verified grants expire after seven days; an unverified challenge expires after 15 minutes. A challenge crossing the weekly boundary must be requested again.

Round rights survive subscription expiry and source-session deletion. The ledger retains original participants and session ID with a nullable live FK. Original members can resume from Likes even without that source session. If a partner left, completion requires votes from remaining members of that original session; a replacement partner never inherits it. If the source session no longer exists, original participants can still complete their recorded round. The resume lookup returns only the authenticated user's unfinished round. Archived results remain server-side.

## Ads adapter

No production ad SDK, advertising identifier or consent flow is enabled. Production defaults to unavailable; no synthetic reward is issued there. UI shows Premium and explains ad unavailability; Pick for us works independently.

For explicit staging tests ONLY, backend needs `NODE_ENV=test`, `FINAL_SWIPE_TEST_ADS=1` and `FINAL_SWIPE_TEST_SECRET` at least 32 characters. Client debug build uses `--dart-define=FINAL_SWIPE_TEST_ADS=true`. The test provider simulates a two-second successful playback, then obtains a server HMAC test receipt. It cannot run in release builds or verify on production. Failed/cancelled playback never sends verification. Do not configure production as test.

A real provider can replace RewardedAdService playback/receipt acquisition and RewardVerifier server-side verification without changing screens or quota/round logic. Before enabling it, configure ad units, verified server events bound to challenge/user, consent/privacy flow, production rate limits and data disclosures. Client SDK onReward callbacks alone must not grant access.

## Deployment and checks

This PR stacks on #138 until it is merged. Apply `20261206000100_final_swipe_access.sql` on staging, then deploy backend before client. No production migrations were applied by this patch. Existing pre-gate decisions are not treated as paid ledger rounds; restart through Final Swipe after deployment.

Run backend `npm ci`, `npm run check:backend`, `npm run supabase:rls:check` and `npm run supabase:test:db`. New service scenarios cover either Premium holder, no Premium, rewarded unlock, shared quota, failure, replay/concurrent starts, expiry, member departure, resume, outsider denial and no source mutations. The service test uses a serialized in-memory DB adapter; live pgTAP is a separate check.

Run `flutter test test/features/matches/pair_decision_actions_test.dart test/features/matches/solo_decision_test.dart test/features/ads/rewarded_ad_service_test.dart`, then full Flutter tests. Verify on two devices: purchase/expiry, free random, reward count on both accounts, restart/app relaunch, subscriber leave, slow/failed ad, same-pair new session, language EN/DE and light/dark. Flutter and live DB checks were not available in the patch environment.

# Shared final choice

Likes in the current pair has two pinned actions above the tab navigation. Solo and historical matches are not used. Original matches are never deleted by a decision.

- Choose together snapshots current mutual dish IDs, gives both members the same ordered set, and persists each vote independently. Both must finish before selecting randomly from repeated mutual likes.
- If neither dish is mutually liked, retry the round or use random from original matches.
- Random selects server-side, with a different previous winner when possible. A shared revision and session row lock collapse simultaneous clicks/retries into one decision. Replacing an ongoing round with random requires confirmation.
- One match selects directly; zero matches disables actions. Re-entering Likes resumes a round. A replaced deck or changed membership invalidates it.
- Partner votes are not returned; only your votes and aggregate completion count. The new table is RLS enabled, with no direct anon/authenticated/PUBLIC grants. Existing backend role must own or have access to it.
- Polling while Likes/dialog is visible reconciles shared state every three seconds. No roulette animation in this version. Cards support gestures and Like/Dislike buttons; results link to the normal recipe detail page.

## Deployment and validation

1. Apply `20261204000100_pair_decisions.sql` to staging through normal Supabase migration deployment. No production database changes were performed for this PR.
2. Deploy backend before the Flutter client. Run `npm run check:backend` (now includes `test:pair-decisions`), `npm run supabase:rls:check` and `npm run supabase:test:db` against staging.
3. From food_match: `flutter test test/features/matches/pair_decision_actions_test.dart`, then full `flutter test`.
4. On two accounts/devices: zero/one/many matches; start simultaneously; finish at different times; no repeated mutual likes; repeat random simultaneously; tap repeatedly; close/reopen; reconnect after a failed vote; replace session/deck and log out while a dialog is open. Verify original Likes and history unchanged, German copy, narrow iPhone and enlarged text.
5. SQL pgTAP and Flutter widget tests require a running database / resolved Flutter dependencies and must be run locally; those were not executed in the patch environment.

The service test uses a serialized in-memory DB adapter to cover protocol races, not a live PostgreSQL concurrency benchmark. Production locking follows the existing lockActivePair transaction boundary.

## Modal UI and random reveal

Both Likes actions use the same secondary button theme tokens. Modal surfaces, text, borders, metadata and primary/secondary actions follow the active light/dark theme. Modal cards omit tags, display time and servings in one row and use a thin progress indicator only during the shared round. English and German copy is included.

Replace `food_match/assets/animations/random_pick.json` with your Lottie JSON (same filename; already registered in pubspec). The committed valid empty composition intentionally falls back to a themed spinner. Random requests run during a 1.1-second reveal, then show the shared result; slow requests keep the reveal visible until completion. Reduced-motion mode skips the minimum delay. Reroll uses the same reveal, without opening duplicate result routes. A malformed/unavailable animation falls back to the spinner.

Check narrow layouts, German text scaling, both themes, Close/Back, slow/failed random requests and reroll while both members have the result open. No new database migration is required for this UI revision.

## Solo final choice

Solo Likes reuses the same actions, modal, progress and random reveal, with no partner subtitle. Choose one snapshots the current Likes and stops immediately at the first like; dislikes skip only within that round. All rejected offers retry/random; one dish selects directly; random reroll excludes the last winner when alternatives exist. EN/DE copy included. Original Likes/deck are untouched.

Solo final choice is local/ephemeral: leaving the tab preserves it while mounted; a new account/session or app restart starts fresh. No backend endpoint or migration is needed. Verify zero/one/many Likes, first-like completion, all-rejected retry, random/reroll, language/theme changes and switching between solo/pair sessions. Run `flutter test test/features/matches/solo_decision_test.dart test/features/matches/pair_decision_actions_test.dart`.

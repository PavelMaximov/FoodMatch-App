# Interaction latency

This change is stacked on Final Swipe (#139). Deploy backend before the Flutter client. The previous matches response remains supported; updated clients request versioned snapshots.

## Changes

- Final Swipe accepts visual votes immediately and sends them in order. A transport/server error cancels unsent votes, restores the last acknowledged state and refreshes the server state. Winners and paid access remain server-owned. Closing/reopening or restarting retrieves the persisted round; pending in-memory votes are not advertised as persisted.
- Likes supplies already loaded dishes to the decision dialog. Missing next dishes are prefetched, with single-flight detail requests. Active modal synchronization runs every second. Idle final-choice polling remains at three seconds.
- Background reads cannot overwrite a subsequent start/vote/random response. Starting a round no longer waits for an unrelated old poll. The start endpoint still revalidates the Premium/rewarded entitlement in its transaction.
- Normal active-round reads do not lock the session or round. Reads that could finalize a round after departure re-read under the existing locks. Writes retain lock ordering and replay protection. Repeated quota lock/entitlement calls in one start were removed.
- Overlapping checks of the identical bearer token share one Auth request; results are not cached after completion. Later requests still check Supabase Auth. Existing unchanged profiles are read without an upsert; missing/changed profiles still repair themselves.
- Recipes pages filter/count/sort/page in PostgreSQL. Only the requested page's ingredient data crosses the connection. SQL values are parameters, including searches. Existing supported filtering and EN/DE search fields are preserved; stable ID tie-breakers prevent ambiguous page ordering.
- Versioned matches check session authorization before comparing a revision. An unchanged response skips recipe hydration and transfer. Client snapshots are session/token scoped and bounded; a full refresh at least once per minute catches child-table edits without a dish timestamp change. No persistent authorization cache was added.
- Ordinary swipe validation reads dish identity/visibility without ingredients/steps. A redundant pre-swipe match-list read was removed; creation flags and the post-write count preserve badge/replay semantics.
- Removed the artificial 300ms client throttle. GET retries share one 15-second budget; mutations are not automatically repeated after ambiguous transport failures. Existing token-refresh handling remains. Account boundaries are checked on both successful and failed responses.
- Development request logs include `authMs`, cumulative `dbMs`, and `queries`; SQL values and tokens are never recorded. Production tracing is opt-in via `PERFORMANCE_TRACE=1`. `dbMs` includes pool/lock wait in query calls, but excludes transaction begin/commit; concurrent query durations can overlap. It is not a pure database CPU measure.

## Deployment and verification

1. Apply `20261210000100_interaction_query_indexes.sql` using the regular migration process, after the Final Swipe migration. It only adds supporting indexes, with no row rewrites or RLS changes. Index builds may briefly block writes: use a quiet deployment window for a populated database.
2. In backend, run `npm ci`, `npm run check:backend`, `npm run supabase:rls:check`. Optionally run `npm run test:catalog-pagination:db` against staging: it uses temporary shadow tables and drops them at transaction commit, with no public fixture inserts/deletes.
3. Run Flutter tests:

```sh
flutter test test/features/matches/pair_decision_actions_test.dart test/features/matches/final_vote_queue_test.dart test/data/services/api_service_auth_test.dart test/logic/match_provider_test.dart
```

4. On Android + iPhone, compare the same session: create/join, confirm filters, rapid ordinary swipes, Undo, new matches, Final Swipe, free random, partner departure, app restart. During Final Swipe interrupt networking while votes are pending, restore it, and verify that discarded unsent votes are offered again and the server alone chooses the final result. Test switching accounts during pending requests.
5. Scroll Recipes beyond three pages and check search in EN/DE, cuisine/diet/time filters, empty results and large offsets. Compare API request timing and query counts with the same devices/catalog before and after the patch.

Backend offline checks and standalone Dart queue scenarios passed in the patch environment. Flutter widget/transport tests and the live PostgreSQL pagination test require the user's environment and were not run here. No production migration or live load test was performed. No measured latency reduction is claimed before device verification.

## Remaining boundaries

General pair lifecycle/match synchronization remains polling (typically three seconds), with existing backoff. It was not replaced by a new realtime transport in this patch. Supabase Auth remains a remote dependency for non-overlapping requests. Deck preparation retains its transactional session lock to prevent mixed filter generations. SQL tracing will show whether either still dominates observed latency; removing these protections without an equivalent concurrency/security design is unsafe.

## Paired Undo

`POST /api/swipes/undo` accepts the active couple session UUID, the acknowledged swipe UUID and dish UUID. It locks/rechecks the session, cancels only the caller's latest matching swipe, removes a resulting mutual match, and returns the authoritative badge count. A replay never deletes a newer vote. Partner swipes, deck filters and independent Final Swipe rounds are preserved. The client restores the card immediately, waits for acknowledgment before accepting a new direction, and rolls back its index on failure; stale account/session responses are ignored.

Deploy backend before Flutter for this endpoint. No additional database migration is needed for the Undo fix itself. Backend regression: `npm run test:paired-undo` (included in `check:backend`). Flutter regression: `flutter test test/logic/swipe_provider_test.dart`. Manually check Like → Undo → Dislike and Dislike → Undo → Like in a pair on both phones, including when a mutual match exists, then interrupt the Undo request and retry after reconnection.

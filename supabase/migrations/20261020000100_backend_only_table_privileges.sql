BEGIN;

REVOKE ALL PRIVILEGES ON TABLE
  public.user_subscriptions,
  public.rewarded_feature_grants,
  public.shared_shopping_list_items
FROM PUBLIC, anon, authenticated;

COMMIT;

import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/app_localizations.dart';
import 'l10n/locale_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/links/auth_link_policy.dart';
import 'core/theme/theme_controller.dart';
import 'core/config/supabase_config.dart';
import 'core/config/backend_api_config.dart';
import 'core/constants/api_constants.dart';
import 'core/utils/logger.dart';
import 'core/widgets/app_pending_overlay.dart';
import 'data/local/cache_service.dart';
import 'data/local/user_profile_hive_service.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/couple_repository.dart';
import 'data/repositories/dish_repository.dart';
import 'data/repositories/match_history_repository.dart';
import 'data/repositories/swipe_repository.dart';
import 'data/repositories/upload_repository.dart';
import 'data/services/api_service.dart';
import 'features/auth/logic/auth_provider.dart';
import 'features/auth/logic/password_recovery.dart';
import 'features/couple/logic/couple_provider.dart';
import 'features/dishes/logic/recipe_provider.dart';
import 'features/favorites/logic/favorites_provider.dart';
import 'features/matches/logic/match_provider.dart';
import 'features/premium/data/premium_repository.dart';
import 'features/premium/logic/premium_provider.dart';
import 'features/premium/domain/effective_entitlements.dart';
import 'features/shopping_list/logic/shopping_list_provider.dart';
import 'features/shopping_list/data/shared_shopping_list_repository.dart';
import 'features/swipes/logic/filter_scoring_service.dart';
import 'features/swipes/logic/pre_swipe_provider.dart';
import 'features/swipes/logic/swipe_provider.dart';
import 'shell/logic/match_badge_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    const String configuredApiUrl = String.fromEnvironment('API_BASE_URL');
    if (configuredApiUrl.trim().isEmpty) {
      throw StateError('Missing API_BASE_URL');
    }
    SupabaseConfig.validate();
    BackendApiConfig.normalizeBaseUrl(configuredApiUrl);
  } catch (_) {
    runApp(const _MissingConfigurationApp());
    return;
  }
  final Uri supabaseUri = Uri.parse(SupabaseConfig.url);
  final Uri apiUri = Uri.parse(ApiConstants.baseUrl);
  AppLogger.info('[Config] flutterSupabaseHost=${supabaseUri.host}');
  AppLogger.info(
    '[Config] flutterSupabasePath=${supabaseUri.path.isEmpty ? '/' : supabaseUri.path}',
  );
  AppLogger.info('[Config] apiBaseUrl=${ApiConstants.baseUrl}');
  AppLogger.info(
    '[Config] apiBaseUrlLooksLikeSupabase=${BackendApiConfig.looksLikeSupabase(apiUri)}',
  );
  AppLogger.info(
    '[Config] apiBaseUrlHasApiPath=${BackendApiConfig.hasApiPath(apiUri)}',
  );
  await Supabase.initialize(
    debug: false,
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
    authOptions: const FlutterAuthClientOptions(
      detectSessionInUriPredicate: shouldHandleAuthLink,
    ),
  );
  AppLogger.info('[Auth] Supabase initialized');
  await Hive.initFlutter();
  const FlutterSecureStorage secureStorage = FlutterSecureStorage();
  final SupabaseClient supabase = Supabase.instance.client;
  final ApiService apiService = ApiService(
    secureStorage: secureStorage,
    supabaseClient: supabase,
  );

  final AuthRepository authRepo = AuthRepository(
    apiService,
    supabaseClient: supabase,
  );
  final CoupleRepository coupleRepo = CoupleRepository(apiService);
  final DishRepository dishRepo = DishRepository(apiService);
  final SwipeRepository swipeRepo = SwipeRepository(apiService);
  final MatchHistoryRepository matchHistoryRepo = MatchHistoryRepository(
    apiService,
  );
  final UploadRepository uploadRepo = UploadRepository(apiService);
  final CacheService cacheService = CacheService();
  final UserProfileHiveService userProfileService = UserProfileHiveService();
  await userProfileService.init();
  final ThemeController themeController = ThemeController();
  await themeController.load();
  final localeController = LocaleController();
  await localeController.load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<LocaleController>.value(value: localeController),
        Provider<CoupleRepository>.value(value: coupleRepo),
        Provider<SwipeRepository>.value(value: swipeRepo),
        Provider<MatchHistoryRepository>.value(value: matchHistoryRepo),
        Provider<UploadRepository>.value(value: uploadRepo),
        Provider<ApiService>.value(value: apiService),
        Provider<UserProfileHiveService>.value(value: userProfileService),
        ChangeNotifierProvider<ThemeController>.value(value: themeController),
        ChangeNotifierProvider<MatchBadgeController>(
          create: (_) => MatchBadgeController(),
        ),
        ChangeNotifierProvider<PendingOverlayController>(
          create: (_) => PendingOverlayController(),
        ),
        Provider<FilterScoringService>.value(
          value: const FilterScoringService(),
        ),
        ChangeNotifierProvider<PasswordRecovery>(
          create: (_) => PasswordRecovery(
            SupabaseClient(
              SupabaseConfig.url,
              SupabaseConfig.anonKey,
              authOptions: const AuthClientOptions(
                autoRefreshToken: false,
                pkceAsyncStorage: PasswordRecoveryStorage(secureStorage),
              ),
            ),
          ),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => AuthProvider(
            repository: authRepo,
            apiService: apiService,
            cacheService: cacheService,
          ),
        ),
        ProxyProvider<AuthProvider, DishRepository>(
          lazy: false,
          update: (_, auth, __) {
            dishRepo.handleAuthBoundary(auth.authBoundaryVersion);
            return dishRepo;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, CoupleProvider>(
          create: (_) => CoupleProvider(repository: coupleRepo),
          update:
              (_, AuthProvider authProvider, CoupleProvider? coupleProvider) {
                final CoupleProvider provider =
                    coupleProvider ?? CoupleProvider(repository: coupleRepo);
                provider.handleAuthBoundary(authProvider.authBoundaryVersion);
                provider.setAuthenticatedUser(
                  authProvider.currentUser?.id,
                  isAuthenticated: authProvider.isAuthenticated,
                );
                return provider;
              },
        ),
        ChangeNotifierProxyProvider2<
          AuthProvider,
          CoupleProvider,
          PremiumProvider
        >(
          create: (_) =>
              PremiumProvider(repository: ApiPremiumRepository(apiService)),
          update:
              (
                _,
                AuthProvider auth,
                CoupleProvider couple,
                PremiumProvider? premium,
              ) {
                final provider =
                    premium ??
                    PremiumProvider(
                      repository: ApiPremiumRepository(apiService),
                    );
                provider.setAuthenticatedUser(
                  auth.currentUser?.id,
                  isAuthenticated: auth.isAuthenticated,
                );
                provider.handlePairContext(couple.currentCouple?.id);
                return provider;
              },
        ),
        ChangeNotifierProxyProvider<AuthProvider, PreSwipeProvider>(
          create: (BuildContext context) => PreSwipeProvider(
            dishRepository: dishRepo,
            coupleRepository: coupleRepo,
            profileService: userProfileService,
            scoringService: context.read<FilterScoringService>(),
          ),
          update:
              (
                BuildContext context,
                AuthProvider authProvider,
                PreSwipeProvider? preSwipeProvider,
              ) {
                final PreSwipeProvider provider =
                    preSwipeProvider ??
                    PreSwipeProvider(
                      dishRepository: dishRepo,
                      coupleRepository: coupleRepo,
                      profileService: userProfileService,
                      scoringService: context.read<FilterScoringService>(),
                    );
                provider.handleAuthBoundary(authProvider.authBoundaryVersion);
                if (!authProvider.isAuthenticated) {
                  provider.clearForLogout(notify: false);
                }
                return provider;
              },
        ),
        ChangeNotifierProxyProvider<AuthProvider, SwipeProvider>(
          create: (BuildContext context) => SwipeProvider(
            dishRepository: dishRepo,
            swipeRepository: swipeRepo,
            coupleRepository: coupleRepo,
            cacheService: cacheService,
            userProfileService: userProfileService,
            badgeController: context.read<MatchBadgeController>(),
          ),
          update:
              (
                BuildContext context,
                AuthProvider authProvider,
                SwipeProvider? swipeProvider,
              ) {
                final SwipeProvider provider =
                    swipeProvider ??
                    SwipeProvider(
                      dishRepository: dishRepo,
                      swipeRepository: swipeRepo,
                      coupleRepository: coupleRepo,
                      cacheService: cacheService,
                      userProfileService: userProfileService,
                      badgeController: context.read<MatchBadgeController>(),
                    );
                provider.handleAuthBoundary(authProvider.authBoundaryVersion);
                final String? userId = authProvider.currentUser?.id;
                if (userId != null || !authProvider.isAuthenticated) {
                  provider.setActiveUser(userId);
                }
                return provider;
              },
        ),
        ChangeNotifierProxyProvider<AuthProvider, FavoritesProvider>(
          create: (_) => FavoritesProvider(repository: dishRepo),
          update:
              (
                _,
                AuthProvider authProvider,
                FavoritesProvider? favoritesProvider,
              ) {
                final FavoritesProvider provider =
                    favoritesProvider ??
                    FavoritesProvider(repository: dishRepo);
                provider.setActiveUser(authProvider.currentUser?.id);
                return provider;
              },
        ),
        ChangeNotifierProxyProvider2<
          AuthProvider,
          CoupleProvider,
          MatchProvider
        >(
          create: (BuildContext context) => MatchProvider(
            swipeRepository: swipeRepo,
            cacheService: cacheService,
            badgeController: context.read<MatchBadgeController>(),
          ),
          update:
              (
                BuildContext context,
                AuthProvider authProvider,
                CoupleProvider coupleProvider,
                MatchProvider? matchProvider,
              ) {
                final MatchProvider provider =
                    matchProvider ??
                    MatchProvider(
                      swipeRepository: swipeRepo,
                      cacheService: cacheService,
                      badgeController: context.read<MatchBadgeController>(),
                    );
                provider.handleAuthBoundary(authProvider.authBoundaryVersion);
                final String? userId = authProvider.currentUser?.id;
                if (userId != null || !authProvider.isAuthenticated) {
                  provider.setActiveUser(userId);
                }
                if (!authProvider.isAuthenticated) {
                  context.read<MatchBadgeController>().resetForUserChange(
                    reason: 'logout',
                  );
                  provider.clearForLogout(notify: false);
                  return provider;
                }
                provider.setActiveCouple(
                  coupleProvider.currentCouple?.id,
                  sessionStateVersion: coupleProvider.sessionStateVersion,
                );
                return provider;
              },
        ),
        ChangeNotifierProxyProvider<AuthProvider, RecipeProvider>(
          create: (_) => RecipeProvider(repository: dishRepo),
          update: (_, auth, previous) {
            final provider = previous ?? RecipeProvider(repository: dishRepo);
            provider.handleAuthBoundary(auth.authBoundaryVersion);
            return provider;
          },
        ),
        ChangeNotifierProxyProvider3<
          AuthProvider,
          CoupleProvider,
          PremiumProvider,
          ShoppingListProvider
        >(
          create: (_) => ShoppingListProvider(
            sharedRepository: SharedShoppingListRepository(apiService),
          ),
          update: (_, auth, couple, premium, previous) {
            final provider =
                previous ??
                ShoppingListProvider(
                  sharedRepository: SharedShoppingListRepository(apiService),
                );
            provider.setActiveUser(
              auth.currentUser?.id,
              authBoundaryVersion: auth.authBoundaryVersion,
            );
            final shared =
                auth.isAuthenticated &&
                    premium.canUse(PremiumFeature.sharedShoppingList)
                ? couple.currentCouple?.id
                : null;
            provider.setSharedSession(shared);
            if (shared == null && premium.canUse(PremiumFeature.shoppingList)) {
              provider.load();
            }
            return provider;
          },
        ),
      ],
      child: const FoodMatchApp(),
    ),
  );
}

class _MissingConfigurationApp extends StatelessWidget {
  const _MissingConfigurationApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
    supportedLocales: LocaleController.supportedLocales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    context.tr('Missing app configuration'),
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 16),
                  Text(
                    context.tr(
                      'Run the app with SUPABASE_URL, SUPABASE_ANON_KEY and API_BASE_URL.',
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16),
                  SelectableText(
                    'flutter run --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon-key> --dart-define=API_BASE_URL=http://<backend-host>:4000',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:food_match/core/theme/app_dimensions.dart';
import 'package:food_match/l10n/app_localizations.dart';
import 'package:food_match/l10n/locale_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;
import 'package:food_match/core/theme/app_theme.dart';
import 'package:food_match/core/widgets/app_pending_overlay.dart';
import 'package:food_match/data/local/user_profile_hive_service.dart';
import 'package:food_match/data/models/couple_filter_state.dart';
import 'package:food_match/data/models/dish.dart';
import 'package:food_match/data/models/user.dart';
import 'package:food_match/data/models/user_profile.dart';
import 'package:food_match/data/repositories/auth_repository.dart';
import 'package:food_match/data/repositories/couple_repository.dart';
import 'package:food_match/data/repositories/dish_repository.dart';
import 'package:food_match/data/repositories/swipe_repository.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/auth/logic/auth_provider.dart';
import 'package:food_match/features/couple/logic/couple_provider.dart';
import 'package:food_match/features/matches/logic/match_provider.dart';
import 'package:food_match/features/swipes/logic/filter_scoring_service.dart';
import 'package:food_match/features/swipes/logic/pre_swipe_provider.dart';
import 'package:food_match/features/swipes/logic/swipe_provider.dart';
import 'package:food_match/features/swipes/presentation/screens/pre_swipe_filter_screen.dart';
import '../../helpers/dish_test_data.dart';
import '../../helpers/premium_test_fonts.dart';

class _PresetRepository extends SwipeRepository {
  _PresetRepository() : super(ApiService());
  Map<String, Object?>? saved;
  Map<String, Object?>? previous;
  @override
  Future<dynamic> getLastFilterPreset(String mode) async => {
    'preset': previous,
  };
  @override
  Future<dynamic> saveLastFilterPreset({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required String mode,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> diet,
    required List<String> exclusions,
    required int matchedLastTime,
  }) async {
    saved = {
      'mode': mode,
      'registers': dishRegisters,
      'custom': includeCustomDishesFirst,
      'cuisines': cuisines,
      'diet': diet,
      'blocked': exclusions,
    };
  }
}

class _Couple extends CoupleProvider {
  _Couple() : super(repository: CoupleRepository(ApiService()));
  @override
  void startFilterStatePolling({String reason = 'screen_request'}) {}
  @override
  void stopFilterStatePolling({String? reason}) {}
  @override
  Future<CoupleFilterState?> refreshFilterState({
    String reason = 'manual',
  }) async => null;
}

class _PreSwipe extends PreSwipeProvider {
  _PreSwipe()
    : super(
        dishRepository: DishRepository(ApiService()),
        coupleRepository: CoupleRepository(ApiService()),
        profileService: UserProfileHiveService(),
        scoringService: const FilterScoringService(),
      );
  Map<String, Object?>? submitted;
  @override
  Future<UserProfile> loadProfile(String userId) async =>
      UserProfile.empty().copyWith(preSwipeFilterIntroSeenAt: DateTime(2026));
  @override
  Future<List<Dish>> loadDishes() async => [
    buildTestDish(cuisine: 'Italian'),
    buildTestDish(id: 'custom', isCustom: true, cuisine: 'Italian'),
  ];
  @override
  Future<List<String>> loadCuisineOptions() async => ['Any', 'Italian'];
  @override
  Future<void> saveAndConfirmChoices({
    required String userId,
    required CoupleProvider coupleProvider,
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const [],
    List<String> effort = const [],
    List<String> ingredients = const [],
    List<String> season = const [],
    bool Function()? isCurrent,
  }) async {
    submitted = {
      'registers': dishRegisters,
      'custom': includeCustomDishesFirst,
      'cuisines': cuisines,
      'diet': diet,
      'blocked': blocked,
      'maxCookTime': maxCookTime,
      'calories': calories,
      'effort': effort,
      'ingredients': ingredients,
      'season': season,
    };
  }
}

class _Swipe extends SwipeProvider {
  _Swipe(_PresetRepository repo)
    : super(
        dishRepository: DishRepository(ApiService()),
        swipeRepository: repo,
        coupleRepository: CoupleRepository(ApiService()),
        userProfileService: UserProfileHiveService(),
      );
  Map<String, Object?>? submitted;
  @override
  Future<bool> createSoloSession({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const [],
    List<String> effort = const [],
    List<String> ingredients = const [],
    List<String> season = const [],
  }) async {
    submitted = {
      'registers': dishRegisters,
      'custom': includeCustomDishesFirst,
      'cuisines': cuisines,
      'diet': diet,
      'blocked': blocked,
      'maxCookTime': maxCookTime,
      'calories': calories,
      'effort': effort,
      'ingredients': ingredients,
      'season': season,
    };
    activeSoloSessionId = 'test-session';
    return true;
  }
}

void main() {
  setUpAll(loadPremiumTestFonts);
  for (final locale in LocaleController.supportedLocales) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final size in [const Size(320, 568), const Size(393, 852)]) {
        testWidgets(
          'compact filter controls ${locale.languageCode} ${theme.name} $size',
          (tester) async {
            await _mountCompactFilters(
              tester,
              locale: locale,
              theme: theme,
              size: size,
            );
            final copy = AppLocalizations(locale);
            final action = find.byKey(const ValueKey('filter-continue'));
            final footer = find.byKey(const ValueKey('filter-actions'));
            expect(action.hitTestable(), findsOneWidget);
            expect(
              find.byKey(const ValueKey('filter-step-progress')),
              findsOneWidget,
            );
            expect(find.byType(LinearProgressIndicator), findsNothing);
            expect(tester.getSize(footer).height, lessThan(90));
            expect(
              find.byType(FutureBuilder<bool>),
              findsWidgets,
              reason: 'meal options retain icons',
            );
            await tester.tap(find.text(copy.text('Daily meal')));
            await tester.pumpAndSettle();
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.text(copy.text('Cuisine')), findsOneWidget);
            expect(find.byType(SvgPicture), findsNothing);
            expect(
              find.byType(FutureBuilder<bool>),
              findsNothing,
              reason: 'cuisine options must not load any decorative icons',
            );
            expect(find.byIcon(Icons.restaurant_menu), findsNothing);
            expect(
              find.byIcon(Icons.check),
              findsOneWidget,
              reason: 'Any remains selected',
            );
            expect(
              find.textContaining(
                RegExp(
                  locale.languageCode == 'de'
                      ? r'· \d+ Gericht'
                      : r'· \d+ dish',
                ),
              ),
              findsOneWidget,
            );
            final bounds = tester.getRect(footer);
            await tester.drag(
              find.byKey(const ValueKey('filter-content-2')),
              const Offset(0, -100),
            );
            await tester.pumpAndSettle();
            expect(tester.getRect(footer), bounds);
            final italian = find.text(copy.text('Italian'));
            await tester.ensureVisible(italian);
            await tester.tap(italian);
            await tester.pumpAndSettle();
            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(find.text(copy.text('Exclusions')), findsOneWidget);
            expect(
              find.byType(FutureBuilder<bool>),
              findsWidgets,
              reason: 'exclusion options retain icons',
            );
            expect(action.hitTestable(), findsOneWidget);
            expect(find.text(copy.text('Confirm')), findsOneWidget);
            await tester.tap(find.text(copy.text('Back')));
            await tester.pumpAndSettle();
            expect(find.text(copy.text('Cuisine')), findsOneWidget);
            expect(
              find.byIcon(Icons.check),
              findsOneWidget,
              reason: 'chosen cuisine survives Back',
            );
            expect(tester.takeException(), isNull);
            await tester.tap(find.byTooltip(copy.text('Close filters')));
            await tester.pumpAndSettle();
            expect(find.byType(PreSwipeFilterScreen), findsNothing);
            await tester.pumpWidget(const SizedBox());
          },
        );
      }
    }
  }
  testWidgets('large German filter text leaves the actions accessible', (
    tester,
  ) async {
    await _mountCompactFilters(
      tester,
      locale: const Locale('de'),
      theme: ThemeMode.dark,
      size: const Size(320, 568),
      scale: 2,
    );
    expect(
      find.byKey(const ValueKey('filter-continue')).hitTestable(),
      findsOneWidget,
    );
    await tester.drag(
      find.byKey(const ValueKey('filter-content-1')),
      const Offset(0, -250),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('filter-continue')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final mode in ['solo', 'paired']) {
    for (final scenario in ['basic', 'custom', 'previous']) {
      testWidgets(
        '$mode $scenario keeps basic filters and omits advanced values',
        (tester) async {
          tester.view.physicalSize = const Size(430, 932);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final repo = _PresetRepository();
          if (scenario == 'previous') {
            repo.previous = {
              'dishRegisters': ['everyday_staple'],
              'cuisines': ['Italian'],
              'diet': ['Vegetarian'],
              'exclusions': ['no_nuts'],
              'usedAt': DateTime(2026).toIso8601String(),
            };
          }
          final pre = _PreSwipe();
          final swipe = _Swipe(repo);
          final couple = _Couple();
          final client = supabase.SupabaseClient(
            'https://example.invalid',
            'test-key',
            authOptions: const supabase.AuthClientOptions(
              autoRefreshToken: false,
            ),
          );
          final auth =
              AuthProvider(
                  repository: AuthRepository(
                    ApiService(),
                    supabaseClient: client,
                  ),
                  apiService: ApiService(),
                )
                ..currentUser = const User(
                  id: 'test-user',
                  email: 'test@example.invalid',
                  displayName: 'Test',
                );
          final matches = MatchProvider(swipeRepository: repo);
          addTearDown(() {
            auth.dispose();
            pre.dispose();
            swipe.dispose();
            couple.dispose();
            matches.dispose();
            client.dispose();
          });
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(
                  create: (_) => PendingOverlayController(),
                ),
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider<CoupleProvider>.value(value: couple),
                ChangeNotifierProvider<PreSwipeProvider>.value(value: pre),
                ChangeNotifierProvider<SwipeProvider>.value(value: swipe),
                ChangeNotifierProvider<MatchProvider>.value(value: matches),
                Provider<SwipeRepository>.value(value: repo),
              ],
              child: MaterialApp(
                theme: AppTheme.light,
                home: Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PreSwipeFilterScreen(mode: mode),
                        ),
                      ),
                      child: const Text('Open filters'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open filters'));
          await tester.pumpAndSettle();
          if (scenario == 'previous') {
            await tester.tap(find.text('Yes, same vibe'));
            await tester.pump(const Duration(milliseconds: 500));
          } else {
            expect(find.text('Daily meal'), findsOneWidget);
            expect(find.text('Your custom dishes'), findsOneWidget);
            await tester.tap(
              find.text(
                scenario == 'custom' ? 'Your custom dishes' : 'Daily meal',
              ),
            );
            await tester.pump();
            await tester.tap(find.text('Continue'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Italian'));
            await tester.pump();
            await tester.tap(find.text('Continue'));
            await tester.pumpAndSettle();
            for (final label in [
              'Advanced filters',
              'Premium',
              'Cook time',
              'Calories',
              'Effort',
              'Ingredients',
              'Season',
            ]) {
              expect(find.text(label), findsNothing);
            }
            expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
            expect(find.text('Vegetarian'), findsOneWidget);
            expect(find.text('Vegan'), findsOneWidget);
            await tester.tap(find.text('Vegetarian'));
            await tester.pump();
            await tester.ensureVisible(find.text('No nuts'));
            await tester.tap(find.text('No nuts'));
            await tester.pump();
            await tester.tap(find.text('Confirm'));
            await tester.pump(const Duration(milliseconds: 500));
          }
          final submitted = mode == 'solo' ? swipe.submitted : pre.submitted;
          expect(submitted, isNotNull);
          expect(
            submitted!['registers'],
            scenario == 'custom' ? <String>[] : ['everyday_staple'],
          );
          expect(submitted['custom'], scenario == 'custom');
          expect(submitted['cuisines'], ['Italian']);
          expect(submitted['diet'], ['Vegetarian']);
          expect(submitted['blocked'], ['no_nuts']);
          expect(submitted['maxCookTime'], isNull);
          for (final field in ['calories', 'effort', 'ingredients', 'season']) {
            expect(submitted[field], isEmpty);
          }
          expect(repo.saved!['mode'], mode);
          expect(repo.saved!['diet'], ['Vegetarian']);
          if (mode == 'solo') {
            await tester.pumpAndSettle();
            expect(find.byType(PreSwipeFilterScreen), findsNothing);
          }
          await tester.pumpWidget(const SizedBox());
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

class _LayoutPreSwipe extends _PreSwipe {
  @override
  Future<List<String>> loadCuisineOptions() async => [
    'Any',
    'Italian',
    'Central Asian',
    'Eastern European',
    'German',
  ];
}

Future<void> _mountCompactFilters(
  WidgetTester tester, {
  required Locale locale,
  required ThemeMode theme,
  required Size size,
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = _PresetRepository();
  final pre = _LayoutPreSwipe();
  final swipe = _Swipe(repo);
  final couple = _Couple();
  final client = supabase.SupabaseClient(
    'https://example.invalid',
    'test-key',
    authOptions: const supabase.AuthClientOptions(autoRefreshToken: false),
  );
  final auth =
      AuthProvider(
          repository: AuthRepository(ApiService(), supabaseClient: client),
          apiService: ApiService(),
        )
        ..currentUser = const User(
          id: 'test-user',
          email: 'test@example.invalid',
          displayName: 'Test',
        );
  final matches = MatchProvider(swipeRepository: repo);
  addTearDown(() {
    auth.dispose();
    pre.dispose();
    swipe.dispose();
    couple.dispose();
    matches.dispose();
    client.dispose();
  });
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => PendingOverlayController()),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<CoupleProvider>.value(value: couple),
        ChangeNotifierProvider<PreSwipeProvider>.value(value: pre),
        ChangeNotifierProvider<SwipeProvider>.value(value: swipe),
        ChangeNotifierProvider<MatchProvider>.value(value: matches),
        Provider<SwipeRepository>.value(value: repo),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: LocaleController.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PreSwipeFilterScreen(mode: 'solo'),
                ),
              ),
              child: const Text('Open filters'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open filters'));
  await tester.pumpAndSettle();
}

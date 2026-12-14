import 'dart:async';
import 'package:food_match/data/models/dish.dart';
import 'package:food_match/data/repositories/dish_repository.dart';
import 'package:food_match/core/theme/app_theme.dart';
import '../../helpers/premium_test_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/matches/presentation/widgets/pair_decision_actions.dart';

class _Api extends ApiService {
  final requests = <Map<String, dynamic>>[];
  Map<String, dynamic>? decision;
  bool premium = true;
  Completer<void>? refreshGate;
  @override
  Future<dynamic> get(String endpoint) async {
    await refreshGate?.future;
    return {
      'decision': decision,
      'access': {
        'allowed': premium,
        'premium': premium,
        'rewardedRemaining': 2,
      },
    };
  }

  @override
  Future<dynamic> post(String endpoint, Map<String, dynamic> body) async {
    requests.add(body);
    decision = {
      'id': 'round',
      'revision': 1,
      'dishIds': ['dish'],
      'myVotes': {'dish': true},
      'status': body['action'] == 'random' ? 'selected' : 'voting',
      'winnerId': body['action'] == 'random' ? 'dish' : null,
    };
    return {
      'decision': decision,
      'access': {
        'allowed': premium,
        'premium': premium,
        'rewardedRemaining': 2,
      },
    };
  }
}

class _Dishes extends DishRepository {
  _Dishes(ApiService api) : super(api);
  @override
  Future<Dish> getDishById(String id) async => Dish.fromJson({
    'id': id,
    'name': 'Test recipe',
    'imageUrl': '',
    'servings': '2',
    'total_time_minutes': 30,
  });
}

void main() {
  setUpAll(loadPremiumTestFonts);
  testWidgets('pair advances seeded cards while vote requests remain pending', (
    tester,
  ) async {
    final api = _SlowVotingApi();
    final dishes = ['a', 'b', 'c']
        .map(
          (id) => Dish.fromJson({
            'id': id,
            'name': 'Dish $id',
            'imageUrl': '',
            'servings': '2',
          }),
        )
        .toList();
    await tester.pumpWidget(
      Provider<ApiService>.value(
        value: api,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: PairDecisionActions(
              sessionId: 'session',
              hasMatches: true,
              partnerName: 'Alex',
              initialDishes: dishes,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Final Swipe'));
    await tester.pumpAndSettle();
    expect(find.text('Dish a'), findsOneWidget);
    await tester.ensureVisible(find.text('Like'));
    await tester.tap(find.text('Like'));
    await tester.pumpAndSettle();
    expect(find.text('Dish b'), findsOneWidget);
    await tester.ensureVisible(find.text('Dislike'));
    await tester.tap(find.text('Dislike'));
    await tester.pumpAndSettle();
    expect(find.text('Dish c'), findsOneWidget);
    expect(api.votesSent, ['a']);
    api.voteGate.complete();
    await tester.pumpAndSettle();
    expect(api.votesSent, ['a', 'b']);
    expect(find.text('Dish c'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('free pair sees upgrade choices while random stays free', (
    tester,
  ) async {
    final api = _Api()..premium = false;
    await tester.pumpWidget(
      Provider<ApiService>.value(
        value: api,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: PairDecisionActions(
              sessionId: 'session',
              hasMatches: true,
              partnerName: 'Alex',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Final Swipe'));
    await tester.pumpAndSettle();
    expect(find.text('Start Premium'), findsOneWidget);
    expect(find.text('Watch an ad to try'), findsOneWidget);
    expect(api.requests, isEmpty);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Pick for us'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'solo chooses first liked dish using existing modal without API',
    (tester) async {
      final dishes = [
        Dish.fromJson({
          'id': 'a',
          'name': 'First dish',
          'imageUrl': '',
          'servings': '2',
        }),
        Dish.fromJson({
          'id': 'b',
          'name': 'Second dish',
          'imageUrl': '',
          'servings': '2',
        }),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: PairDecisionActions(
              sessionId: 'solo',
              hasMatches: true,
              partnerName: '',
              soloDishes: dishes,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Choose one'));
      await tester.pumpAndSettle();
      expect(find.text('First dish'), findsOneWidget);
      expect(find.text('with Alex'), findsNothing);
      await tester.tap(find.text('Dislike'));
      await tester.pumpAndSettle();
      expect(find.text('Second dish'), findsOneWidget);
      await tester.tap(find.text('Like'));
      await tester.pumpAndSettle();
      expect(find.text('Your choice'), findsOneWidget);
      expect(find.text('Open recipe'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(dishes, hasLength(2));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'background polling never delays a tap or overwrites its result',
    (tester) async {
      final api = _Api();
      await tester.pumpWidget(
        Provider<ApiService>.value(
          value: api,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: PairDecisionActions(
                sessionId: 'session',
                hasMatches: true,
                partnerName: 'Alex',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      api.refreshGate = Completer<void>();
      await tester.pump(const Duration(seconds: 3));
      for (final button in tester.widgetList<OutlinedButton>(
        find.byType(OutlinedButton),
      )) {
        expect(button.onPressed, isNotNull);
      }
      await tester.tap(find.text('Final Swipe'));
      await tester.pump();
      expect(api.requests, hasLength(1));
      api.refreshGate!.complete();
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(1));
      expect(
        find.text('Your choices are saved. Waiting for your partner.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('random reveal precedes result and cannot be tapped twice', (
    tester,
  ) async {
    final api = _Api();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiService>.value(value: api),
          Provider<DishRepository>(create: (_) => _Dishes(api)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.light,
          home: const Scaffold(
            body: PairDecisionActions(
              sessionId: 'session',
              hasMatches: true,
              partnerName: 'Alex',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick for us'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Choosing your dish…'), findsOneWidget);
    expect(find.text('Your shared choice'), findsNothing);
    expect(api.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(find.text('Choosing your dish…'), findsNothing);
    expect(find.text('Your shared choice'), findsOneWidget);
    expect(find.text('Test recipe'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'empty matches disable actions; a started round waits for partner',
    (tester) async {
      final api = _Api();
      Widget app(bool matches) => Provider<ApiService>.value(
        value: api,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: PairDecisionActions(
              sessionId: 'session',
              hasMatches: matches,
              partnerName: 'Alex',
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<OutlinedButton>(find.byType(OutlinedButton).first)
            .onPressed,
        isNull,
      );
      final buttons = tester
          .widgetList<OutlinedButton>(find.byType(OutlinedButton))
          .toList();
      expect(
        buttons[0].style!.side!.resolve({}),
        buttons[1].style!.side!.resolve({}),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Final Swipe'));
      await tester.pumpAndSettle();
      expect(api.requests.single['sessionId'], 'session');
      expect(api.requests.single['action'], 'start');
      expect(find.text('with Alex'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .minHeight,
        4,
      );
      expect(
        find.text('Your choices are saved. Waiting for your partner.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Resume'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

class _SlowVotingApi extends ApiService {
  Map<String, dynamic>? decision;
  final voteGate = Completer<void>();
  final votesSent = <String>[];
  @override
  Future<dynamic> get(String endpoint) async => {
    'decision': decision,
    'access': {'allowed': true, 'premium': true},
  };
  @override
  Future<dynamic> post(String endpoint, Map<String, dynamic> body) async {
    if (body['action'] == 'start') {
      decision = {
        'id': 'slow-round',
        'revision': 1,
        'dishIds': ['a', 'b', 'c'],
        'myVotes': <String, bool>{},
        'status': 'voting',
        'winnerId': null,
      };
    } else {
      votesSent.add(body['dishId'] as String);
      await voteGate.future;
      decision = {
        ...decision!,
        'myVotes': {
          ...decision!['myVotes'] as Map,
          body['dishId'] as String: body['like'] as bool,
        },
      };
    }
    return {'decision': decision};
  }
}

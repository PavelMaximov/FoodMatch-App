import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/matches/presentation/widgets/pair_decision_actions.dart';

class _Api extends ApiService {
  final requests = <Map<String, dynamic>>[];
  @override
  Future<dynamic> get(String endpoint) async => {'decision': null};
  @override
  Future<dynamic> post(String endpoint, Map<String, dynamic> body) async {
    requests.add(body);
    return {
      'decision': {
        'id': 'round',
        'revision': 1,
        'dishIds': ['dish'],
        'myVotes': {'dish': true},
        'status': body['action'] == 'random' ? 'selected' : 'voting',
        'winnerId': body['action'] == 'random' ? 'dish' : null,
      },
    };
  }
}

void main() {
  testWidgets('random reveal precedes result and cannot be tapped twice', (
    tester,
  ) async {
    final api = _Api();
    await tester.pumpWidget(
      Provider<ApiService>.value(
        value: api,
        child: const MaterialApp(
          home: Scaffold(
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
    await tester.tap(find.text('Random'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Choosing your dish…'), findsOneWidget);
    expect(find.text('Your shared choice'), findsNothing);
    expect(api.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(find.text('Choosing your dish…'), findsNothing);
    expect(find.text('Your shared choice'), findsOneWidget);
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
        tester.widget<FilledButton>(find.byType(FilledButton).first).onPressed,
        isNull,
      );
      final buttons = tester
          .widgetList<FilledButton>(find.byType(FilledButton))
          .toList();
      expect(
        buttons[0].style!.backgroundColor!.resolve({}),
        buttons[1].style!.backgroundColor!.resolve({}),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Together'));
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
      expect(find.text('Continue choosing'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

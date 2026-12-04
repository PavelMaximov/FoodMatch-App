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
        'status': 'voting',
        'winnerId': null,
      },
    };
  }
}

void main() {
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
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull,
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose together'));
      await tester.pumpAndSettle();
      expect(api.requests.single['sessionId'], 'session');
      expect(api.requests.single['action'], 'start');
      expect(
        find.text('Your choices are saved. Waiting for your partner.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Continue choosing'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

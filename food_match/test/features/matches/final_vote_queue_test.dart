import 'package:flutter_test/flutter_test.dart';
import 'final_vote_queue_scenarios.dart' as scenarios;

void main() {
  test(
    'optimistic final votes remain ordered and recover after errors',
    scenarios.main,
  );
}

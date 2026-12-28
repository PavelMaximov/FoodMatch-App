import 'dart:io';
import 'dart:math';
import 'package:food_match/features/matches/domain/solo_decision.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

void main() {
  final source = ['a', 'b', 'c'];
  final choice = SoloDecision(random: Random(4));
  choice.start(source);
  choice.vote('c', true);
  check(choice.state!['winnerId'] == null, 'cannot vote out of order');
  choice.vote('a', false);
  choice.vote('b', true);
  check(choice.state!['winnerId'] == 'b', 'first like selects immediately');
  choice.vote('c', true);
  check(choice.state!['winnerId'] == 'b', 'completed choice is immutable');
  check(source.join() == 'abc', 'original likes are unchanged');
  choice.start(source);
  for (final id in source) {
    choice.vote(id, false);
  }
  check(choice.state!['status'] == 'no_consensus', 'all rejected offers retry');
  choice.start(source, random: true);
  final first = choice.state!['winnerId'];
  choice.start(source, random: true);
  check(choice.state!['winnerId'] != first, 'reroll excludes previous winner');
  choice.start(['only']);
  check(choice.state!['winnerId'] == 'only', 'single dish selects directly');
  choice.start([]);
  check(choice.state == null, 'empty selection has no winner');
  stdout.writeln(
    'PASS solo choice: first like, order, rejection, retry, random, zero/single and original Likes preserved',
  );
}

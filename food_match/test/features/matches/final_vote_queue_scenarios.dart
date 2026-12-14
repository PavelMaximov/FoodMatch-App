import 'dart:async';
import '../../../lib/features/matches/domain/final_vote_queue.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<void> main() async {
  final queue = FinalVoteQueue();
  final gate = Completer<void>();
  final sent = <String>[];
  var failures = 0;
  bool accept(String id, Future<void> Function() send) => queue.enqueue(
    dishId: id,
    like: true,
    send: send,
    onChanged: () {},
    onFailure: () => failures++,
  );
  accept('a', () async {
    sent.add('a');
    await gate.future;
  });
  accept('b', () async {
    sent.add('b');
  });
  check(
    queue.pending.length == 2,
    'both cards advance before the network response',
  );
  check(
    !accept('a', () async => throw StateError('duplicate')),
    'duplicates rejected',
  );
  await Future<void>.delayed(Duration.zero);
  check(sent.join() == 'a', 'writes are serialized');
  gate.complete();
  await queue.settled;
  check(sent.join() == 'ab' && !queue.hasPending, 'ordered persistence drains');
  final failure = Completer<void>();
  accept('c', () async {
    await failure.future;
    throw StateError('network');
  });
  accept('d', () async {
    sent.add('d');
  });
  failure.complete();
  await queue.settled;
  check(
    failures == 1 && !queue.hasPending && !sent.contains('d'),
    'failure cancels unsent votes',
  );
  accept('retry', () async {
    sent.add('retry');
  });
  await queue.settled;
  check(sent.last == 'retry', 'queue recovers after failure');
  final disposed = Completer<void>();
  accept('e', () async {
    await disposed.future;
  });
  accept('f', () async {
    sent.add('f');
  });
  queue.invalidate();
  disposed.complete();
  await queue.settled;
  check(
    !queue.hasPending && !sent.contains('f'),
    'scope changes cancel unsent votes',
  );
  print(
    'PASS immediate visual votes, ordering, duplicates, failure recovery and scope invalidation',
  );
}

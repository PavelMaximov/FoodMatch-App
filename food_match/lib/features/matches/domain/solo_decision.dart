import 'dart:math';

/// Ephemeral final choice; never writes to the original Likes or swipe deck.
class SoloDecision {
  SoloDecision({Random? random}) : _random = random ?? Random.secure();
  final Random _random;
  int _revision = 0;
  Map<String, dynamic>? state;

  void start(List<String> dishes, {bool random = false}) {
    final ids = dishes.toSet().toList();
    final previous = state?['winnerId'];
    if (ids.isEmpty) {
      state = null;
      return;
    }
    final selected = random || ids.length == 1;
    final candidates = ids.length > 1
        ? ids.where((id) => id != previous).toList()
        : ids;
    state = {
      'id': 'solo-${++_revision}',
      'dishIds': ids,
      'myVotes': <String, bool>{},
      'status': selected ? 'selected' : 'voting',
      'winnerId': selected
          ? candidates[_random.nextInt(candidates.length)]
          : null,
      'randomPick': random,
    };
  }

  void vote(String id, bool like) {
    final current = state;
    if (current == null || current['status'] != 'voting') return;
    final ids = (current['dishIds'] as List<String>);
    final votes = current['myVotes'] as Map<String, bool>;
    final pending = ids.where((id) => !votes.containsKey(id));
    if (pending.isEmpty || pending.first != id) return;
    votes[id] = like;
    if (like) {
      current['status'] = 'selected';
      current['winnerId'] = id;
    } else if (votes.length == ids.length) {
      current['status'] = 'no_consensus';
    }
  }
}

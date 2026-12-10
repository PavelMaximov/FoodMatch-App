import 'dart:async';

/// Visual votes are immediate; persistence stays ordered and authoritative.
/// A failed write cancels unsent votes so the next refresh can reconcile safely.
class FinalVoteQueue {
  final Map<String, bool> _pending = {};
  Map<String, bool> get pending => Map.unmodifiable(_pending);
  bool get hasPending => _pending.isNotEmpty;
  int _generation = 0;
  int get generation => _generation;
  Future<void> _tail = Future.value();
  Future<void> get settled => _tail;

  bool enqueue({
    required String dishId,
    required bool like,
    required Future<void> Function() send,
    required void Function() onChanged,
    required void Function() onFailure,
  }) {
    if (_pending.containsKey(dishId)) return false;
    final generation = _generation;
    _pending[dishId] = like;
    onChanged();
    _tail = _tail.then((_) async {
      if (generation != _generation) return;
      try {
        await send();
        if (generation != _generation) return;
        _pending.remove(dishId);
      } catch (_) {
        if (generation != _generation) return;
        invalidate();
        onFailure();
      } finally {
        if (generation == _generation) onChanged();
      }
    });
    return true;
  }

  void invalidate() {
    _generation++;
    _pending.clear();
  }
}

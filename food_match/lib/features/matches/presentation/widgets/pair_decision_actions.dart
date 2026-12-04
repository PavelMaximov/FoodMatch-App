import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../../data/models/dish.dart';
import '../../../../data/repositories/dish_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/dish_compact_card.dart';

/// The server owns the round, votes and shared winner. Only one request per
/// client is in flight; a failed vote leaves the same card available for retry.
class PairDecisionActions extends StatefulWidget {
  const PairDecisionActions({
    super.key,
    required this.sessionId,
    required this.hasMatches,
  });
  final String sessionId;
  final bool hasMatches;
  @override
  State<PairDecisionActions> createState() => _PairDecisionActionsState();
}

class _PairDecisionActionsState extends State<PairDecisionActions> {
  Timer? _timer;
  Map<String, dynamic>? _decision;
  bool _busy = false, _ready = false, _dialogOpen = false;
  String? _error, _shownWinner;
  final Map<String, Dish> _dishes = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && TickerMode.of(context)) _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || !mounted) return;
    await _request();
  }

  Future<void> _request([String? action, String? dishId, bool? like]) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = context.read<ApiService>();
      final data = action == null
          ? await api.get('/api/couples/decision?sessionId=${widget.sessionId}')
          : await api.post('/api/couples/decision', {
              'sessionId': widget.sessionId,
              'action': action,
              'roundId': _decision?['id'],
              'revision': _decision?['revision'] ?? 0,
              if (dishId != null) 'dishId': dishId,
              if (like != null) 'like': like,
            });
      if (!mounted) return;
      setState(() {
        _decision = (data as Map)['decision'] == null
            ? null
            : Map<String, dynamic>.from(data['decision'] as Map);
        _ready = true;
      });
      if (_decision?['winnerId'] != null &&
          _shownWinner != _decision!['id'] &&
          !_dialogOpen &&
          TickerMode.of(context)) {
        unawaited(_openChoice());
      }
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'Unable to load your shared choice. Please try again.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Dish> _dish(String id) async {
    if (_dishes[id] != null) return _dishes[id]!;
    final dish = await context.read<DishRepository>().getDishById(id);
    _dishes[id] = dish;
    return dish;
  }

  Future<void> _openChoice() async {
    if (_dialogOpen || !mounted || _decision == null) return;
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, update) {
          // Refresh dialog content when its server state changes, without creating
          // another route or changing the normal swipe deck.
          return _DecisionDialog(
            readState: () => _decision,
            dish: _dish,
            request: (action, id, like) async {
              await _request(action, id, like);
              if (dialogContext.mounted) update(() {});
            },
            refresh: () async {
              await _refresh();
              if (dialogContext.mounted) update(() {});
            },
            readBusy: () => _busy,
            readError: () => _error,
            openRecipe: (id) {
              Navigator.pop(dialogContext);
              context.push('/recipe-detail/$id');
            },
          );
        },
      ),
    );
    if (mounted) {
      _shownWinner = _decision?['winnerId'] == null
          ? _shownWinner
          : _decision?['id'] as String?;
      setState(() => _dialogOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.hasMatches)
          Text(context.tr('Keep swiping together to find matches first.')),
        if (_error != null)
          TextButton(onPressed: _busy ? null : _refresh, child: Text(_error!)),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: !_ready || _busy || !widget.hasMatches
                    ? null
                    : () async {
                        if (_decision?['status'] != 'voting')
                          await _request('start');
                        if (mounted) await _openChoice();
                      },
                child: Text(
                  context.tr(
                    _decision?['status'] == 'voting'
                        ? 'Continue choosing'
                        : 'Choose together',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: !_ready || _busy || !widget.hasMatches
                    ? null
                    : () async {
                        if (_decision?['status'] == 'voting') {
                          final replace = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              content: Text(
                                context.tr(
                                  'End the shared round and choose randomly instead?',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: Text(context.tr('Cancel')),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: Text(context.tr('Choose randomly')),
                                ),
                              ],
                            ),
                          );
                          if (replace != true || !mounted) return;
                        }
                        await _request('random');
                        if (mounted) await _openChoice();
                      },
                child: Text(context.tr('Choose randomly')),
              ),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
      ],
    ),
  );
}

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.readState,
    required this.dish,
    required this.request,
    required this.refresh,
    required this.readBusy,
    required this.readError,
    required this.openRecipe,
  });
  final Map<String, dynamic>? Function() readState;
  final Future<Dish> Function(String) dish;
  final Future<void> Function(String, String?, bool?) request;
  final Future<void> Function() refresh;
  final bool Function() readBusy;
  final String? Function() readError;
  final void Function(String) openRecipe;
  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  Timer? _timer;
  bool _sending = false;
  Future<Dish>? _loading;
  String? _loadingId;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) async {
      await widget.refresh();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _act(String action, [String? id, bool? like]) async {
    if (_sending || widget.readBusy()) return;
    setState(() => _sending = true);
    await widget.request(action, id, like);
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.readState();
    if (state == null) {
      return AlertDialog(
        content: Text(
          context.tr('This round is no longer available. Return to Likes.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Close')),
          ),
        ],
      );
    }
    final ids = (state['dishIds'] as List).cast<String>();
    final votes = state['myVotes'] as Map;
    final pending = ids.where((id) => !votes.containsKey(id)).toList();
    final winner = state['winnerId'] as String?;
    final id =
        winner ??
        (state['status'] == 'voting' && pending.isNotEmpty
            ? pending.first
            : null);
    if (id != _loadingId) {
      _loadingId = id;
      _loading = id == null ? null : widget.dish(id);
    }
    final busy = _sending || widget.readBusy();
    return AlertDialog(
      title: Text(
        context.tr(winner != null ? 'Your shared choice' : 'Choose together'),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (id != null)
                FutureBuilder<Dish>(
                  future: _loading,
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return TextButton(
                        onPressed: () =>
                            setState(() => _loading = widget.dish(id)),
                        child: Text(context.tr('Retry')),
                      );
                    if (!snapshot.hasData)
                      return const SizedBox(
                        height: 180,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      child: Dismissible(
                        key: ValueKey('${state['id']}:$id'),
                        direction: winner == null && !busy
                            ? DismissDirection.horizontal
                            : DismissDirection.none,
                        confirmDismiss: (direction) async {
                          await _act(
                            'vote',
                            id,
                            direction == DismissDirection.startToEnd,
                          );
                          return false;
                        },
                        child: DishCompactCard(
                          dish: context.displayDish(snapshot.data!),
                          onTap: () => widget.openRecipe(id),
                        ),
                      ),
                    );
                  },
                ),
              if (winner == null && id == null)
                Text(
                  context.tr(
                    state['status'] == 'no_consensus'
                        ? 'No shared likes this round. Try again or choose randomly.'
                        : 'Your choices are saved. Waiting for your partner.',
                  ),
                ),
              if (winner == null) Text('${votes.length}/${ids.length}'),
              if (widget.readError() != null) Text(widget.readError()!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Close')),
        ),
        if (winner != null)
          TextButton(
            onPressed: () => widget.openRecipe(winner),
            child: Text(context.tr('Open recipe')),
          ),
        if (winner != null || state['status'] == 'no_consensus')
          TextButton(
            onPressed: busy ? null : () => _act('random'),
            child: Text(context.tr('Choose another')),
          ),
        if (state['status'] == 'no_consensus')
          TextButton(
            onPressed: busy ? null : () => _act('start'),
            child: Text(context.tr('Try another round')),
          ),
        if (winner == null && id != null) ...[
          TextButton(
            onPressed: busy ? null : () => _act('vote', id, false),
            child: Text(context.tr('Dislike')),
          ),
          FilledButton(
            onPressed: busy ? null : () => _act('vote', id, true),
            child: Text(context.tr('Like')),
          ),
        ],
      ],
    );
  }
}

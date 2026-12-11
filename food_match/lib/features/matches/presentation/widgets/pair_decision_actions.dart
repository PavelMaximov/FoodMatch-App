import '../../domain/final_vote_queue.dart';
import '../../../ads/rewarded_ad_service.dart';
import '../../../premium/domain/final_swipe_access.dart';
import '../../domain/solo_decision.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../shared/widgets/media/safe_dish_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../../data/models/dish.dart';
import '../../../../data/repositories/dish_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../../l10n/app_localizations.dart';

/// The server owns the round, votes and shared winner. Only one request per
/// client is in flight; a failed vote leaves the same card available for retry.
class PairDecisionActions extends StatefulWidget {
  const PairDecisionActions({
    super.key,
    required this.sessionId,
    required this.hasMatches,
    required this.partnerName,
    this.soloDishes,
    this.resumeOnly = false,
    this.initialRoundId,
    this.initialDishes = const [],
  });
  final List<Dish> initialDishes;
  final String? initialRoundId;
  final bool resumeOnly;
  final List<Dish>? soloDishes;
  bool get isSolo => soloDishes != null;
  final String sessionId;
  final bool hasMatches;
  final String partnerName;
  @override
  State<PairDecisionActions> createState() => _PairDecisionActionsState();
}

class _PairDecisionActionsState extends State<PairDecisionActions> {
  final _soloDecision = SoloDecision();
  final _votes = FinalVoteQueue();
  int _stateVersion = 0;
  VoidCallback? _refreshDialog;
  final Map<String, Future<Dish>> _dishLoads = {};
  FinalSwipeAccess _access = const FinalSwipeAccess();
  Timer? _timer;
  Map<String, dynamic>? _decision;
  bool _busy = false, _ready = false, _dialogOpen = false;
  bool _randomTransition = false;
  bool _displayingRandom = false;
  Future<void>? _refreshInFlight;
  String? _error, _shownWinner;
  final Map<String, Dish> _dishes = {};

  @override
  void initState() {
    super.initState();
    _seedDishes();
    if (widget.isSolo) {
      _ready = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && TickerMode.of(context)) _refresh();
    });
  }

  void _seedDishes() {
    for (final dish in widget.initialDishes) {
      _dishes[dish.id] = dish;
    }
  }

  @override
  void didUpdateWidget(covariant PairDecisionActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    _seedDishes();
  }

  Map<String, dynamic>? get _visibleDecision {
    final state = _decision;
    if (state == null || !_votes.hasPending) return state;
    return {
      ...state,
      'myVotes': {...?state['myVotes'] as Map?, ..._votes.pending},
    };
  }

  @override
  void dispose() {
    _votes.invalidate();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (widget.isSolo ||
        _busy ||
        _votes.hasPending ||
        _randomTransition ||
        _displayingRandom ||
        !mounted)
      return;
    await _request();
  }

  Future<void> _request([String? action, String? dishId, bool? like]) async {
    if (_busy || !mounted) return;
    if (!widget.isSolo && action == 'vote' && dishId != null && like != null) {
      final state = _decision;
      if (state == null || state['status'] != 'voting') return;
      final roundId = state['id'];
      ++_stateVersion;
      final generation = _votes.generation;
      _votes.enqueue(
        dishId: dishId,
        like: like,
        onChanged: () {
          if (mounted) {
            setState(() {});
            _refreshDialog?.call();
          }
        },
        onFailure: () {
          if (!mounted) return;
          setState(
            () => _error = context.tr(
              'Unable to load your shared choice. Please try again.',
            ),
          );
          _refreshDialog?.call();
          unawaited(_refresh());
        },
        send: () async {
          final data = await context
              .read<ApiService>()
              .post('/api/couples/decision', {
                'sessionId': widget.sessionId,
                'action': 'vote',
                'roundId': roundId,
                'revision': state['revision'] ?? 0,
                'dishId': dishId,
                'like': like,
              });
          if (!mounted ||
              generation != _votes.generation ||
              _decision?['id'] != roundId)
            return;
          setState(() {
            _decision = Map<String, dynamic>.from(data['decision'] as Map);
            _error = null;
          });
        },
      );
      return;
    }
    if (widget.isSolo) {
      if (action == null) return;
      setState(() {
        final dishes = widget.soloDishes!;
        for (final dish in dishes) {
          _dishes[dish.id] = dish;
        }
        if (action == 'vote') {
          _soloDecision.vote(dishId!, like!);
        } else {
          _soloDecision.start(
            dishes.map((dish) => dish.id).toList(),
            random: action == 'random',
          );
        }
        _decision = _soloDecision.state;
      });
      return;
    }
    if (action == null) {
      if (_refreshInFlight != null) return;
      final refresh = _performRequest();
      _refreshInFlight = refresh;
      try {
        await refresh;
      } finally {
        _refreshInFlight = null;
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      ++_stateVersion;
      await _votes.settled;
      if (mounted) await _performRequest(action, dishId, like);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _performRequest([
    String? action,
    String? dishId,
    bool? like,
  ]) async {
    final version = _stateVersion;
    try {
      final api = context.read<ApiService>();
      final data = action == null
          ? await api.get(
              '/api/couples/decision?sessionId=${widget.sessionId}${widget.initialRoundId == null ? '' : '&roundId=${widget.initialRoundId}'}',
            )
          : await api.post('/api/couples/decision', {
              'sessionId': widget.sessionId,
              'action': action,
              'roundId': _decision?['id'],
              'revision': _decision?['revision'] ?? 0,
              if (dishId != null) 'dishId': dishId,
              if (like != null) 'like': like,
            });
      if (!mounted || (action == null && version != _stateVersion)) return;
      setState(() {
        _decision = (data as Map)['decision'] == null
            ? null
            : Map<String, dynamic>.from(data['decision'] as Map);
        if (action == 'random') _displayingRandom = true;
        _access = FinalSwipeAccess.fromJson(data['access']);
        _ready = true;
        _error = null;
      });
      if ((!_busy || action != null) &&
          _decision?['winnerId'] != null &&
          _shownWinner != _decision!['id'] &&
          !_dialogOpen &&
          !_randomTransition &&
          TickerMode.of(context)) {
        unawaited(_openChoice());
      }
    } catch (_) {
      if (mounted && (action != null || version == _stateVersion))
        setState(
          () => _error = context.tr(
            'Unable to load your shared choice. Please try again.',
          ),
        );
    }
  }

  Future<Dish> _dish(String id) async {
    if (_dishes[id] != null) return _dishes[id]!;
    return _dishLoads.putIfAbsent(id, () async {
      try {
        final dish = await context.read<DishRepository>().getDishById(id);
        _dishes[id] = dish;
        return dish;
      } finally {
        _dishLoads.remove(id);
      }
    });
  }

  Future<void> _openChoice() async {
    if (_dialogOpen || !mounted || _decision == null) return;
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierColor: context.fmColors.modalBarrier,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, update) {
          _refreshDialog = () {
            if (dialogContext.mounted) update(() {});
          };
          // Refresh dialog content when its server state changes, without creating
          // another route or changing the normal swipe deck.
          return _DecisionDialog(
            isSolo: widget.isSolo,
            partnerName: widget.partnerName,
            readState: () => _visibleDecision,
            dish: _dish,
            request: (action, id, like) async {
              if (action == 'start' && !await _ensureFinalSwipe()) return;
              if (action == 'random') {
                await _pickRandom();
              } else {
                await _request(action, id, like);
              }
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
      _refreshDialog = null;
      setState(() {
        _dialogOpen = false;
        _displayingRandom = false;
      });
      unawaited(_refresh());
    }
  }

  Future<bool> _ensureFinalSwipe() async {
    if (widget.isSolo || _decision?['status'] == 'voting') return true;
    if (!_ready) {
      await _refreshInFlight;
      if (!_ready) await _refresh();
    }
    if (!mounted) return false;
    // The start endpoint rechecks access atomically; an old poll must never
    // delay this tap or overwrite the subsequent mutation response.
    if (_access.allowed) return true;
    bool watching = false;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, update) {
              final colors = dialogContext.fmColors;
              final textTheme = Theme.of(dialogContext).textTheme;
              return Dialog(
                backgroundColor: colors.modalBackground,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                  side: BorderSide(color: colors.border),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: colors.primarySoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.workspace_premium_outlined,
                                color: colors.primary,
                                size: 28,
                              ),
                            ),
                            IconButton(
                              tooltip: context.tr('Close'),
                              onPressed: watching
                                  ? null
                                  : () => Navigator.pop(dialogContext, false),
                              icon: Icon(Icons.close, color: colors.textMuted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          context.tr('Final Swipe'),
                          style: textTheme.headlineMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr(
                            'Swipe through your shared likes and decide together.',
                          ),
                          style: textTheme.bodyLarge?.copyWith(
                            color: colors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colors.cardElevated,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.people_outline,
                                color: colors.primary,
                                size: 24,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  context.tr(
                                    'Premium from either partner unlocks it for both.',
                                  ),
                                  style: textTheme.bodyLarge?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: watching
                              ? null
                              : () {
                                  Navigator.pop(dialogContext, false);
                                  context.push('/profile/premium');
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.buttonPrimaryBackground,
                            foregroundColor: colors.buttonPrimaryText,
                            minimumSize: const Size.fromHeight(56),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            shape: const StadiumBorder(),
                            textStyle: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          child: Text(
                            context.tr('Start Premium'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (_access.remaining > 0) ...[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: watching || !_access.adsAvailable
                                ? null
                                : () async {
                                    final ad = context
                                        .read<RewardedAdService>();
                                    if (!ad.available) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            context.tr(
                                              'Rewarded ads are not available yet. Pick for us is always free.',
                                            ),
                                          ),
                                        ),
                                      );
                                      return;
                                    }
                                    update(() => watching = true);
                                    try {
                                      final result =
                                          await RewardedUnlockService(
                                            context.read<ApiService>(),
                                            ad,
                                          ).unlock(widget.sessionId);
                                      if (!mounted ||
                                          !dialogContext.mounted ||
                                          result == null)
                                        return;
                                      _access = FinalSwipeAccess.fromJson(
                                        result,
                                      );
                                      if (dialogContext.mounted)
                                        Navigator.pop(
                                          dialogContext,
                                          _access.allowed,
                                        );
                                    } catch (_) {
                                      if (mounted)
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              context.tr(
                                                'Unable to confirm access. Refresh and try again.',
                                              ),
                                            ),
                                          ),
                                        );
                                    } finally {
                                      if (dialogContext.mounted)
                                        update(() => watching = false);
                                    }
                                  },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.primary,
                              disabledForegroundColor: colors.textMuted,
                              side: BorderSide(
                                color: watching || !_access.adsAvailable
                                    ? colors.border
                                    : colors.primary,
                              ),
                              minimumSize: const Size.fromHeight(52),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              shape: const StadiumBorder(),
                              textStyle: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            icon: watching
                                ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: colors.textMuted,
                                    ),
                                  )
                                : const Icon(Icons.play_circle_outline),
                            label: Text(
                              context.tr('Watch an ad to try'),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          context.tr('{count} ad rounds left this week', {
                            'count': _access.remaining,
                          }),
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ) ??
        false;
  }

  Future<void> _pickRandom() async {
    if (_busy || _randomTransition || !mounted) return;
    _randomTransition = true;
    BuildContext? revealContext;
    final reveal = showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: context.fmColors.modalBarrier,
      builder: (context) {
        revealContext = context;
        return const PopScope(canPop: false, child: _RandomReveal());
      },
    );
    try {
      await Future.wait<void>([
        _request('random'),
        Future<void>.delayed(
          Duration(
            milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 1100,
          ),
        ),
      ]);
    } finally {
      if (revealContext?.mounted == true) Navigator.of(revealContext!).pop();
      await reveal;
      _randomTransition = false;
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.hasMatches)
          Text(
            context.tr(
              widget.isSolo
                  ? 'Like some dishes first to make your choice.'
                  : 'Keep swiping together to find matches first.',
            ),
          ),
        if (_error != null)
          TextButton(onPressed: _busy ? null : _refresh, child: Text(_error!)),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: _equalActionStyle(context),
                onPressed: !_ready || _busy || !widget.hasMatches
                    ? null
                    : () async {
                        if (widget.resumeOnly) {
                          await _openChoice();
                          return;
                        }
                        if (_decision?['status'] != 'voting') {
                          if (!await _ensureFinalSwipe() || !mounted) return;
                          await _request('start');
                        }
                        if (mounted && _error == null) await _openChoice();
                      },
                child: _ActionLabel(
                  icon: widget.isSolo
                      ? Icons.check_circle_outline
                      : Icons.workspace_premium_outlined,
                  text: context.tr(
                    _decision?['status'] == 'voting'
                        ? 'Continue choosing'
                        : widget.isSolo
                        ? 'Choose one'
                        : 'Final Swipe',
                  ),
                ),
              ),
            ),
            if (!widget.resumeOnly) const SizedBox(width: 8),
            if (!widget.resumeOnly)
              Expanded(
                child: OutlinedButton(
                  style: _equalActionStyle(context),
                  onPressed: !_ready || _busy || !widget.hasMatches
                      ? null
                      : () async {
                          if (widget.isSolo &&
                              _decision?['status'] == 'voting') {
                            final replace = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                content: Text(
                                  context.tr(
                                    widget.isSolo
                                        ? 'End this round and choose randomly instead?'
                                        : 'End the shared round and choose randomly instead?',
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
                          await _pickRandom();
                          if (mounted && _error == null) await _openChoice();
                        },
                  child: _ActionLabel(
                    icon: Icons.shuffle,
                    text: context.tr(widget.isSolo ? 'Random' : 'Pick for us'),
                  ),
                ),
              ),
          ],
        ),
        if (_busy && !_ready) const LinearProgressIndicator(),
      ],
    ),
  );
}

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.readState,
    required this.partnerName,
    required this.isSolo,
    required this.dish,
    required this.request,
    required this.refresh,
    required this.readBusy,
    required this.readError,
    required this.openRecipe,
  });
  final String partnerName;
  final bool isSolo;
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
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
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
      for (final next in pending.skip(1).take(2)) {
        unawaited(
          widget
              .dish(next)
              .then<void>((_) {}, onError: (Object _, StackTrace __) {}),
        );
      }
    }
    final busy = _sending || widget.readBusy();
    final colors = context.fmColors;
    return Dialog(
      backgroundColor: colors.modalBackground,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: colors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      context.tr(
                        winner != null
                            ? (widget.isSolo
                                  ? 'Your choice'
                                  : 'Your shared choice')
                            : (widget.isSolo ? 'Choose one' : 'Final Swipe'),
                      ),
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('Close'),
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: colors.textSecondary),
                  ),
                ],
              ),
              if (!widget.isSolo && widget.partnerName.isNotEmpty)
                Text(
                  context.tr('with {name}', {'name': widget.partnerName}),
                  style: TextStyle(color: colors.textSecondary),
                ),
              const SizedBox(height: 18),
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
                        height: 220,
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
                        child: DecisionDishPreview(
                          dish: context.displayDish(snapshot.data!),
                          randomPick:
                              winner != null &&
                              (widget.isSolo
                                  ? state['randomPick'] == true
                                  : votes.isEmpty),
                        ),
                      ),
                    );
                  },
                ),
              if (winner == null) ...[
                const SizedBox(height: 18),
                LinearProgressIndicator(
                  value: ids.isEmpty ? 0 : votes.length / ids.length,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                  color: colors.primary,
                  backgroundColor: colors.divider,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr('Dish {current} of {total}', {
                    'current': pending.isEmpty ? ids.length : votes.length + 1,
                    'total': ids.length,
                  }),
                  style: TextStyle(color: colors.textSecondary),
                ),
              ],
              if (winner == null && id == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    context.tr(
                      state['status'] == 'no_consensus'
                          ? (widget.isSolo
                                ? 'No dish chosen. Try again or choose randomly.'
                                : 'No shared likes this round. Try again or choose randomly.')
                          : 'Your choices are saved. Waiting for your partner.',
                    ),
                  ),
                ),
              if (widget.readError() != null)
                Text(
                  widget.readError()!,
                  style: TextStyle(color: colors.error),
                ),
              const SizedBox(height: 20),
              if (winner != null) ...[
                _WideAction(
                  icon: Icons.menu_book_outlined,
                  label: context.tr('Open recipe'),
                  onPressed: () => widget.openRecipe(winner),
                ),
                const SizedBox(height: 10),
                _WideAction(
                  outlined: true,
                  icon: Icons.refresh,
                  label: context.tr('Choose another'),
                  onPressed: busy ? null : () => _act('random'),
                ),
              ] else if (id != null)
                Row(
                  children: [
                    Expanded(
                      child: _WideAction(
                        outlined: true,
                        icon: Icons.thumb_down_outlined,
                        label: context.tr('Dislike'),
                        onPressed: busy ? null : () => _act('vote', id, false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _WideAction(
                        icon: Icons.favorite,
                        label: context.tr('Like'),
                        onPressed: busy ? null : () => _act('vote', id, true),
                      ),
                    ),
                  ],
                )
              else if (state['status'] == 'no_consensus') ...[
                _WideAction(
                  icon: Icons.refresh,
                  label: context.tr('Try another round'),
                  onPressed: busy ? null : () => _act('start'),
                ),
                const SizedBox(height: 10),
                _WideAction(
                  outlined: true,
                  icon: Icons.shuffle,
                  label: context.tr('Choose randomly'),
                  onPressed: busy ? null : () => _act('random'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

ButtonStyle _equalActionStyle(BuildContext context) => OutlinedButton.styleFrom(
  foregroundColor: context.fmColors.primary,
  side: BorderSide(color: context.fmColors.primary, width: 1.5),
  minimumSize: const Size(0, 52),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  shape: const StadiumBorder(),
);

class _ActionLabel extends StatelessWidget {
  const _ActionLabel({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 8),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  );
}

class _WideAction extends StatelessWidget {
  const _WideAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.outlined = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool outlined;
  @override
  Widget build(BuildContext context) {
    final colors = context.fmColors;
    final style = FilledButton.styleFrom(
      minimumSize: const Size(double.infinity, 52),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      backgroundColor: colors.buttonPrimaryBackground,
      foregroundColor: colors.buttonPrimaryText,
      shape: const StadiumBorder(),
    );
    final content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
    return outlined
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 52),
              foregroundColor: colors.primary,
              side: BorderSide(color: colors.primary),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            onPressed: onPressed,
            child: content,
          )
        : FilledButton(style: style, onPressed: onPressed, child: content);
  }
}

/// Shared modal content deliberately omits catalogue tags.
class DecisionDishPreview extends StatelessWidget {
  const DecisionDishPreview({
    super.key,
    required this.dish,
    this.randomPick = false,
  });
  final Dish dish;
  final bool randomPick;
  @override
  Widget build(BuildContext context) {
    final colors = context.fmColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            AspectRatio(
              aspectRatio: 1.6,
              child: SafeDishImage(
                imageUrl: dish.imageUrl,
                fit: BoxFit.cover,
                width: double.infinity,
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            if (randomPick)
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shuffle, size: 18, color: colors.primary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            context.tr('Random pick'),
                            style: TextStyle(color: colors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          dish.name,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.schedule, size: 18, color: colors.metadataIcon),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                context.copy.duration(dish.totalTimeDisplay),
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            const SizedBox(width: 10),
            Icon(Icons.people_outline, size: 18, color: colors.metadataIcon),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                context.copy.servings(dish.servings),
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RandomReveal extends StatelessWidget {
  const _RandomReveal();
  static const asset = 'assets/animations/random_pick.json';
  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: context.fmColors.modalBackground,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 180,
            height: 180,
            child: FutureBuilder<String>(
              future: rootBundle.loadString(asset),
              builder: (context, snapshot) {
                Widget fallback() => Center(
                  child: CircularProgressIndicator(
                    color: context.fmColors.primary,
                  ),
                );
                if (!snapshot.hasData) return fallback();
                try {
                  final data = jsonDecode(snapshot.data!) as Map;
                  if ((data['layers'] as List?)?.isNotEmpty != true)
                    return fallback();
                  return Lottie.asset(
                    asset,
                    repeat: true,
                    errorBuilder: (context, error, stack) => fallback(),
                  );
                } catch (_) {
                  return fallback();
                }
              },
            ),
          ),
          const SizedBox(height: 16),
          Text(
            context.tr('Choosing your dish…'),
            style: TextStyle(color: context.fmColors.textPrimary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

/// Recovers already-funded rounds even after leaving the source pair session.
class FinalSwipeResume extends StatefulWidget {
  const FinalSwipeResume({super.key, this.excludeSession});
  final String? excludeSession;
  @override
  State<FinalSwipeResume> createState() => _FinalSwipeResumeState();
}

class _FinalSwipeResumeState extends State<FinalSwipeResume> {
  String? _session, _round;
  Timer? _timer;
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && TickerMode.of(context)) _load();
    });
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final result = await context.read<ApiService>().get(
        '/api/couples/decision/resume',
      );
      if (mounted)
        setState(() {
          _session = (result['sessionId'] as String?) ?? _session;
          _round = (result['roundId'] as String?) ?? _round;
        });
    } catch (_) {
      /* A failed background lookup must not block Likes. */
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _session == null || _session == widget.excludeSession
      ? const SizedBox.shrink()
      : PairDecisionActions(
          key: ValueKey('$_session:$_round'),
          initialRoundId: _round,
          sessionId: _session!,
          hasMatches: true,
          partnerName: '',
          resumeOnly: true,
        );
}

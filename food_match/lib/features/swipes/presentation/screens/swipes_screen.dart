import 'package:food_match/core/theme/notification_theme.dart';
import 'package:food_match/core/utils/food_match_notifications.dart';
import 'package:food_match/l10n/app_localizations.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/navigation/app_flow_coordinator.dart';
import '../../../../core/errors/error_messages.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/cloudinary_image_url.dart';
import '../../../../core/utils/image_utils.dart';
import '../../../../core/widgets/app_pending_overlay.dart';
import '../../../../core/widgets/food_match_loader.dart';
import '../../../../data/models/couple.dart';
import '../../../../data/models/dish.dart';
import '../../../../data/models/match_item.dart';
import '../../../../data/models/prepared_deck.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/swipe_repository.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/error_state.dart';
import '../../../../shared/widgets/media/image_recovery.dart';
import '../../../../shared/widgets/shimmer_card.dart';
import '../../../auth/logic/auth_provider.dart';
import '../../../couple/logic/couple_provider.dart';
import '../../../matches/logic/match_provider.dart';
import '../../../matches/presentation/widgets/match_notification_overlay.dart';
import '../../logic/pre_swipe_provider.dart';
import '../../logic/swipe_provider.dart';
import '../widgets/inline_deck_end_restart_card.dart';
import '../widgets/session_settings_sheet.dart';
import '../controllers/pair_deck_loader.dart';
import '../controllers/swipe_action_controller.dart';
import '../controllers/swipe_polling_controller.dart';
import '../controllers/swipe_effect_scheduler.dart';
import '../widgets/swipe_continuation_waiting.dart';
import '../widgets/swipe_session_header.dart';
import '../widgets/swipe_deck_view.dart';
import '../widgets/swipeable_stack.dart';
import 'session_resume_choice_screen.dart';
import 'pair_connection_step_screen.dart';
import 'pre_swipe_filter_screen.dart';
import 'swipe_mode_selection_screen.dart';

enum _SessionResumeChoiceType { solo, paired }

enum _PreSwipeFlowOrigin {
  sessionResumeContinue,
  pairInvitationAccepted,
  filtersButton,
  pairConnectionReady,
  deckRestart,
}

extension _PreSwipeFlowOriginLogName on _PreSwipeFlowOrigin {
  String get logName {
    switch (this) {
      case _PreSwipeFlowOrigin.sessionResumeContinue:
        return 'sessionResumeContinue';
      case _PreSwipeFlowOrigin.pairInvitationAccepted:
        return 'pairInvitationAccepted';
      case _PreSwipeFlowOrigin.filtersButton:
        return 'filtersButton';
      case _PreSwipeFlowOrigin.pairConnectionReady:
        return 'pairConnectionReady';
      case _PreSwipeFlowOrigin.deckRestart:
        return 'deckRestart';
    }
  }
}

class SwipesScreen extends StatefulWidget {
  const SwipesScreen({super.key, this.initialInvitationCode});

  final String? initialInvitationCode;

  @override
  State<SwipesScreen> createState() => _SwipesScreenState();
}

class _SwipesScreenState extends State<SwipesScreen>
    with WidgetsBindingObserver {
  final GlobalKey<SwipeableStackState> _swipeStackKey =
      GlobalKey<SwipeableStackState>();
  bool _isOpeningPreSwipe = false;
  bool _isPreSwipeRouteActive = false;
  final SwipeActionController _cardActions = SwipeActionController();
  final SwipeEffectScheduler _effects = SwipeEffectScheduler();
  late final SwipePollingController _polling = SwipePollingController(
    onError: (error, stack) =>
        debugPrint('[SwipePolling] ${error.runtimeType}'),
  );
  bool _isSwipeTransitionActive = false;

  bool get _isCardActionInProgress => _cardActions.isBusy;

  void _onCardActionChanged() {
    if (mounted) setState(() {});
  }

  String? _pendingInvitationCode;
  int _invitationGeneration = 0;
  bool _showPairConnectionStep = false;
  bool _isHandlingSessionEnded = false;
  bool _isWaitingForDepartedPartner = false;
  bool _isPairResyncDialogOpen = false;
  bool _isSendingPairContinuation = false;
  CoupleProvider? _coupleProvider;
  bool _isLoadingInitialSession = false;
  String? _initialSessionError;
  String? _startupNotice;
  _SessionResumeChoiceType? _sessionResumeChoiceType;
  String? _resumeSessionId;
  final AppFlowCoordinator _appFlow = const AppFlowCoordinator();
  final _preloadedImageUrls = <String>{};
  final _failedPreloads = <String>{};

  void _retryPreloads() {
    if (_failedPreloads.isEmpty || !mounted) return;
    _failedPreloads.clear();
    _preloadVisibleDishImages(context.read<SwipeProvider>());
  }

  DateTime? _pairMatchBurstUntil;
  OverlayEntry? _matchNotificationEntry;
  DateTime? _lastPausedAt;
  bool _isPairRestartWaiting = false;
  bool _isPairRestartLoading = false;
  String? _pairRestartError;
  int _loadedAuthBoundaryVersion = -1;
  bool _suppressPreviousChoiceAutoOpen = true;
  bool _pairDeckReadyAutoLoadEnabled = false;
  bool _isPairDeckReadyLoading = false;
  int _pairDeckLoadGeneration = 0;
  DateTime? _lastPairDeckReadyLoadAttemptAt;
  final Set<String> _shownPairFilterChangeInviteIds = <String>{};
  String? _lastPairFilterMarkerSessionId;
  int? _lastPairFilterMarkerGeneration;
  bool _pairFilterUpdateRequired = false;

  @override
  void initState() {
    super.initState();
    _pendingInvitationCode = widget.initialInvitationCode;
    _cardActions.addListener(_onCardActionChanged);
    WidgetsBinding.instance.addObserver(this);
    imageConnectionRestored.addListener(_retryPreloads);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final CoupleProvider coupleProvider = context.read<CoupleProvider>();
      _coupleProvider = coupleProvider;
      coupleProvider.addListener(_handleCoupleSessionEnded);
      coupleProvider.startFilterStatePolling(reason: 'swipes_screen');
      _loadedAuthBoundaryVersion = context
          .read<AuthProvider>()
          .authBoundaryVersion;
      _loadExistingBackendDeckOrStart();
    });
  }

  @override
  void didUpdateWidget(covariant SwipesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialInvitationCode != null &&
        widget.initialInvitationCode != oldWidget.initialInvitationCode) {
      _pendingInvitationCode = widget.initialInvitationCode;
      _invitationGeneration++;
      _pairDeckLoadGeneration++;
      _isLoadingInitialSession = false;
      _pairDeckReadyAutoLoadEnabled = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final int authBoundaryVersion = context
        .watch<AuthProvider>()
        .authBoundaryVersion;
    if (_loadedAuthBoundaryVersion == -1 ||
        _loadedAuthBoundaryVersion == authBoundaryVersion) {
      return;
    }
    _loadedAuthBoundaryVersion = authBoundaryVersion;
    _resetLocalFlowStateForAuthBoundary();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadExistingBackendDeckOrStart();
      }
    });
  }

  void _resetLocalFlowStateForAuthBoundary() {
    _effects.reset();
    _failedPreloads.clear();
    _preloadedImageUrls.clear();
    _pairDeckLoadGeneration++;
    _cardActions.reset();
    _stopPairLifecyclePolling();
    _stopPairMatchPolling();
    _stopPairMatchBurstPolling();
    _stopPairRestartPolling();
    _resetPairFilterChangeDialogMarkers(reason: 'auth_boundary');
    _dismissMatchNotification();
    _resetSwipeStackController();
    setState(() {
      _showPairConnectionStep = false;
      _isHandlingSessionEnded = false;
      _isLoadingInitialSession = false;
      _isWaitingForDepartedPartner = false;
      _initialSessionError = null;
      _startupNotice = null;
      _pairFilterUpdateRequired = false;
      _sessionResumeChoiceType = null;
      _resumeSessionId = null;
      _isPairRestartWaiting = false;
      _isPairRestartLoading = false;
      _pairRestartError = null;
      _suppressPreviousChoiceAutoOpen = true;
      _pairDeckReadyAutoLoadEnabled = false;
      _isPairDeckReadyLoading = false;
      _lastPairDeckReadyLoadAttemptAt = null;
    });
    context.read<CoupleProvider>().consumeOpenPreviousChoiceAfterInvite();
    debugPrint(
      '[AppFlow] authBoundary startup: suppress previous choice auto-open',
    );
  }

  @override
  void dispose() {
    _coupleProvider?.removeListener(_handleCoupleSessionEnded);
    _coupleProvider?.stopFilterStatePolling(reason: 'swipes_dispose');
    _stopPairLifecyclePolling();
    _stopPairMatchPolling();
    _stopPairMatchBurstPolling();
    _dismissMatchNotification();
    _stopPairRestartPolling();
    _effects.dispose();
    _polling.dispose();
    _cardActions.removeListener(_onCardActionChanged);
    _cardActions.dispose();
    imageConnectionRestored.removeListener(_retryPreloads);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _lastPausedAt = DateTime.now();
      return;
    }

    if (state != AppLifecycleState.resumed) {
      return;
    }

    _retryPreloads();
    final DateTime resumedAt = DateTime.now();
    if (_appFlow.shouldResolveStartupOnResume(_lastPausedAt, resumedAt)) {
      unawaited(_loadExistingBackendDeckOrStart());
      return;
    }

    unawaited(_lightweightRefreshAfterShortResume());
  }

  Future<void> _lightweightRefreshAfterShortResume() async {
    if (!mounted) {
      return;
    }
    if (!context.read<AuthProvider>().profileSetupReady) {
      return;
    }
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    await coupleProvider.handleAppResumed();
    if (!mounted) {
      return;
    }
    if (coupleProvider.sessionEndedMessage != null) {
      await _loadExistingBackendDeckOrStart();
    }
  }

  Future<void> _handlePairNeedsResync() async {
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    final isCurrent = _captureSessionScope();
    // An invitation to a replacement takes priority over the old departure.
    await coupleProvider.refreshInvitations();
    if (!mounted || !isCurrent()) return;
    if (!coupleProvider.consumeOpenSessionResumeForResync()) {
      return;
    }
    _stopPairLifecyclePolling();
    _stopPairMatchPolling();
    _stopPairMatchBurstPolling();
    _stopPairRestartPolling();
    _pairDeckLoadGeneration++;
    _pairDeckReadyAutoLoadEnabled = false;
    _isPairDeckReadyLoading = false;
    context.read<SwipeProvider>().clearPreparedDeck();
    context.read<PreSwipeProvider>().clearDraft();
    context.read<MatchProvider>().clearMatches();
    setState(() {
      _showPairConnectionStep = false;
      _isOpeningPreSwipe = false;
      _isPairRestartWaiting = false;
      _isPairRestartLoading = false;
      _pairRestartError = null;
      _pairFilterUpdateRequired = false;
      _sessionResumeChoiceType = _SessionResumeChoiceType.paired;
    });
    debugPrint('[PairLifecycle] partnerChanged -> SessionResumeChoiceScreen');
    await _showPairResyncDialog();
  }

  Future<void> _showPairResyncDialog() async {
    if (!mounted || _isPairResyncDialogOpen) return;
    final auth = context.read<AuthProvider>();
    final authVersion = auth.authBoundaryVersion;
    _isPairResyncDialogOpen = true;
    bool startNew;
    try {
      startNew =
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => PopScope(
              canPop: false,
              child: AlertDialog(
                title: Text(context.tr('Partner left the session')),
                content: Text(
                  context.tr(
                    'Your partner left this session. You can wait for them to continue or start a new session.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(context.tr('Wait here')),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(context.tr('Start new session')),
                  ),
                ],
              ),
            ),
          ) ??
          false;
    } finally {
      _isPairResyncDialogOpen = false;
    }
    if (!mounted || !auth.isCurrentAuthBoundary(authVersion)) return;
    if (!startNew) {
      setState(() {
        _isWaitingForDepartedPartner = true;
        _sessionResumeChoiceType = null;
        _showPairConnectionStep = false;
        _pairDeckReadyAutoLoadEnabled = false;
      });
      context.read<CoupleProvider>().endSoloResumeIsolation();
      context.read<CoupleProvider>().startInvitationPolling(
        reason: 'waiting_for_departed_partner',
      );
      return;
    }
    final couple = context.read<CoupleProvider>();
    if (couple.hasCouple) await couple.leaveCouple();
    if (!mounted || !auth.isCurrentAuthBoundary(authVersion)) return;
    if (couple.error != null || couple.hasCouple) {
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title: couple.error ?? 'Could not leave the session. Please try again.',
      );
      return;
    }
    await _clearActiveSessionAndShowModeSelection();
  }

  void _resetPairFilterChangeDialogMarkers({required String reason}) {
    if (_shownPairFilterChangeInviteIds.isNotEmpty) {
      debugPrint(
        '[PairFilterChange] clearing handled dialog markers reason=$reason',
      );
    }
    _shownPairFilterChangeInviteIds.clear();
    _lastPairFilterMarkerSessionId = null;
    _lastPairFilterMarkerGeneration = null;
  }

  void _syncPairFilterChangeDialogMarkers(CoupleProvider coupleProvider) {
    final String? sessionId = coupleProvider.currentCouple?.id;
    final int generation =
        coupleProvider.currentCouple?.lifecycleGeneration ?? 0;
    if (sessionId != _lastPairFilterMarkerSessionId ||
        generation != _lastPairFilterMarkerGeneration) {
      _resetPairFilterChangeDialogMarkers(
        reason: 'session_or_generation_changed',
      );
      _lastPairFilterMarkerSessionId = sessionId;
      _lastPairFilterMarkerGeneration = generation;
    }
  }

  void _clearStalePairDeckSetupState({required String reason}) {
    debugPrint(
      '[PairDeck] clearing stale local deck-end/setup state reason=$reason',
    );
    setState(() {
      _sessionResumeChoiceType = null;
      _showPairConnectionStep = false;
      _isPairRestartWaiting = false;
      _isPairRestartLoading = false;
      _pairRestartError = null;
      _isOpeningPreSwipe = false;
      _suppressPreviousChoiceAutoOpen = false;
      _pairDeckReadyAutoLoadEnabled = true;
      _pairFilterUpdateRequired = false;
    });
    _resetPairFilterChangeDialogMarkers(reason: reason);
    context.read<PreSwipeProvider>().clearDraft();
  }

  Future<void> _loadCanonicalPairDeckAndShowSwipe({
    required String reason,
  }) async {
    if (_isPairDeckReadyLoading || !mounted) {
      return;
    }
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    final CoupleProvider isolationProvider = context.read<CoupleProvider>();
    if (swipeProvider.isSoloMode ||
        isolationProvider.continuationSuppressedForSoloResume) {
      debugPrint('[PairDeck] prepare skipped reason=current_resume_mode_solo');
      return;
    }
    if (reason == 'pair_deck_error_retry') {
      _pairDeckReadyAutoLoadEnabled = true;
    }
    final int loadGeneration = ++_pairDeckLoadGeneration;
    _isPairDeckReadyLoading = true;
    _lastPairDeckReadyLoadAttemptAt = DateTime.now();
    swipeProvider.clearDeckError(notify: false);
    setState(() {});
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    final String? requestUserId = context.read<AuthProvider>().currentUser?.id;
    final String? requestSessionId = coupleProvider.currentCouple?.id;
    final int requestSessionGeneration =
        coupleProvider.currentCouple?.lifecycleGeneration ?? 0;
    final bool requestWasSolo = swipeProvider.isSoloMode;
    debugPrint(
      '[PairFlow] both filters confirmed session=${coupleProvider.currentCouple?.id ?? 'none'} generation=${coupleProvider.currentCouple?.lifecycleGeneration ?? 0}',
    );
    try {
      _clearStalePairDeckSetupState(reason: reason);
      swipeProvider.clearPreparedDeck();
      final outcome = await const PairDeckLoader().load(
        preparation: context.read<PreSwipeProvider>(),
        swipes: swipeProvider,
        couple: coupleProvider,
        isCurrent: () =>
            mounted &&
            loadGeneration == _pairDeckLoadGeneration &&
            context.read<AuthProvider>().currentUser?.id == requestUserId &&
            swipeProvider.isSoloMode == requestWasSolo &&
            coupleProvider.currentCouple?.id == requestSessionId &&
            (coupleProvider.currentCouple?.lifecycleGeneration ?? 0) ==
                requestSessionGeneration,
      );
      if (!mounted || loadGeneration != _pairDeckLoadGeneration) {
        return;
      }
      if (outcome == PairDeckLoadOutcome.cancelled) {
        _pairDeckReadyAutoLoadEnabled = false;
        return;
      }
      if (outcome == PairDeckLoadOutcome.ready) {
        _resetSwipeStackController();
        _startPairLifecyclePolling();
        _startPairMatchPolling();
        setState(() {});
        return;
      }
      _pairDeckReadyAutoLoadEnabled = false;
      swipeProvider.setDeckError(
        'Could not load the shared deck. Please try again.',
      );
    } finally {
      if (mounted && loadGeneration == _pairDeckLoadGeneration) {
        _isPairDeckReadyLoading = false;
        setState(() {});
        Future<void>.delayed(const Duration(seconds: 2), () {
          if (mounted &&
              loadGeneration == _pairDeckLoadGeneration &&
              _pairDeckReadyAutoLoadEnabled &&
              context.read<SwipeProvider>().deck.isEmpty) {
            setState(() {});
          }
        });
      }
    }
  }

  void _handleCoupleSessionEnded() {
    if (_pendingInvitationCode != null) return;
    unawaited(_showCoupleSessionEndedDialog());
  }

  Future<void> _showCoupleSessionEndedDialog() async {
    final couple = _coupleProvider;
    if (!mounted ||
        couple == null ||
        couple.sessionEndedMessage == null ||
        _isHandlingSessionEnded) {
      return;
    }
    _isHandlingSessionEnded = true;
    couple.clearSessionEndedMessage();
    try {
      // Continuation closes the old session before creating the replacement.
      // Keep waiting for its invite instead of resetting the recipient's route.
      if (_isWaitingForDepartedPartner ||
          _isPairResyncDialogOpen ||
          _isSendingPairContinuation ||
          couple.outgoingContinuationInvite?.isPending == true ||
          couple.shouldAcquireDeckAfterContinuationInvite) {
        return;
      }
      _pairDeckLoadGeneration++;
      _stopPairLifecyclePolling();
      _stopPairMatchPolling();
      _stopPairRestartPolling();
      context.read<SwipeProvider>().clearPreparedDeck();
      context.read<PreSwipeProvider>().clearDraft();
      context.read<MatchProvider>().clearMatches();
      setState(() {
        _sessionResumeChoiceType = null;
        _showPairConnectionStep = false;
        _isOpeningPreSwipe = false;
        _pairDeckReadyAutoLoadEnabled = false;
        _isPairDeckReadyLoading = false;
      });
      await _showPairResyncDialog();
    } finally {
      _isHandlingSessionEnded = false;
    }
  }

  Future<void> _loadExistingBackendDeckOrStart() async {
    if (_pendingInvitationCode != null) return;
    if (_isWaitingForDepartedPartner) {
      await context.read<CoupleProvider>().handleAppResumed();
      return;
    }
    if (_isPreSwipeRouteActive) {
      debugPrint(
        '[AppFlow] startup resolution skipped reason=pre_filter_active',
      );
      return;
    }
    final AuthProvider authProvider = context.read<AuthProvider>();
    final requestVersion = authProvider.authBoundaryVersion;
    final invitationGeneration = _invitationGeneration;
    bool isCurrent() =>
        authProvider.isCurrentAuthBoundary(requestVersion) &&
        invitationGeneration == _invitationGeneration;
    if (!authProvider.profileSetupReady) {
      if (mounted && isCurrent()) {
        setState(() => _initialSessionError = ErrorMessages.profileNotReady);
      }
      return;
    }
    if (_isLoadingInitialSession) {
      return;
    }
    setState(() {
      _isLoadingInitialSession = true;
      _initialSessionError = null;
      _pairFilterUpdateRequired = false;
      _showPairConnectionStep = false;
      _sessionResumeChoiceType = null;
      _suppressPreviousChoiceAutoOpen = true;
      _pairDeckReadyAutoLoadEnabled = false;
      _isPairDeckReadyLoading = false;
      _lastPairDeckReadyLoadAttemptAt = null;
    });

    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    final String? userId = context.read<AuthProvider>().currentUser?.id;
    swipeProvider.setActiveUser(userId);

    debugPrint('[PageLoad] start page=Swipe reason=route');
    try {
      await coupleProvider
          .loadCouple(force: true)
          .timeout(const Duration(seconds: 15));
      if (!mounted || !isCurrent()) {
        return;
      }

      if (coupleProvider.error != null && !coupleProvider.hasCouple) {
        debugPrint(
          '[PageLoad] retry reason=missingSessionDuringRouteTransition page=Swipe',
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (!mounted || !isCurrent()) {
          return;
        }
        await coupleProvider
            .loadCouple(force: true)
            .timeout(const Duration(seconds: 15));
        if (!mounted || !isCurrent()) return;
        if (coupleProvider.error != null && !coupleProvider.hasCouple) {
          setState(() => _initialSessionError = coupleProvider.error);
          debugPrint(
            '[PageLoad] error page=Swipe error=${coupleProvider.error}',
          );
          return;
        }
      }

      final StartupRouteDecision decision = await _appFlow
          .resolveStartupRoute(swipeRepository: context.read<SwipeRepository>())
          .timeout(const Duration(seconds: 15));
      if (!mounted || !isCurrent()) {
        return;
      }
      if (_isPreSwipeRouteActive) {
        debugPrint('[AppFlow] startup result ignored reason=pre_filter_active');
        return;
      }

      swipeProvider.clearPreparedDeck();
      context.read<PreSwipeProvider>().clearDraft();
      _stopPairLifecyclePolling();
      _stopPairMatchPolling();
      _stopPairRestartPolling();
      context.read<MatchProvider>().clearMatches();
      setState(() {
        _showPairConnectionStep = false;
        _isPairRestartWaiting = false;
        _isPairRestartLoading = false;
        _pairRestartError = null;
      });

      _startupNotice = decision.notice;
      _resumeSessionId = decision.sessionId;
      if (decision.route == StartupRoute.sessionResumeChoice) {
        debugPrint('[AppFlow] startup resolved -> SessionResumeChoiceScreen');
        setState(() {
          _sessionResumeChoiceType = decision.previousMode == AppFlowMode.paired
              ? _SessionResumeChoiceType.paired
              : _SessionResumeChoiceType.solo;
        });
      } else if (decision.route == StartupRoute.pairConnection) {
        swipeProvider.setPairedMode();
        coupleProvider.startFilterStatePolling(reason: 'startup_pair_setup');
        setState(() => _showPairConnectionStep = true);
      } else {
        debugPrint('[AppFlow] startup resolved -> ModeSelection');
        swipeProvider.resetToModeSelection();
      }
      debugPrint(
        '[PageLoad] success page=Swipe items=${swipeProvider.deck.length}',
      );
    } catch (e) {
      debugPrint('[PageLoad] error page=Swipe error=${e.runtimeType}');
      if (mounted && isCurrent()) {
        setState(
          () => _initialSessionError =
              'We couldn’t load your swipe session. Please try again.',
        );
      }
    } finally {
      if (mounted && isCurrent()) {
        setState(() {
          _isLoadingInitialSession = false;
        });
      }
    }
  }

  Future<void> _continueActiveSession() async {
    final _SessionResumeChoiceType? choiceType = _sessionResumeChoiceType;
    if (choiceType == null) {
      return;
    }
    final auth = context.read<AuthProvider>();
    final authVersion = auth.authBoundaryVersion;
    try {
      final latest = await _appFlow.resolveStartupRoute(
        swipeRepository: context.read<SwipeRepository>(),
      );
      if (!mounted || !auth.isCurrentAuthBoundary(authVersion)) return;
      final expectedMode = choiceType == _SessionResumeChoiceType.solo
          ? AppFlowMode.solo
          : AppFlowMode.paired;
      if (latest.route != StartupRoute.sessionResumeChoice ||
          latest.previousMode != expectedMode ||
          (_resumeSessionId != null && latest.sessionId != _resumeSessionId)) {
        await _loadExistingBackendDeckOrStart();
        return;
      }
    } catch (_) {
      if (!mounted || !auth.isCurrentAuthBoundary(authVersion)) return;
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title: 'Could not check the previous session. Please try again.',
      );
      return;
    }
    setState(() => _pairFilterUpdateRequired = false);
    _suppressPreviousChoiceAutoOpen = false;
    if (choiceType == _SessionResumeChoiceType.solo) {
      setState(() => _sessionResumeChoiceType = null);
      debugPrint('[ResumeChoice] continue selected mode=solo');
      final CoupleProvider coupleProvider = context.read<CoupleProvider>();
      coupleProvider.beginSoloResumeIsolation();
      final SwipeProvider swipeProvider = context.read<SwipeProvider>();
      debugPrint(
        '[ResumeChoice] solo resume started session=${swipeProvider.activeSoloSessionId ?? 'backend_active'}',
      );
      final bool loaded = await swipeProvider.loadResumableSoloSession();
      if (!mounted) {
        return;
      }
      if (loaded) {
        debugPrint(
          '[ResumeChoice] solo resume loaded deckSize=${swipeProvider.deck.length} index=${swipeProvider.currentIndex} exhausted=${swipeProvider.isSoloSessionCompleted}',
        );
        debugPrint('[ResumeChoice] route=swipes mode=solo');
        setState(() {});
        return;
      }
      // Availability may change while this screen is open; resolve again.
      await _loadExistingBackendDeckOrStart();
      debugPrint(
        '[ResumeChoice] solo resume no longer available; resolved again',
      );
      return;
    }
    await _continuePairedSession();
  }

  Future<void> _continuePairedSession() async {
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    coupleProvider.endSoloResumeIsolation();
    swipeProvider.setPairedMode();
    debugPrint('[ResumeChoice] continue selected mode=pair');
    // A previous canonical deck is not sufficient authorization to resume a
    // Pair session. The partner must accept this continuation first.
    _pairDeckReadyAutoLoadEnabled = false;
    swipeProvider.clearPreparedDeck();
    context.read<MatchProvider>().setActiveCouple(
      coupleProvider.currentCouple?.id,
      sessionStateVersion: coupleProvider.sessionStateVersion,
    );
    _stopPairLifecyclePolling();
    _stopPairMatchPolling();
    debugPrint('[ResumeChoice] route=pair_continuation');
    await _sendPairContinuationInvite(coupleProvider);
  }

  Future<void> _sendPairContinuationInvite(
    CoupleProvider coupleProvider,
  ) async {
    if (_isSendingPairContinuation) return;
    final auth = context.read<AuthProvider>();
    final version = auth.authBoundaryVersion;
    _isSendingPairContinuation = true;
    try {
      final invitation = await coupleProvider.createContinueAsBeforeInvite();
      if (!mounted || !auth.isCurrentAuthBoundary(version)) {
        return;
      }
      if (invitation == null) {
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.error,
          title: coupleProvider.error ?? 'Could not invite your partner.',
        );
        _pairDeckReadyAutoLoadEnabled = false;
        setState(() {
          _sessionResumeChoiceType = _SessionResumeChoiceType.paired;
        });
        return;
      }
      _suppressPreviousChoiceAutoOpen = false;
      _pairDeckReadyAutoLoadEnabled = false;
      debugPrint(
        '[ResumeChoice] pair continuation invite sent id=${invitation.id}',
      );
      debugPrint('[ResumeChoice] waiting_for_partner');
      setState(() {
        _sessionResumeChoiceType = null;
        _isWaitingForDepartedPartner = false;
      });
      coupleProvider.startInvitationPolling(
        reason: 'session_resume_continue_pair',
      );
      _startPairLifecyclePolling();
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.success,
        title: 'Your invitation was sent.',
      );
      setState(() {});
    } finally {
      _isSendingPairContinuation = false;
    }
  }

  Widget _buildContinuationInviteWaiting(CoupleProvider coupleProvider) {
    return SwipeContinuationWaiting(
      onBack: () {
        final invitation = coupleProvider.outgoingContinuationInvite;
        if (invitation != null) {
          coupleProvider.hideInvitationLocally(invitation);
        }
        setState(() {
          _sessionResumeChoiceType = _SessionResumeChoiceType.paired;
          _pairDeckReadyAutoLoadEnabled = false;
        });
      },
    );
  }

  Future<void> _confirmPairFilterChange() async {
    debugPrint('[PairFilterChange] warning opened');
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text(context.tr('Change filters?')),
            content: Text(
              context.tr(
                'Changing filters will pause this deck for both of you. Your partner will also need to update their filters before you can continue swiping together.',
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(context.tr('Cancel')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(context.tr('Change filters')),
              ),
            ],
          ),
        ) ??
        false;
    if (!mounted || !confirmed) {
      return;
    }
    _suppressPreviousChoiceAutoOpen = false;
    _pairDeckReadyAutoLoadEnabled = true;
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    context.read<SwipeProvider>().setPairedMode();
    context.read<MatchProvider>().setActiveCouple(
      coupleProvider.currentCouple?.id,
      sessionStateVersion: coupleProvider.sessionStateVersion,
    );
    _startPairLifecyclePolling();
    _startPairMatchPolling();
    final bool started = await coupleProvider.startPairFilterChange();
    if (!mounted || !started) {
      return;
    }
    await _runPreSwipeFlow(
      origin: _PreSwipeFlowOrigin.filtersButton,
      commitPairFilterChange: true,
    );
  }

  Future<void> _showPartnerChangingFiltersDialog() async {
    final int generation =
        context.read<CoupleProvider>().currentCouple?.lifecycleGeneration ?? 0;
    if (!_shownPairFilterChangeInviteIds.add(generation.toString())) {
      return;
    }
    debugPrint(
      '[PairFilterChange] partner committed event=$generation generation=$generation',
    );
    final bool? updateFilters = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.tr('Partner changed filters')),
        content: Text(
          context.tr(
            'Your partner updated their filters. Change yours or confirm your current choices to prepare one shared deck.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Keep my filters')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('Update filters')),
          ),
        ],
      ),
    );
    if (!mounted || updateFilters == null) {
      return;
    }
    setState(() => _pairFilterUpdateRequired = false);
    _suppressPreviousChoiceAutoOpen = false;
    _pairDeckReadyAutoLoadEnabled = true;
    context.read<SwipeProvider>().clearPreparedDeck();
    context.read<CoupleProvider>().consumeOpenPairFilterChange();
    if (updateFilters) {
      await _runPreSwipeFlow(origin: _PreSwipeFlowOrigin.filtersButton);
    } else {
      try {
        await context.read<CoupleProvider>().confirmMyChoices();
        if (!mounted) {
          return;
        }
        await _loadCanonicalPairDeckAndShowSwipe(
          reason: 'partner_filters_kept',
        );
      } catch (_) {
        if (!mounted) {
          return;
        }
        setState(() => _pairFilterUpdateRequired = true);
        _shownPairFilterChangeInviteIds.remove(generation.toString());
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.error,
          title: 'Could not confirm filters. Please try again.',
        );
      }
    }
  }

  Future<void> _startNewFromActiveSession() async {
    final _SessionResumeChoiceType? choiceType = _sessionResumeChoiceType;
    if (choiceType == null) {
      return;
    }
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    debugPrint('[ResumeChoice] start_new selected');
    debugPrint('[ResumeChoice] abandoning active solo session');
    try {
      final Map<String, dynamic> result = await context
          .read<PendingOverlayController>()
          .run<Map<String, dynamic>>(
            message: 'Starting a new session...',
            operation: () async {
              final Map<String, dynamic> abandonResult = await context
                  .read<SwipeProvider>()
                  .abandonActiveSoloSession();
              if (choiceType == _SessionResumeChoiceType.paired) {
                if (coupleProvider.hasCouple) {
                  await coupleProvider.leaveCouple();
                  if (coupleProvider.error != null ||
                      coupleProvider.hasCouple) {
                    throw StateError(
                      coupleProvider.error ?? 'Pair session is still active.',
                    );
                  }
                }
              }
              return abandonResult;
            },
          );
      debugPrint(
        '[ResumeChoice] abandon solo result '
        'abandoned=${result['abandoned'] == true} '
        'session=${result['sessionId'] ?? 'none'}',
      );
    } catch (error) {
      debugPrint(
        '[ResumeChoice] abandon solo failed error=${error.runtimeType}',
      );
      if (!mounted) {
        return;
      }
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title:
            'Could not start a new session. Please check your connection and try again.',
      );
      return;
    }
    if (!mounted) {
      return;
    }
    await _clearActiveSessionAndShowModeSelection();
  }

  Future<LastFilterPreset?> _loadDeckEndPreset(bool isSoloMode) async {
    final String mode = isSoloMode ? 'solo' : 'paired';
    try {
      final dynamic data = await context
          .read<SwipeRepository>()
          .getLastFilterPreset(mode);
      if (!mounted) {
        return null;
      }
      final dynamic presetJson = data is Map<String, dynamic>
          ? data['preset']
          : null;
      if (presetJson is Map) {
        final LastFilterPreset preset = LastFilterPreset.fromJson(
          Map<String, dynamic>.from(presetJson),
        );
        if (kDebugMode) {
          final String? userId = context.read<AuthProvider>().currentUser?.id;
          final Couple? couple = context.read<CoupleProvider>().currentCouple;
          debugPrint(
            '[PreviousSetup] loaded mode=$mode userId=$userId pairKey=${couple?.members.join('_')} usedAt=${preset.usedAt.toIso8601String()}',
          );
        }
        return preset;
      }
      if (kDebugMode) {
        final Object? legacyAvailable = data is Map<String, dynamic>
            ? data['legacyPresetAvailable']
            : false;
        debugPrint(
          '[PreviousSetup] no preset for mode=$mode legacyAvailable=$legacyAvailable',
        );
      }
    } catch (e) {
      debugPrint(
        '[PreviousSetup] load failed mode=$mode error=${e.runtimeType}',
      );
    }
    return null;
  }

  Future<void> _restartFromInlineDeckEnd({required bool isSoloMode}) async {
    if (isSoloMode) {
      final SwipeProvider swipeProvider = context.read<SwipeProvider>();
      debugPrint(
        '[DeckEndFilter] start mode=solo exhausted=${swipeProvider.isDeckEmpty} hasActiveSession=${swipeProvider.hasActiveSoloSession}',
      );
      debugPrint('[DeckEndFilter] using createNewSoloSession=true');
      swipeProvider.clearPreparedDeck();
      context.read<PreSwipeProvider>().clearDraft();
      await _runSoloPreSwipeFlow();
      return;
    }

    await _requestPairRestart();
  }

  Future<void> _requestPairRestart() async {
    if (_isPairRestartLoading || _isPairRestartWaiting) {
      return;
    }
    setState(() {
      _isPairRestartLoading = true;
      _pairRestartError = null;
    });
    Map<String, dynamic>? status;
    try {
      status = await context
          .read<PendingOverlayController>()
          .run<Map<String, dynamic>?>(
            message: 'Restarting your deck...',
            operation: context.read<CoupleProvider>().requestDeckRestart,
          );
    } on TimeoutException {
      if (!mounted) {
        return;
      }
      setState(() {
        _isPairRestartLoading = false;
        _pairRestartError = 'Could not restart the pair session.';
      });
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _isPairRestartLoading = false);
    await _handlePairRestartStatus(status);
  }

  Future<void> _pollPairRestartStatus() async {
    if (!mounted) {
      return;
    }
    final isCurrent = _captureSessionScope();
    final Map<String, dynamic>? status = await context
        .read<CoupleProvider>()
        .getDeckRestartStatus();
    if (!isCurrent()) {
      return;
    }
    await _handlePairRestartStatus(status);
  }

  Future<void> _handlePairRestartStatus(Map<String, dynamic>? status) async {
    if (status == null) {
      setState(
        () => _pairRestartError =
            context.read<CoupleProvider>().error ??
            'Could not restart the pair session.',
      );
      return;
    }
    if (status['allRequested'] == true || status['status'] == 'ready') {
      _suppressPreviousChoiceAutoOpen = false;
      _pairDeckReadyAutoLoadEnabled = true;
      _stopPairRestartPolling();
      context.read<SwipeProvider>().clearPreparedDeck();
      context.read<PreSwipeProvider>().clearDraft();
      setState(() {
        _isPairRestartWaiting = false;
        _pairRestartError = null;
      });
      debugPrint(
        '[AppFlow] previousChoice open requested: origin=${_PreSwipeFlowOrigin.deckRestart.logName}',
      );
      await _runPreSwipeFlow(origin: _PreSwipeFlowOrigin.deckRestart);
      return;
    }
    setState(() {
      _isPairRestartWaiting = true;
      _pairRestartError = null;
    });
    _startPairRestartPolling();
  }

  void _startPairRestartPolling() {
    _polling.start(
      'restart',
      const Duration(seconds: 3),
      _pollPairRestartStatus,
    );
  }

  void _stopPairRestartPolling() {
    _polling.stop('restart');
  }

  Future<void> _clearActiveSessionAndShowModeSelection() async {
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    // Backend blockers were resolved above; only transient local routing and
    // deck state are cleared here before the explicit mode choice.
    swipeProvider.resetToModeSelection();
    context.read<PreSwipeProvider>().clearDraft();
    _stopPairMatchPolling();
    _stopPairRestartPolling();
    context.read<MatchProvider>().clearMatches();
    setState(() {
      _sessionResumeChoiceType = null;
      _isWaitingForDepartedPartner = false;
      _showPairConnectionStep = false;
      _isOpeningPreSwipe = false;
      _pairDeckReadyAutoLoadEnabled = false;
    });
    debugPrint('[ResumeChoice] route=mode_selection');
  }

  Future<void> _runSoloPreSwipeFlow({
    PreSwipeFilterIntent intent = PreSwipeFilterIntent.createNewSession,
  }) async {
    if (_isOpeningPreSwipe) {
      return;
    }
    _isOpeningPreSwipe = true;
    _isPreSwipeRouteActive = true;
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    final String? requestUserId = context.read<AuthProvider>().currentUser?.id;
    final String? requestSessionId = swipeProvider.activeSoloSessionId;
    swipeProvider.setActiveUser(requestUserId);
    final PreparedPoolResult? result = await Navigator.of(context)
        .push<PreparedPoolResult>(
          MaterialPageRoute<PreparedPoolResult>(
            fullscreenDialog: true,
            builder: (_) => PreSwipeFilterScreen(mode: 'solo', intent: intent),
          ),
        );
    _isPreSwipeRouteActive = false;
    if (!mounted) {
      _isOpeningPreSwipe = false;
      return;
    }
    final bool staleContext =
        context.read<AuthProvider>().currentUser?.id != requestUserId ||
        !swipeProvider.isSoloMode ||
        swipeProvider.activeSoloSessionId != requestSessionId;
    if (result?.status == PreparedDeckStatus.cancelled || staleContext) {
      debugPrint(
        '[SwipesScreen] ignored prepared deck reason='
        '${result?.status == PreparedDeckStatus.cancelled ? 'cancelled' : 'stale_context'}',
      );
    } else if (result != null && result.dishes.isNotEmpty) {
      _resetSwipeStackController();
      _stopPairLifecyclePolling();
      _stopPairMatchPolling();
      context.read<MatchProvider>().setSoloSession(
        swipeProvider.activeSoloSessionId,
      );
      swipeProvider.applyPreparedDeck(
        result.dishes,
        preparedDeckMeta: result.preparedDeckMeta,
      );
    }
    if (mounted) {
      setState(() => _isOpeningPreSwipe = false);
    } else {
      _isOpeningPreSwipe = false;
    }
  }

  Future<void> _runPreSwipeFlow({
    required _PreSwipeFlowOrigin origin,
    bool commitPairFilterChange = false,
  }) async {
    debugPrint(
      '[AppFlow] _runPreSwipeFlow requested: origin=${origin.logName}',
    );
    debugPrint(
      '[PairFlow] previousChoice opened origin=${origin.logName} session=${context.read<CoupleProvider>().currentCouple?.id ?? 'none'} generation=${context.read<CoupleProvider>().currentCouple?.lifecycleGeneration ?? 0}',
    );
    if (_isOpeningPreSwipe) {
      return;
    }

    _isOpeningPreSwipe = true;
    _isPreSwipeRouteActive = true;
    _pairDeckReadyAutoLoadEnabled = true;
    final CoupleProvider currentCoupleProvider = context.read<CoupleProvider>();
    if (!currentCoupleProvider.hasCouple || !currentCoupleProvider.hasPartner) {
      _isOpeningPreSwipe = false;
      _isPreSwipeRouteActive = false;
      if (mounted) {
        setState(() {
          _showPairConnectionStep = true;
          _isOpeningPreSwipe = false;
        });
      }
      return;
    }
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    final String? userId = context.read<AuthProvider>().currentUser?.id;
    final String? requestSessionId = currentCoupleProvider.currentCouple?.id;
    final int requestSessionGeneration =
        currentCoupleProvider.currentCouple?.lifecycleGeneration ?? 0;
    swipeProvider.setActiveUser(userId);

    final PreparedPoolResult? result = await Navigator.of(context)
        .push<PreparedPoolResult>(
          MaterialPageRoute<PreparedPoolResult>(
            fullscreenDialog: true,
            builder: (_) => PreSwipeFilterScreen(
              mode: 'paired',
              commitPairFilterChange: commitPairFilterChange,
            ),
          ),
        );
    _isPreSwipeRouteActive = false;

    if (!mounted) {
      _isOpeningPreSwipe = false;
      return;
    }

    final CoupleProvider resultCoupleProvider =
        _coupleProvider ?? context.read<CoupleProvider>();
    final bool staleContext =
        context.read<AuthProvider>().currentUser?.id != userId ||
        swipeProvider.isSoloMode ||
        resultCoupleProvider.currentCouple?.id != requestSessionId ||
        (resultCoupleProvider.currentCouple?.lifecycleGeneration ?? 0) !=
            requestSessionGeneration;
    if (result?.status == PreparedDeckStatus.cancelled || staleContext) {
      debugPrint(
        '[SwipesScreen] ignored prepared deck reason='
        '${result?.status == PreparedDeckStatus.cancelled ? 'cancelled' : 'stale_context'}',
      );
      _isOpeningPreSwipe = false;
      _pairDeckReadyAutoLoadEnabled = false;
      setState(() {});
      return;
    }

    (_coupleProvider ?? context.read<CoupleProvider>()).startFilterStatePolling(
      reason: 'swipes_resumed_after_pre_swipe',
    );

    if (result == null) {
      final CoupleProvider coupleProvider =
          _coupleProvider ?? context.read<CoupleProvider>();
      if (!swipeProvider.isSoloMode) {
        if (coupleProvider.bothConfirmed) {
          await _loadCanonicalPairDeckAndShowSwipe(
            reason: 'pre_swipe_closed_after_pair_ready',
          );
        } else {
          debugPrint(
            '[PairDeck] pre-swipe closed before both confirmed; staying in waiting state',
          );
        }
      } else if (!swipeProvider.hasPreparedDeck &&
          (!coupleProvider.hasCouple || coupleProvider.bothConfirmed)) {
        await swipeProvider.loadDeck();
      }
      if (mounted) {
        setState(() => _isOpeningPreSwipe = false);
      } else {
        _isOpeningPreSwipe = false;
      }
      return;
    }

    if (result.dishes.isEmpty) {
      final CoupleProvider coupleProvider =
          _coupleProvider ?? context.read<CoupleProvider>();
      if (!swipeProvider.isSoloMode) {
        if (coupleProvider.bothConfirmed) {
          await _loadCanonicalPairDeckAndShowSwipe(
            reason: 'empty_pre_swipe_result_after_pair_ready',
          );
        } else {
          debugPrint(
            '[PairDeck] empty pre-swipe result before both confirmed; no local Pair deck applied',
          );
        }
      } else {
        swipeProvider.applyPreparedDeck(<Dish>[]);
      }
      if (mounted) {
        setState(() => _isOpeningPreSwipe = false);
      } else {
        _isOpeningPreSwipe = false;
      }
      return;
    }

    resultCoupleProvider.stopInvitationPolling(reason: 'pair_deck_transition');
    swipeProvider.applyPreparedDeck(
      result.dishes,
      seenDishIds: result.seenDishIds,
      preparedDeckMeta: result.preparedDeckMeta,
    );
    debugPrint(
      '[PairDeck] canonical deck loaded session=${(_coupleProvider ?? context.read<CoupleProvider>()).currentCouple?.id ?? 'none'} generation=${result.preparedDeckMeta?.filtersHash ?? (_coupleProvider ?? context.read<CoupleProvider>()).currentCouple?.lifecycleGeneration ?? 0} size=${result.dishes.length}',
    );
    _clearStalePairDeckSetupState(reason: 'pre_swipe_result_ready');
    _startPairLifecyclePolling();
    _startPairMatchPolling();
    _resetSwipeStackController();

    final String? waitingMessage = _partnerWaitingMessage(
      coupleProvider: _coupleProvider ?? context.read<CoupleProvider>(),
      deckMeta: result.preparedDeckMeta ?? swipeProvider.preparedDeckMeta,
    );
    if (waitingMessage != null) {
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.info,
        title: waitingMessage,
      );
    }

    if (mounted) {
      setState(() => _isOpeningPreSwipe = false);
    } else {
      _isOpeningPreSwipe = false;
    }
  }

  void _preloadVisibleDishImages(SwipeProvider provider) {
    if (!mounted || provider.deck.isEmpty) {
      return;
    }

    final int start = provider.currentIndex;
    final int end = start + 3 < provider.deck.length
        ? start + 3
        : provider.deck.length - 1;
    for (int index = start; index <= end; index += 1) {
      final String optimizedUrl = ImageUtils.getImageUrl(
        provider.deck[index].imageUrl,
        usage: ImageUsage.swipeCard,
      );
      if (optimizedUrl.isEmpty ||
          !CloudinaryImageUrl.isNetworkUrl(optimizedUrl) ||
          _failedPreloads.contains(optimizedUrl) ||
          !_preloadedImageUrls.add(optimizedUrl)) {
        continue;
      }
      unawaited(_precacheDish(optimizedUrl));
    }

    if (_preloadedImageUrls.length > 24) {
      _preloadedImageUrls.removeWhere(
        (String url) => !provider.deck
            .skip(provider.currentIndex)
            .take(8)
            .any(
              (Dish dish) =>
                  ImageUtils.getImageUrl(
                    dish.imageUrl,
                    usage: ImageUsage.swipeCard,
                  ) ==
                  url,
            ),
      );
    }
  }

  Future<void> _precacheDish(String url) async {
    final authVersion = _loadedAuthBoundaryVersion;
    final loaded = await tryPrecacheImage(context, foodImageProvider(url));
    if (!mounted || loaded || authVersion != _loadedAuthBoundaryVersion) return;
    if (_preloadedImageUrls.remove(url)) {
      // Avoid issuing another request on every poll while offline.
      if (_failedPreloads.length >= 24) {
        _failedPreloads.remove(_failedPreloads.first);
      }
      _failedPreloads.add(url);
    }
  }

  String? _partnerWaitingMessage({
    required CoupleProvider coupleProvider,
    PreparedDeckMeta? deckMeta,
  }) {
    if (!coupleProvider.hasCouple) {
      return null;
    }
    if (deckMeta?.bothConfirmed == true ||
        deckMeta?.usedPartnerChoices == true) {
      return null;
    }
    if (coupleProvider.bothConfirmed) {
      return null;
    }

    final partnerChoices = coupleProvider.partnerChoices;
    if (partnerChoices == null || !partnerChoices.confirmed) {
      return 'Waiting for your partner to finish filters.';
    }
    return null;
  }

  void _showSessionSettingsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SessionSettingsSheet(
        onOpenPairSetup: () {
          setState(() => _showPairConnectionStep = true);
        },
        onStartSoloSetup: () {
          setState(() => _showPairConnectionStep = false);
          _appFlow.logModeSelection(AppFlowMode.solo);
          _runSoloPreSwipeFlow();
        },
      ),
    );
  }

  void _startPairLifecyclePolling() {
    _polling.start('lifecycle', const Duration(seconds: 3), _pollPairLifecycle);
    unawaited(_polling.run('lifecycle', _pollPairLifecycle));
  }

  void _stopPairLifecyclePolling() {
    _polling.stop('lifecycle');
  }

  Future<void> _pollPairLifecycle() async {
    if (!mounted || context.read<SwipeProvider>().isSoloMode) {
      return;
    }
    final isCurrent = _captureSessionScope();
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    await coupleProvider.loadCouple(force: true);
    if (!isCurrent()) {
      return;
    }
    if (coupleProvider.needsPairResync) {
      debugPrint('[PairLifecycle] poll -> needs_resync detected');
      await _handlePairNeedsResync();
    }
  }

  void _startPairMatchPolling() {
    _polling.stop('matches');
    _polling.start('matches', const Duration(seconds: 3), _pollForPairMatches);
    unawaited(_pollForPairMatches(seedOnly: true));
  }

  void _stopPairMatchPolling() {
    _polling.stop('matches');
    _stopPairMatchBurstPolling();
  }

  void _startPairMatchBurstPolling() {
    if (!mounted || context.read<SwipeProvider>().isSoloMode) {
      return;
    }
    _pairMatchBurstUntil = DateTime.now().add(const Duration(seconds: 9));
    _polling.start('burst', const Duration(milliseconds: 1800), () async {
      final DateTime? burstUntil = _pairMatchBurstUntil;
      if (!mounted ||
          context.read<SwipeProvider>().isSoloMode ||
          burstUntil == null ||
          DateTime.now().isAfter(burstUntil)) {
        _stopPairMatchBurstPolling();
        return;
      }
      await _pollForPairMatches();
    });
    unawaited(_pollForPairMatches());
  }

  void _stopPairMatchBurstPolling() {
    _polling.stop('burst');
    _pairMatchBurstUntil = null;
  }

  Future<void> _pollForPairMatches({bool seedOnly = false}) =>
      _polling.run('match-request', () => _syncPairMatches(seedOnly: seedOnly));

  Future<void> _syncPairMatches({bool seedOnly = false}) async {
    if (!mounted) {
      return;
    }
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    if (swipeProvider.isSoloMode) {
      return;
    }
    final int authVersion = context.read<AuthProvider>().authBoundaryVersion;
    final String? coupleId = context.read<CoupleProvider>().currentCouple?.id;
    final List<MatchItem> newMatches = await context
        .read<MatchProvider>()
        .syncPairedMatchesForNotifications(seedOnly: seedOnly);
    if (!mounted ||
        seedOnly ||
        newMatches.isEmpty ||
        swipeProvider.isSoloMode) {
      return;
    }
    if (context.read<AuthProvider>().authBoundaryVersion != authVersion ||
        context.read<CoupleProvider>().currentCouple?.id != coupleId) {
      return;
    }
    _showMatchNotification(context.displayDish(newMatches.first.dish).name);
  }

  void _showMatchNotification(String? dishName) {
    _dismissMatchNotification();
    final OverlayState overlay = Overlay.of(context);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (BuildContext overlayContext) => MatchNotificationOverlay(
        dishName: dishName,
        onDismiss: _dismissMatchNotification,
        onView: () {
          if (mounted) {
            context.go('/matches');
          }
        },
      ),
    );
    _matchNotificationEntry = entry;
    overlay.insert(entry);
  }

  void _dismissMatchNotification() {
    _matchNotificationEntry?.remove();
    _matchNotificationEntry = null;
  }

  void _resetSwipeStackController() {
    _isSwipeTransitionActive = false;
    _swipeStackKey.currentState?.resetInteractionState();
  }

  Future<void> _handleSwipe(SwipeDirection direction) async {
    final SwipeProvider swipeProvider = context.read<SwipeProvider>();
    final swipedDish = swipeProvider.currentDish;
    final bool wasSoloMode = swipeProvider.isSoloMode;
    final String? soloSessionId = swipeProvider.activeSoloSessionId;

    final int authVersion = context.read<AuthProvider>().authBoundaryVersion;
    final String? coupleId = context.read<CoupleProvider>().currentCouple?.id;
    Future<dynamic> swipeAction;
    if (direction == SwipeDirection.right) {
      swipeAction = swipeProvider.like();
    } else if (direction == SwipeDirection.left) {
      swipeAction = swipeProvider.dislike();
    } else {
      return;
    }

    await swipeAction.then((dynamic result) {
      if (!mounted) {
        return;
      }
      if (context.read<AuthProvider>().authBoundaryVersion != authVersion ||
          swipeProvider.isSoloMode != wasSoloMode ||
          (wasSoloMode
              ? swipeProvider.activeSoloSessionId != soloSessionId
              : context.read<CoupleProvider>().currentCouple?.id != coupleId)) {
        return;
      }
      if (result == null &&
          swipeProvider.error != null &&
          swipeProvider.currentDish?.id == swipedDish?.id) {
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.error,
          title: swipeProvider.error!,
        );
      }
      final Map<String, dynamic>? swipeData = result is Map<String, dynamic>
          ? (result['swipe'] as Map<String, dynamic>?)
          : null;
      final String? backendDirection = swipeData != null
          ? swipeData['direction']?.toString()
          : null;
      final bool createdMatch =
          direction == SwipeDirection.right &&
          (backendDirection == null || backendDirection == 'like') &&
          swipeData != null &&
          swipeData['matchCreated'] == true;
      if (createdMatch && swipedDish != null) {
        if (wasSoloMode) {
          final String? sessionId = soloSessionId;
          if (sessionId == null) {
            return;
          }
          final MatchProvider matchProvider = context.read<MatchProvider>();
          if (!matchProvider.isSoloMode ||
              matchProvider.activeSoloSessionId != sessionId) {
            matchProvider.setSoloSession(sessionId);
          }
          final String? matchId = result['swipe']?['matchId']?.toString();
          if (matchId != null && matchId.isNotEmpty) {
            matchProvider.recordSoloMatchFromSwipe(
              dish: swipedDish,
              sessionId: sessionId,
              eventId: matchId,
            );
          }
          return;
        }
        final String? matchId = result['swipe']?['matchId']?.toString();
        if (matchId != null && matchId.isNotEmpty) {
          context.read<MatchProvider>().markMatchSeen(matchId);
        }
        context.push('/match-overlay', extra: swipedDish);
        return;
      }
      if (!wasSoloMode && result != null) {
        _startPairMatchBurstPolling();
      }
    });
  }

  Future<void> _handleLike() => _runButtonSwipe(SwipeDirection.right);

  Future<void> _handleDislike() => _runButtonSwipe(SwipeDirection.left);

  Future<void> _runButtonSwipe(SwipeDirection direction) =>
      _cardActions.run(() async {
        final stack = _swipeStackKey.currentState;
        if (stack == null) {
          return;
        }
        if (direction == SwipeDirection.right) {
          await stack.swipeRightFromButton();
        } else {
          await stack.swipeLeftFromButton();
        }
      });

  Future<void> _handleBack(SwipeProvider provider) => _cardActions.run(
    () async {
      if (!provider.canUndo) {
        return;
      }
      final int authVersion = context.read<AuthProvider>().authBoundaryVersion;
      final String? undoDishId = provider.lastSwipedDish?.id;
      final SwipeDirection? undoDirection =
          switch (provider.lastSwipedDirection) {
            'like' => SwipeDirection.right,
            'dislike' => SwipeDirection.left,
            _ => null,
          };
      final stack = _swipeStackKey.currentState;
      final animation = undoDishId != null && undoDirection != null
          ? stack?.playUndoReturnAnimation(direction: undoDirection)
          : null;
      await provider.undo();
      if (!mounted ||
          context.read<AuthProvider>().authBoundaryVersion != authVersion) {
        return;
      }
      if (undoDishId == null ||
          undoDirection == null ||
          provider.currentDish?.id != undoDishId) {
        stack?.resetInteractionState();
      }
      if (animation != null) await animation;
    },
  );

  bool Function() _captureSessionScope() {
    final authVersion = context.read<AuthProvider>().authBoundaryVersion;
    final swipes = context.read<SwipeProvider>();
    final solo = swipes.isSoloMode;
    final soloId = swipes.activeSoloSessionId;
    final couple = context.read<CoupleProvider>();
    final pairId = couple.currentCouple?.id;
    final generation = couple.currentCouple?.lifecycleGeneration;
    return () =>
        mounted &&
        context.read<AuthProvider>().authBoundaryVersion == authVersion &&
        swipes.isSoloMode == solo &&
        swipes.activeSoloSessionId == soloId &&
        couple.currentCouple?.id == pairId &&
        couple.currentCouple?.lifecycleGeneration == generation;
  }

  void _scheduleEffect(String key, VoidCallback effect) {
    final isCurrent = _captureSessionScope();
    _effects.schedule(key, () {
      if (isCurrent()) effect();
    });
  }

  bool _schedulePairFlowEffects(
    CoupleProvider inviteCoupleProvider,
    SwipeProvider provider,
  ) {
    _syncPairFilterChangeDialogMarkers(inviteCoupleProvider);
    if (inviteCoupleProvider.needsPairFilterChange &&
        !provider.isSoloMode &&
        _sessionResumeChoiceType == null &&
        !_suppressPreviousChoiceAutoOpen &&
        !_isOpeningPreSwipe) {
      _scheduleEffect('filter-change', () {
        if (mounted) {
          unawaited(_showPartnerChangingFiltersDialog());
        }
      });
    }
    if (inviteCoupleProvider.needsPairResync && !_isOpeningPreSwipe) {
      final int versionAtSchedule = context
          .read<AuthProvider>()
          .authBoundaryVersion;
      _scheduleEffect('resync', () {
        if (!mounted) {
          return;
        }
        if (context.read<AuthProvider>().authBoundaryVersion !=
            versionAtSchedule) {
          return;
        }
        unawaited(_handlePairNeedsResync());
      });
    }
    if (inviteCoupleProvider.shouldOpenPreviousChoiceAfterInvite &&
        !_isOpeningPreSwipe) {
      final int versionAtSchedule = context
          .read<AuthProvider>()
          .authBoundaryVersion;
      _scheduleEffect('previous-choice', () {
        if (!mounted) {
          return;
        }
        if (context.read<AuthProvider>().authBoundaryVersion !=
            versionAtSchedule) {
          return;
        }
        final CoupleProvider coupleProvider = context.read<CoupleProvider>();
        if (_suppressPreviousChoiceAutoOpen &&
            !coupleProvider.previousChoiceAfterInviteWasUserAccepted) {
          coupleProvider.consumeOpenPreviousChoiceAfterInvite();
          debugPrint(
            '[AppFlow] authBoundary -> blocked previous choice auto-open',
          );
          return;
        }
        if (coupleProvider.consumeOpenPreviousChoiceAfterInvite()) {
          debugPrint(
            '[AppFlow] previousChoice open requested: origin=${_PreSwipeFlowOrigin.pairInvitationAccepted.logName}',
          );
          _runPreSwipeFlow(origin: _PreSwipeFlowOrigin.pairInvitationAccepted);
        }
      });
    }

    if (inviteCoupleProvider.shouldAcquireDeckAfterContinuationInvite &&
        !inviteCoupleProvider.continuationSuppressedForSoloResume &&
        !provider.isSoloMode &&
        !_isOpeningPreSwipe &&
        !_isPairDeckReadyLoading) {
      final int versionAtSchedule = context
          .read<AuthProvider>()
          .authBoundaryVersion;
      _scheduleEffect('continuation-deck', () {
        if (!mounted ||
            context.read<AuthProvider>().authBoundaryVersion !=
                versionAtSchedule) {
          return;
        }
        final CoupleProvider coupleProvider = context.read<CoupleProvider>();
        final PairContinuationFlowOrigin origin = coupleProvider
            .consumeContinuationDeckAcquisition();
        if (origin == PairContinuationFlowOrigin.none) {
          return;
        }
        debugPrint(
          '[PairDeck] continuation accepted; acquiring canonical deck',
        );
        _sessionResumeChoiceType = null;
        _isWaitingForDepartedPartner = false;
        _showPairConnectionStep = false;
        _suppressPreviousChoiceAutoOpen = true;
        _pairDeckReadyAutoLoadEnabled = true;
        provider.setPairedMode();
        setState(() {});
        unawaited(
          _loadCanonicalPairDeckAndShowSwipe(
            reason: 'continuation_invite_${origin.name}',
          ),
        );
      });
      return true;
    }

    if (inviteCoupleProvider.shouldReturnToResumeAfterContinuationDeclined) {
      _scheduleEffect('continuation-declined', () {
        if (!mounted) {
          return;
        }
        final CoupleProvider coupleProvider = context.read<CoupleProvider>();
        if (!coupleProvider.consumeReturnToResumeAfterContinuationDeclined()) {
          return;
        }
        _pairDeckReadyAutoLoadEnabled = false;
        setState(() {
          _sessionResumeChoiceType = _SessionResumeChoiceType.paired;
        });
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.info,
          title: 'Your partner declined the invitation.',
        );
      });
    }

    return false;
  }

  void _openFilters() {
    _appFlow.logFiltersButton();
    _suppressPreviousChoiceAutoOpen = false;
    if (context.read<SwipeProvider>().isSoloMode) {
      _runSoloPreSwipeFlow(
        intent: PreSwipeFilterIntent.updateActiveSoloSession,
      );
    } else {
      _pairDeckReadyAutoLoadEnabled = true;
      unawaited(_confirmPairFilterChange());
    }
  }

  Widget _buildPairConnectionStep({String? initialCode}) {
    return PairConnectionStepScreen(
      initialCode: initialCode,
      onBack: () {
        if (_pendingInvitationCode != null) {
          _pendingInvitationCode = null;
          context.go('/swipes');
        }
        _appFlow.logCloseX();
        unawaited(_clearActiveSessionAndShowModeSelection());
      },
      onPairConnected: () async {
        if (!mounted) {
          return;
        }
        if (_pendingInvitationCode != null) {
          _pendingInvitationCode = null;
          context.go('/swipes');
        }
        context.read<CoupleProvider>().endSoloResumeIsolation();
        context.read<SwipeProvider>().setPairedMode();
        _sessionResumeChoiceType = null;
        _suppressPreviousChoiceAutoOpen = false;
        _pairDeckReadyAutoLoadEnabled = true;
        setState(() => _showPairConnectionStep = false);
        _appFlow.logInviteAccepted();
        debugPrint(
          '[AppFlow] previousChoice open requested: origin=${_PreSwipeFlowOrigin.pairConnectionReady.logName}',
        );
        await _runPreSwipeFlow(origin: _PreSwipeFlowOrigin.pairConnectionReady);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasCouple = context.select<CoupleProvider, bool>(
      (CoupleProvider p) => p.hasCouple,
    );
    final bool bothConfirmed = context.select<CoupleProvider, bool>(
      (CoupleProvider p) => p.bothConfirmed,
    );
    final bool hasPartner = context.select<CoupleProvider, bool>(
      (CoupleProvider p) => p.hasPartner,
    );
    final bool isMyChoicesConfirmed = context.select<CoupleProvider, bool>(
      (CoupleProvider p) => p.isMyChoicesConfirmed,
    );
    final bool isSoloMode = context.select<SwipeProvider, bool>(
      (SwipeProvider p) => p.isSoloMode,
    );
    final bool deckIsEmpty = context.select<SwipeProvider, bool>(
      (SwipeProvider p) => p.deck.isEmpty,
    );
    final bool hasCurrentDeckCard = context.select<SwipeProvider, bool>(
      (SwipeProvider p) => p.deck.isNotEmpty && !p.isDeckEmpty,
    );
    final bool showSessionResumeChoice =
        !_isLoadingInitialSession && _sessionResumeChoiceType != null;
    final bool showModeSelection =
        !_isLoadingInitialSession &&
        _sessionResumeChoiceType == null &&
        !hasCouple &&
        !isSoloMode &&
        deckIsEmpty &&
        !_showPairConnectionStep;
    final bool showPairConnection =
        !_isLoadingInitialSession &&
        _sessionResumeChoiceType == null &&
        (_showPairConnectionStep || (hasCouple && !hasPartner && !isSoloMode));
    final bool showHeaderActions =
        _pendingInvitationCode == null &&
        hasCurrentDeckCard &&
        !showSessionResumeChoice &&
        !showModeSelection &&
        !showPairConnection &&
        !_isOpeningPreSwipe;
    final FoodMatchThemeColors colors = context.fmColors;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            if (showHeaderActions)
              SwipeSessionHeader(
                onSession: () => _showSessionSettingsSheet(context),
                onFilters: _openFilters,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 10, right: 10, bottom: 13),
                child: Consumer<SwipeProvider>(
                  builder: (BuildContext context, SwipeProvider provider, _) {
                    if (_pendingInvitationCode != null) {
                      return _buildPairConnectionStep(
                        initialCode: _pendingInvitationCode,
                      );
                    }
                    final CoupleProvider inviteCoupleProvider = context
                        .watch<CoupleProvider>();
                    if (_schedulePairFlowEffects(
                      inviteCoupleProvider,
                      provider,
                    )) {
                      return const ShimmerCard();
                    }

                    if (_isLoadingInitialSession) {
                      return const ShimmerCard();
                    }

                    if (_initialSessionError != null) {
                      return ErrorState(
                        message: _initialSessionError!,
                        onRetry: _loadExistingBackendDeckOrStart,
                      );
                    }

                    if (!provider.isSoloMode &&
                        (_isWaitingForDepartedPartner ||
                            inviteCoupleProvider.isWaitingForPartnerReturn)) {
                      return SwipeContinuationWaiting(
                        onBack: () => unawaited(_showPairResyncDialog()),
                      );
                    }

                    final outgoingInvite =
                        inviteCoupleProvider.outgoingContinuationInvite;
                    if (outgoingInvite != null &&
                        outgoingInvite.isPending &&
                        !provider.isSoloMode) {
                      return _buildContinuationInviteWaiting(
                        inviteCoupleProvider,
                      );
                    }

                    final bool shouldLoadCanonicalPairDeck =
                        !provider.isSoloMode &&
                        hasCouple &&
                        hasPartner &&
                        bothConfirmed &&
                        _pairDeckReadyAutoLoadEnabled &&
                        provider.deck.isEmpty &&
                        (_lastPairDeckReadyLoadAttemptAt == null ||
                            DateTime.now().difference(
                                  _lastPairDeckReadyLoadAttemptAt!,
                                ) >
                                const Duration(seconds: 2));
                    if (shouldLoadCanonicalPairDeck) {
                      _scheduleEffect('canonical-deck', () {
                        if (mounted) {
                          unawaited(
                            _loadCanonicalPairDeckAndShowSwipe(
                              reason: 'both_confirmed_waiting_poll',
                            ),
                          );
                        }
                      });
                      return const ShimmerCard();
                    }

                    if (showSessionResumeChoice) {
                      final _SessionResumeChoiceType choiceType =
                          _sessionResumeChoiceType!;
                      final bool soloContext =
                          choiceType == _SessionResumeChoiceType.solo;
                      final CoupleMemberProfile? partner =
                          resolvePartnerProfile(
                            couple: context
                                .read<CoupleProvider>()
                                .currentCouple,
                            currentUserId: context
                                .read<AuthProvider>()
                                .currentUser
                                ?.id,
                          );
                      return SessionResumeChoiceScreen(
                        isSoloMode: soloContext,
                        partner: partner,
                        onLoadPreviousSetup: () =>
                            _loadDeckEndPreset(soloContext),
                        onUsePreviousFilter: (_) => _continueActiveSession(),
                        onStartNew: _startNewFromActiveSession,
                      );
                    }

                    if (showModeSelection) {
                      return SwipeModeSelectionScreen(
                        notice: _startupNotice,
                        onSolo: () {
                          context
                              .read<CoupleProvider>()
                              .beginSoloResumeIsolation();
                          _appFlow.logModeSelection(AppFlowMode.solo);
                          _suppressPreviousChoiceAutoOpen = false;
                          setState(() => _showPairConnectionStep = false);
                          _runSoloPreSwipeFlow();
                        },
                        onPairUp: () {
                          context
                              .read<CoupleProvider>()
                              .endSoloResumeIsolation();
                          _appFlow.logModeSelection(AppFlowMode.paired);
                          _suppressPreviousChoiceAutoOpen = false;
                          // Pair setup must not acquire a deck until the user
                          // explicitly creates or joins a session.
                          _pairDeckReadyAutoLoadEnabled = false;
                          context.read<SwipeProvider>().setPairedMode();
                          context.read<MatchProvider>().clearMatches();
                          setState(() => _showPairConnectionStep = true);
                        },
                      );
                    }

                    if (showPairConnection) {
                      if (provider.hasPreparedDeck ||
                          provider.deck.isNotEmpty) {
                        _scheduleEffect('clear-connection-deck', () {
                          if (mounted) {
                            provider.clearPreparedDeck();
                          }
                        });
                      }
                      return _buildPairConnectionStep();
                    }

                    if (hasCouple &&
                        hasPartner &&
                        !bothConfirmed &&
                        !provider.isSoloMode) {
                      if (provider.hasPreparedDeck ||
                          provider.deck.isNotEmpty) {
                        _scheduleEffect('clear-unconfirmed-deck', () {
                          if (mounted) {
                            provider.clearPreparedDeck();
                          }
                        });
                      }
                      return EmptyState(
                        icon: Icons.hourglass_empty,
                        title: isMyChoicesConfirmed
                            ? 'Waiting for your partner...'
                            : 'Complete your filters to prepare your shared deck.',
                        subtitle: isMyChoicesConfirmed
                            ? 'Your choices are saved. We’ll start swiping when your partner finishes their filters.'
                            : 'Your shared deck will be ready after both of you confirm filters.',
                        buttonText: 'Filters',
                        onButtonPressed: _openFilters,
                      );
                    }

                    if (_pairFilterUpdateRequired && !provider.isSoloMode) {
                      return EmptyState(
                        icon: Icons.tune,
                        title: 'Update filters required',
                        subtitle:
                            'Your partner changed their filters. Update yours to continue swiping together.',
                        buttonText: 'Update filters',
                        onButtonPressed: () {
                          setState(() => _pairFilterUpdateRequired = false);
                          context.read<SwipeProvider>().clearPreparedDeck();
                          context
                              .read<CoupleProvider>()
                              .consumeOpenPairFilterChange();
                          _runPreSwipeFlow(
                            origin: _PreSwipeFlowOrigin.filtersButton,
                          );
                        },
                      );
                    }

                    if (_isPairDeckReadyLoading && !provider.isSoloMode) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const FoodMatchLoader(size: 150),
                              const SizedBox(height: 16),
                              Text(
                                context.tr('Preparing your shared deck'),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                context.tr(
                                  'We’re matching your filters. This may take a moment.',
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    if (provider.isLoading) {
                      return const ShimmerCard();
                    }

                    if (provider.error != null && provider.deck.isEmpty) {
                      return ErrorState(
                        message: provider.error!,
                        onRetry: provider.isSoloMode
                            ? provider.loadDeck
                            : () => _loadCanonicalPairDeckAndShowSwipe(
                                reason: 'pair_deck_error_retry',
                              ),
                      );
                    }

                    if (provider.isSoloMode &&
                        provider.activeSoloSessionId != null &&
                        provider.deck.isEmpty) {
                      return EmptyState(
                        icon: Icons.restaurant_menu,
                        title: 'No dishes found',
                        subtitle:
                            'No dishes found for these filters. Try changing your choices.',
                        buttonText: 'Change filters',
                        onButtonPressed: () => _runSoloPreSwipeFlow(
                          intent: PreSwipeFilterIntent.updateActiveSoloSession,
                        ),
                      );
                    }

                    _preloadVisibleDishImages(provider);

                    final bool allowDeckEnd =
                        provider.deck.isNotEmpty &&
                        provider.isDeckEmpty &&
                        !provider.isSendingSwipe &&
                        !_isSwipeTransitionActive &&
                        !_isPairDeckReadyLoading &&
                        !_isOpeningPreSwipe &&
                        _sessionResumeChoiceType == null &&
                        !(hasCouple &&
                            hasPartner &&
                            !bothConfirmed &&
                            !provider.isSoloMode) &&
                        provider.error == null;
                    debugPrint(
                      '[DeckEnd] render check mode=${provider.currentSwipeMode} deckSize=${provider.deck.length} index=${provider.currentIndex} loaded=${provider.deck.isNotEmpty} exhausted=${provider.isDeckEmpty} allowed=$allowDeckEnd reason=${allowDeckEnd ? 'deck_exhausted' : 'not_current_exhausted_deck'}',
                    );
                    if (allowDeckEnd) {
                      final bool soloContext = provider.isSoloMode;
                      return InlineDeckEndRestartCard(
                        isWaitingForPartner:
                            !soloContext && _isPairRestartWaiting,
                        isLoading: !soloContext && _isPairRestartLoading,
                        errorMessage: _pairRestartError,
                        onRestart: () =>
                            _restartFromInlineDeckEnd(isSoloMode: soloContext),
                        onViewMatches: () => context.go('/matches'),
                      );
                    }
                    if (provider.deck.isEmpty) {
                      return const ShimmerCard();
                    }

                    return SwipeDeckView(
                      provider: provider,
                      stackKey: _swipeStackKey,
                      onTransitionChanged: (active) {
                        if (mounted) {
                          setState(() => _isSwipeTransitionActive = active);
                        }
                      },
                      isCardActionInProgress: _isCardActionInProgress,
                      onLike: _handleLike,
                      onDislike: _handleDislike,
                      onUndo: () => _handleBack(provider),
                      onInfoTap: (cardContext, dish) => cardContext.push(
                        '/recipe-detail/${dish.id}?source=swipes',
                        extra: dish,
                      ),
                      onSwipe: (direction) =>
                          unawaited(_handleSwipe(direction)),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

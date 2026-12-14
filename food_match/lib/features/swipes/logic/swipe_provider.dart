import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/utils/logger.dart';
import '../../../data/local/cache_service.dart';
import '../../../data/local/user_profile_hive_service.dart';
import '../../../data/models/dish.dart';
import '../../../data/models/prepared_deck.dart';
import '../../../data/repositories/dish_repository.dart';
import '../../../data/repositories/couple_repository.dart';
import '../../../data/repositories/swipe_repository.dart';
import '../../../data/services/api_service.dart';
import '../../../shell/logic/match_badge_controller.dart';

class SwipeProvider extends ChangeNotifier {
  SwipeProvider({
    required DishRepository dishRepository,
    required SwipeRepository swipeRepository,
    required CoupleRepository coupleRepository,
    required UserProfileHiveService userProfileService,
    CacheService? cacheService,
    MatchBadgeController? badgeController,
  }) : _dishRepository = dishRepository,
       _swipeRepository = swipeRepository,
       _coupleRepository = coupleRepository,
       _cacheService = cacheService ?? CacheService(),
       _badgeController = badgeController,
       _userProfileService = userProfileService;

  final DishRepository _dishRepository;
  final SwipeRepository _swipeRepository;
  final CoupleRepository _coupleRepository;
  final CacheService _cacheService;
  final UserProfileHiveService _userProfileService;
  final MatchBadgeController? _badgeController;

  final Set<String> _sentSwipeDishIds = <String>{};
  bool _isSendingSwipe = false;
  bool _undoInProgress = false;
  final Set<String> _optimisticBadgeOperations = {};
  int _swipeEpoch = 0;
  int _pendingSwipeCount = 0;
  Future<void> _swipeTail = Future<void>.value();
  final Set<String> _pendingSwipeIds = <String>{};

  bool get canAcceptSwipe => !isLoading && !_undoInProgress &&
      (!_isSendingSwipe || _pendingSwipeCount > 0) && currentDish != null;

  void _cancelPendingSwipes() {
    for (final operation in _optimisticBadgeOperations) {
      _badgeController?.cancelOptimisticOperation(operation);
    }
    _optimisticBadgeOperations.clear();
    _swipeEpoch++;
    _undoInProgress = false;
    _pendingSwipeCount = 0;
    _pendingSwipeIds.clear();
    _swipeTail = Future<void>.value();
    _isSendingSwipe = false;
  }
  String? _activeUserId;
  bool _hasPreparedDeck = false;
  String currentSwipeMode = 'paired';
  String? activeSoloSessionId;
  int _soloLikedCount = 0;
  int _soloRemainingCount = 0;
  bool _soloSessionCompleted = false;
  int _deckVersion = 0;
  PreparedDeckMeta? _preparedDeckMeta;
  Future<bool>? _existingPreparedDeckLoadFuture;
  bool _isApplyingSoloFilterRequest = false;
  int _authBoundaryVersion = -1;

  List<Dish> deck = <Dish>[];
  int currentIndex = 0;
  bool isLoading = false;
  String? error;
  Dish? _lastSwipedDish;
  int? _lastSwipedIndex;
  String? _lastSwipedDirection;
  String? _lastPairedSwipeId;
  String? _lastPairedSessionId;
  Set<String> _seenDishIds = <String>{};

  Dish? get currentDish =>
      deck.isNotEmpty && currentIndex < deck.length ? deck[currentIndex] : null;
  bool get isDeckEmpty => currentIndex >= deck.length;
  Dish? get lastSwipedDish => _lastSwipedDish;
  String? get lastSwipedDirection => _lastSwipedDirection;
  bool get canUndo =>
      _lastSwipedDish != null && _lastSwipedIndex != null &&
      !_undoInProgress &&
      ((isSoloMode && activeSoloSessionId != null) ||
       (!_isSendingSwipe && (isSoloMode || (_lastPairedSwipeId != null && _lastPairedSessionId != null))));
  bool get hasPreparedDeck => _hasPreparedDeck;
  int get deckVersion => _deckVersion;
  PreparedDeckMeta? get preparedDeckMeta => _preparedDeckMeta;
  bool get isSendingSwipe => _isSendingSwipe;
  bool get isSoloMode => currentSwipeMode == 'solo';
  bool get hasActiveSoloSession =>
      activeSoloSessionId != null && !_soloSessionCompleted;
  bool get isSoloSessionCompleted => isSoloMode && _soloSessionCompleted;
  int get soloLikedCount => _soloLikedCount;
  int get remainingDishCount => isSoloMode
      ? _soloRemainingCount
      : (deck.length > currentIndex ? deck.length - currentIndex : 0);

  bool isSeenDish(String dishId) => _seenDishIds.contains(dishId);

  void setDeckError(String message) {
    error = message;
    isLoading = false;
    notifyListeners();
  }

  void clearDeckError({bool notify = true}) {
    error = null;
    if (notify) notifyListeners();
  }

  void setActiveUser(String? userId) {
    final String? normalized = userId?.trim().isEmpty == true
        ? null
        : userId?.trim();
    if (normalized == _activeUserId) {
      return;
    }
    _activeUserId = normalized;
    _badgeController?.setActiveUser(
      normalized,
      reason: normalized == null ? 'logout' : 'swipe_provider_user_change',
    );
    clearForLogout(notify: false);
  }

  void resetForAuthBoundary({bool notify = true}) {
    clearForLogout(notify: notify);
  }

  void handleAuthBoundary(int version) {
    if (_authBoundaryVersion == version) {
      return;
    }
    _authBoundaryVersion = version;
    resetForAuthBoundary(notify: false);
  }

  void clearForLogout({bool notify = true}) {
    deck = <Dish>[];
    currentIndex = 0;
    isLoading = false;
    error = null;
    _lastSwipedDish = null;
    _lastSwipedIndex = null;
    _lastSwipedDirection = null;
    _lastPairedSwipeId = null;
    _lastPairedSessionId = null;
    _seenDishIds = <String>{};
    if (isSoloMode) {
      _soloRemainingCount = 0;
    }
    _sentSwipeDishIds.clear();
    _cancelPendingSwipes();
    _hasPreparedDeck = false;
    currentSwipeMode = 'paired';
    activeSoloSessionId = null;
    _soloLikedCount = 0;
    _soloRemainingCount = 0;
    _soloSessionCompleted = false;
    _preparedDeckMeta = null;
    _existingPreparedDeckLoadFuture = null;
    _deckVersion++;
    if (notify) {
      notifyListeners();
    }
  }

  void applyPreparedDeck(
    List<Dish> prepared, {
    Set<String> seenDishIds = const <String>{},
    PreparedDeckMeta? preparedDeckMeta,
  }) {
    deck = List<Dish>.from(prepared);
    _deckVersion++;
    _seenDishIds = Set<String>.from(seenDishIds);
    _hasPreparedDeck = true;
    _preparedDeckMeta = preparedDeckMeta;
    currentIndex = 0;
    _lastSwipedDish = null;
    _lastSwipedIndex = null;
    _lastSwipedDirection = null;
    _lastPairedSwipeId = null;
    _lastPairedSessionId = null;
    _sentSwipeDishIds.clear();
    _cancelPendingSwipes();
    error = deck.isEmpty ? AppStrings.noDishesAvailable : null;
    if (isSoloMode) {
      _soloSessionCompleted = false;
      _soloRemainingCount = deck.length > currentIndex
          ? deck.length - currentIndex
          : 0;
    }
    notifyListeners();
  }

  void applyBackendPreparedDeck(PreparedDeck preparedDeck) {
    debugPrint(
      '[PreparedDeck] loaded existing deck final=${preparedDeck.meta.finalCount}',
    );
    debugPrint(
      '[DeckApply] mode=pair source=preparedDeck firstIds='
      '${preparedDeck.dishes.take(8).map((Dish dish) => dish.id).join(',')}',
    );
    currentSwipeMode = 'paired';
    activeSoloSessionId = null;
    _soloLikedCount = 0;
    _soloRemainingCount = 0;
    _soloSessionCompleted = false;
    applyPreparedDeck(preparedDeck.dishes, preparedDeckMeta: preparedDeck.meta);
  }

  void setPairedMode() {
    currentSwipeMode = 'paired';
    activeSoloSessionId = null;
    _soloLikedCount = 0;
    _soloRemainingCount = 0;
    _soloSessionCompleted = false;
    notifyListeners();
  }

  void resetToModeSelection({bool notify = true}) {
    deck = <Dish>[];
    currentIndex = 0;
    isLoading = false;
    error = null;
    _lastSwipedDish = null;
    _lastSwipedIndex = null;
    _lastSwipedDirection = null;
    _lastPairedSwipeId = null;
    _lastPairedSessionId = null;
    _seenDishIds = <String>{};
    _sentSwipeDishIds.clear();
    _cancelPendingSwipes();
    _hasPreparedDeck = false;
    currentSwipeMode = 'paired';
    activeSoloSessionId = null;
    _soloLikedCount = 0;
    _soloRemainingCount = 0;
    _soloSessionCompleted = false;
    _preparedDeckMeta = null;
    _existingPreparedDeckLoadFuture = null;
    _deckVersion++;
    if (notify) {
      notifyListeners();
    }
  }

  Future<bool> loadActiveSoloSession() async {
    try {
      final dynamic data = await _swipeRepository.getActiveSoloSession();
      final dynamic session = data is Map<String, dynamic>
          ? data['session']
          : null;
      if (session is Map<String, dynamic>) {
        _applySoloSession(session);
        return true;
      }
    } catch (e) {
      debugPrint('[SoloSwipe] active load failed $e');
    }
    return false;
  }

  Future<bool> loadResumableSoloSession() async {
    try {
      final dynamic data = await _swipeRepository.getResumableSoloSession();
      final dynamic session = data is Map<String, dynamic> ? data['session'] : null;
      if (session is Map<String, dynamic>) {
        _applySoloSession(session);
        return true;
      }
    } catch (e) {
      debugPrint('[SoloSwipe] resumable load failed $e');
    }
    return false;
  }

  Future<bool> createSoloSession({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const <String>[],
    List<String> effort = const <String>[],
    List<String> ingredients = const <String>[],
    List<String> season = const <String>[],
  }) async {
    if (_isApplyingSoloFilterRequest) {
      return false;
    }
    if (activeSoloSessionId != null && !_soloSessionCompleted) {
      return rebuildActiveSoloSessionFilters(
        dishRegisters: dishRegisters,
        includeCustomDishesFirst: includeCustomDishesFirst,
        cuisines: cuisines,
        moods: moods,
        blocked: blocked,
        diet: diet,
        maxCookTime: maxCookTime,
        calories: calories,
        effort: effort,
        ingredients: ingredients,
        season: season,
      );
    }
    _isApplyingSoloFilterRequest = true;
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      return await _createSoloSessionRequest(
        dishRegisters: dishRegisters,
        includeCustomDishesFirst: includeCustomDishesFirst,
        cuisines: cuisines,
        moods: moods,
        blocked: blocked,
        diet: diet,
        maxCookTime: maxCookTime,
        calories: calories,
        effort: effort,
        ingredients: ingredients,
        season: season,
      );
    } on ApiException catch (e) {
      final bool activeSessionConflict =
          e.statusCode == 409 && e.message.toLowerCase().contains('active');
      if (activeSessionConflict) {
        final bool loadedActiveSolo = await _loadActiveSoloSessionRequest();
        if (loadedActiveSolo && activeSoloSessionId != null) {
          return await _rebuildActiveSoloSessionRequest(
            dishRegisters: dishRegisters,
            includeCustomDishesFirst: includeCustomDishesFirst,
            cuisines: cuisines,
            moods: moods,
            blocked: blocked,
            diet: diet,
        maxCookTime: maxCookTime,
        calories: calories,
        effort: effort,
        ingredients: ingredients,
        season: season,
          );
        }
      }
      error = _mapSwipeError(e);
    } catch (e) {
      error = _mapSwipeError(e);
    } finally {
      _isApplyingSoloFilterRequest = false;
      isLoading = false;
      notifyListeners();
    }
    return false;
  }

  Future<bool> rebuildActiveSoloSessionFilters({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const <String>[],
    List<String> effort = const <String>[],
    List<String> ingredients = const <String>[],
    List<String> season = const <String>[],
  }) async {
    if (_isApplyingSoloFilterRequest) {
      return false;
    }
    _isApplyingSoloFilterRequest = true;
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      return await _rebuildActiveSoloSessionRequest(
        dishRegisters: dishRegisters,
        includeCustomDishesFirst: includeCustomDishesFirst,
        cuisines: cuisines,
        moods: moods,
        blocked: blocked,
        diet: diet,
        maxCookTime: maxCookTime,
        calories: calories,
        effort: effort,
        ingredients: ingredients,
        season: season,
      );
    } catch (e) {
      error = _mapSwipeError(e);
    } finally {
      _isApplyingSoloFilterRequest = false;
      isLoading = false;
      notifyListeners();
    }
    return false;
  }

  Future<bool> _createSoloSessionRequest({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const <String>[],
    List<String> effort = const <String>[],
    List<String> ingredients = const <String>[],
    List<String> season = const <String>[],
  }) async {
    final dynamic data = await _swipeRepository.createSoloSession(
      startOver: true,
      filter: _soloFilterPayload(
        dishRegisters: dishRegisters,
        includeCustomDishesFirst: includeCustomDishesFirst,
        cuisines: cuisines,
        moods: moods,
        blocked: blocked,
        diet: diet,
        maxCookTime: maxCookTime,
        calories: calories,
        effort: effort,
        ingredients: ingredients,
        season: season,
      ),
    );
    return _applySoloSessionFromResponse(data);
  }

  Future<bool> _rebuildActiveSoloSessionRequest({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const <String>[],
    List<String> effort = const <String>[],
    List<String> ingredients = const <String>[],
    List<String> season = const <String>[],
  }) async {
    final dynamic data = await _swipeRepository.updateActiveSoloFilter(
      filter: _soloFilterPayload(
        dishRegisters: dishRegisters,
        includeCustomDishesFirst: includeCustomDishesFirst,
        cuisines: cuisines,
        moods: moods,
        blocked: blocked,
        diet: diet,
        maxCookTime: maxCookTime,
        calories: calories,
        effort: effort,
        ingredients: ingredients,
        season: season,
      ),
    );
    return _applySoloSessionFromResponse(data);
  }

  Future<bool> _loadActiveSoloSessionRequest() async {
    final dynamic data = await _swipeRepository.getActiveSoloSession();
    return _applySoloSessionFromResponse(data);
  }

  Map<String, dynamic> _soloFilterPayload({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const <String>[],
    List<String> effort = const <String>[],
    List<String> ingredients = const <String>[],
    List<String> season = const <String>[],
  }) => <String, dynamic>{
    'dishRegisters': dishRegisters,
    'includeCustomDishesFirst': includeCustomDishesFirst,
    'cuisines': cuisines,
    'moods': moods,
    'exclusions': blocked,
    'diet': diet,
    if (maxCookTime != null) 'maxCookTime': maxCookTime,
    'calories': calories,
    'effort': effort,
    'ingredients': ingredients,
    'season': season,
  };

  bool _applySoloSessionFromResponse(dynamic data) {
    final dynamic session = data is Map<String, dynamic>
        ? data['session']
        : null;
    if (session is Map<String, dynamic>) {
      _applySoloSession(session);
      return true;
    }
    return false;
  }

  Future<bool> updateActiveSoloFilter({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> blocked,
    required List<String> diet,
    int? maxCookTime,
    List<String> calories = const <String>[],
    List<String> effort = const <String>[],
    List<String> ingredients = const <String>[],
    List<String> season = const <String>[],
  }) async {
    if (activeSoloSessionId == null || _soloSessionCompleted) {
      return createSoloSession(
        dishRegisters: dishRegisters,
        includeCustomDishesFirst: includeCustomDishesFirst,
        cuisines: cuisines,
        moods: moods,
        blocked: blocked,
        diet: diet,
      );
    }
    return rebuildActiveSoloSessionFilters(
      dishRegisters: dishRegisters,
      includeCustomDishesFirst: includeCustomDishesFirst,
      cuisines: cuisines,
      moods: moods,
      blocked: blocked,
      diet: diet,
    );
  }

  Future<Map<String, dynamic>> abandonActiveSoloSession() async {
    // Always call the idempotent backend endpoint. Local state may have been
    // reset during startup even though the backend still owns an active lock.
    final dynamic response = await _swipeRepository.abandonActiveSoloSession();
    final Map<String, dynamic> result = response is Map
        ? Map<String, dynamic>.from(response)
        : <String, dynamic>{'ok': true, 'abandoned': false};
    clearPreparedDeck();
    currentSwipeMode = 'paired';
    activeSoloSessionId = null;
    _soloLikedCount = 0;
    _soloRemainingCount = 0;
    _soloSessionCompleted = false;
    notifyListeners();
    return result;
  }

  void _applySoloSession(Map<String, dynamic> session) {
    activeSoloSessionId = session['sessionId']?.toString();
    currentSwipeMode = 'solo';
    _soloSessionCompleted = false;
    _seenDishIds = <String>{};
    _soloLikedCount = _readInt(session['matchedCount']);
    final List<dynamic> rawDishes =
        session['dishes'] as List<dynamic>? ?? <dynamic>[];
    final List<Dish> sessionDeck = rawDishes
        .whereType<Map>()
        .map((Map item) => Dish.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    debugPrint(
      '[DeckApply] mode=solo source=backend deckCount=${sessionDeck.length} '
      'firstIds='
      '${sessionDeck.take(8).map((Dish dish) => dish.id).join(',')}',
    );
    _soloRemainingCount = sessionDeck.length;
    applyPreparedDeck(
      sessionDeck,
      preparedDeckMeta: PreparedDeckMeta.fromJson(
        Map<String, dynamic>.from(
          session['meta'] as Map? ?? <String, dynamic>{},
        ),
      ),
    );
    _soloSessionCompleted = session['status'] == 'completed';
    notifyListeners();
  }

  int _readInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Future<bool> loadExistingPreparedDeck({bool force = false}) {
    if (!force && _hasPreparedDeck && deck.isNotEmpty) {
      debugPrint('[Cache] prepared deck hit count=${deck.length}');
      return Future<bool>.value(true);
    }
    final Future<bool>? inFlight = _existingPreparedDeckLoadFuture;
    if (inFlight != null) {
      debugPrint(
        '[RequestDedup] prepared deck load skipped: already in flight',
      );
      return inFlight;
    }

    _existingPreparedDeckLoadFuture = _loadExistingPreparedDeckFromApi();
    return _existingPreparedDeckLoadFuture!;
  }

  Future<bool> _loadExistingPreparedDeckFromApi() async {
    try {
      debugPrint('[Cache] prepared deck miss');
      final PreparedDeck preparedDeck = await _coupleRepository
          .getPreparedDeck();
      if (preparedDeck.isReady && preparedDeck.dishes.isNotEmpty) {
        applyBackendPreparedDeck(preparedDeck);
        return true;
      }
      debugPrint('[Cache] prepared deck not ready; cache not used');
    } catch (e) {
      debugPrint('[PreparedDeck] load existing failed $e');
    } finally {
      _existingPreparedDeckLoadFuture = null;
    }
    return false;
  }

  void clearPreparedDeck() {
    _cancelPendingSwipes();
    debugPrint('[Deck] local deck cleared');
    deck = <Dish>[];
    currentIndex = 0;
    _seenDishIds = <String>{};
    if (isSoloMode) {
      _soloRemainingCount = 0;
    }
    _sentSwipeDishIds.clear();
    _hasPreparedDeck = false;
    _preparedDeckMeta = null;
    _existingPreparedDeckLoadFuture = null;
    _lastSwipedDish = null;
    _lastSwipedIndex = null;
    _lastSwipedDirection = null;
    _lastPairedSwipeId = null;
    _lastPairedSessionId = null;
    error = null;
    _deckVersion++;
    notifyListeners();
  }

  void clearPreparedDeckFlag() {
    _hasPreparedDeck = false;
    _preparedDeckMeta = null;
    _existingPreparedDeckLoadFuture = null;
  }

  Future<void> loadDeck({String? cuisine}) async {
    if (!isSoloMode) {
      AppLogger.info('[PairDeck] blocked generic loadDeck in Pair mode');
      setDeckError('Could not load the shared deck. Please try again.');
      return;
    }
    if (isLoading) {
      AppLogger.info(
        '[RequestDedup] swipe deck load skipped: already in flight',
      );
      return;
    }
    isLoading = true;
    error = null;
    notifyListeners();

    try {
      deck = await _dishRepository.getDishes(cuisine: cuisine);
      AppLogger.info('SwipeProvider: loaded ${deck.length} from backend');
      await _cacheService.cacheDishes(deck);
    } catch (e) {
      AppLogger.error('SwipeProvider: backend failed', e);
      deck = await _cacheService.getCachedDishes();
      if (deck.isNotEmpty) {
        AppLogger.info('SwipeProvider: loaded ${deck.length} from cache');
      } else {
        error = AppStrings.failedToLoadDishes;
      }
    }

    if (deck.isEmpty && error == null) {
      error = AppStrings.noDishesAvailable;
    }

    _seenDishIds = <String>{};
    _deckVersion++;
    _hasPreparedDeck = false;
    _preparedDeckMeta = null;
    _existingPreparedDeckLoadFuture = null;
    currentIndex = 0;
    _lastSwipedDish = null;
    _lastSwipedIndex = null;
    _lastSwipedDirection = null;
    _lastPairedSwipeId = null;
    _lastPairedSessionId = null;
    _sentSwipeDishIds.clear();
    _cancelPendingSwipes();
    isLoading = false;
    notifyListeners();
  }

  String _badgeOperationId(int index, String dishId) =>
      '$_swipeEpoch:$index:$dishId';

  void _beginBadgeOperation(String id, int delta) {
    final user = _activeUserId;
    final session = activeSoloSessionId;
    if (!isSoloMode || user == null || session == null) {
      return;
    }
    _optimisticBadgeOperations.add(id);
    _badgeController?.beginOptimisticOperation(
      userId: user, sessionId: session, operationId: id, delta: delta,
    );
  }

  void _cancelBadgeOperation(String id) {
    _optimisticBadgeOperations.remove(id);
    _badgeController?.cancelOptimisticOperation(id);
  }

  Future<dynamic> swipe(String direction) {
    final dish = currentDish;
    if (dish == null || !canAcceptSwipe ||
        _sentSwipeDishIds.contains(dish.id) ||
        _pendingSwipeIds.contains(dish.id)) {
          return Future<dynamic>.value();
        }
    final index = currentIndex;
    final epoch = _swipeEpoch;
    final activeDeck = deck;
    final userId = _activeUserId;
    final sessionId = activeSoloSessionId;
    final mode = currentSwipeMode;
    bool isCurrent() => epoch == _swipeEpoch && identical(activeDeck, deck) &&
        userId == _activeUserId && sessionId == activeSoloSessionId &&
        mode == currentSwipeMode;
    _pendingSwipeCount++;
    _pendingSwipeIds.add(dish.id);
    _isSendingSwipe = true;
    error = null;
    currentIndex++;
    if (isSoloMode && activeSoloSessionId != null) {
      // Undo targets the most recent accepted gesture, not the latest response.
      _lastSwipedDish = dish;
      _lastSwipedIndex = index;
      _lastSwipedDirection = direction;
    }
    if (isSoloMode) _soloRemainingCount = deck.length - currentIndex;
    if (direction == 'like') _beginBadgeOperation(_badgeOperationId(index, dish.id), 1);
    final request = _swipeTail.then((_) async {
      if (!isCurrent()) {
        return null;
      }
      try {
        return await _sendAcceptedSwipe(dish, index, direction, isCurrent);
      } finally {
        if (isCurrent()) {
          _pendingSwipeIds.remove(dish.id);
          _pendingSwipeCount--;
          _isSendingSwipe = _undoInProgress || _pendingSwipeCount > 0;
          notifyListeners();
        }
      }
    });
    _swipeTail = request.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    notifyListeners();
    return request;
  }

  Future<dynamic> _sendAcceptedSwipe(
    Dish dish, int index, String direction, bool Function() isCurrent,
  ) async {
    dynamic result;
    final badgeOperation = _badgeOperationId(index, dish.id);
    try {
      await _syncPendingSwipesOrThrow();
      if (!isCurrent()) {
        return null;
      }
      result = await _swipeRepository.sendSwipe(
        dishId: dish.id,
        direction: direction,
        soloSessionId: activeSoloSessionId,
        coupleSessionId: isSoloMode ? null : _badgeController?.sessionId,
      );
      if (!isCurrent()) {
        return null;
      }
      final Map<String, dynamic>? response = result is Map<String, dynamic>
          ? result
          : null;
      final dynamic rawSwipe = response?['swipe'];
      final Map<String, dynamic>? swipe = rawSwipe is Map
          ? Map<String, dynamic>.from(rawSwipe)
          : null;
      final bool matchCreated = swipe?['matchCreated'] == true;
      final String? backendDirection = swipe?['direction']?.toString();
      final bool confirmedLike = direction == 'like' &&
          (backendDirection == null || backendDirection == 'like');
      final String? swipeId = swipe?['id']?.toString();
      if (kDebugMode) {
        debugPrint(
          '[SwipeResult] provider=${identityHashCode(this)} '
          'mode=${isSoloMode ? 'solo' : 'paired'} '
          'sessionId=${activeSoloSessionId ?? 'none'} dishId=${dish.id} '
          'swipeId=${swipeId ?? 'none'} direction=$direction '
          'matchCreated=$matchCreated',
        );
        if (!confirmedLike || !matchCreated) {
          debugPrint(
            '[SwipeBadge] skip reason=${direction != 'like' ? 'dislike' : 'match_created_false'}',
          );
        }
      }
      final String? matchId = _realMatchId(response, swipe);
      final int? responseBadgeCount = _intValue(swipe?['badgeCount']);
      final int? responseBadgeDelta = _intValue(swipe?['badgeDelta']);
      final String mode = isSoloMode ? 'solo' : 'paired';
      final String? sessionId = isSoloMode
          ? activeSoloSessionId
          : swipe?['coupleId']?.toString() ?? _badgeController?.sessionId;
      final bool validScope = _activeUserId?.isNotEmpty == true &&
          sessionId?.isNotEmpty == true;
      if (responseBadgeCount != null && validScope) {
        final int previousBadgeCount = _badgeController?.badgeCount ?? 0;
        final int safeDelta = confirmedLike && matchCreated && matchId != null
            ? responseBadgeDelta ?? 1
            : 0;
        _badgeController?.applySwipeBadgeResult(
          userId: _activeUserId!,
          mode: mode,
          sessionId: sessionId!,
          badgeCount: responseBadgeCount,
          badgeDelta: safeDelta,
          matchId: matchId,
          reason: 'swipe_response',
          optimisticOperationId: badgeOperation,
        );
        _optimisticBadgeOperations.remove(badgeOperation);
        if (kDebugMode) {
          if (!matchCreated &&
              safeDelta == 0 &&
              responseBadgeCount > previousBadgeCount) {
            debugPrint(
              '[SwipeBadgeFast] inconsistent badge response '
              'count_increased_without_delta',
            );
          }
          debugPrint(
            '[SwipeBadgeFast] badgeCount=$responseBadgeCount '
            'badgeDelta=$safeDelta matchId=${matchId ?? 'none'} '
            'action=apply_fast',
          );
        }
      } else if (confirmedLike && matchCreated && matchId != null && validScope) {
        final wasOptimistic = _optimisticBadgeOperations.contains(badgeOperation);
        _cancelBadgeOperation(badgeOperation);
        _badgeController?.registerNewMatch(
          matchId: matchId,
          source: 'swipe_result_legacy',
          animate: !wasOptimistic,
          mode: mode,
          sessionId: sessionId,
        );
      }
      if (responseBadgeCount == null) _cancelBadgeOperation(badgeOperation);
      if (responseBadgeCount != null || matchCreated) {
        final String refreshReason = matchCreated
            ? 'swipe_match_created'
            : 'swipe_badge_reconcile';
        unawaited(
          _badgeController?.requestAuthoritativeRefresh(
                mode: mode,
                sessionId: sessionId,
                reason: refreshReason,
              ) ??
              Future<void>.value(),
        );
      }
    } catch (e) {
      if (!isCurrent()) {
        return null;
      }
      _cancelBadgeOperation(badgeOperation);
      var queuedOffline = false;
      if (_shouldQueueOffline(e)) {
        try {
          final scope = isSoloMode ? activeSoloSessionId : _badgeController?.sessionId;
          if (_activeUserId == null || scope == null) {
            throw StateError('Cannot queue a swipe without its owner and session');
          }
          await _cacheService.queueSwipe(dish.id, direction,
            userId: _activeUserId!, mode: isSoloMode ? 'solo' : 'paired', sessionId: scope);
          queuedOffline = true;
        } catch (queueError) {
          AppLogger.error('SwipeProvider: offline queue failed', queueError);
        }
      }
      if (!isCurrent()) {
        return null;
      }
      if (!queuedOffline) {
        // Keep the failed card and discard later unconfirmed actions.
        currentIndex = index;
        if (isSoloMode) _soloRemainingCount = deck.length - currentIndex;
        _cancelPendingSwipes();
        _lastSwipedDish = null;
        _lastSwipedIndex = null;
        _lastSwipedDirection = null;
        _lastPairedSwipeId = null;
        _lastPairedSessionId = null;
        error = _mapSwipeError(e);
        notifyListeners();
        return null;
      }
    }

    if (!isCurrent()) {
      return null;
    }
    if (!isSoloMode || activeSoloSessionId == null) {
      _lastSwipedDish = dish;
      _lastSwipedIndex = index;
      _lastSwipedDirection = direction;
      if (!isSoloMode) {
        final raw = result is Map ? result['swipe'] : null;
        _lastPairedSwipeId = raw is Map ? raw['id']?.toString() : null;
        _lastPairedSessionId = raw is Map
            ? raw['coupleId']?.toString() ?? _badgeController?.sessionId
            : null;
      }
    }
    _sentSwipeDishIds.add(dish.id);
    if (isSoloMode && direction == 'like' && result is Map<String, dynamic> &&
        result['swipe']?['matchCreated'] == true) {
      _soloLikedCount++;
    }
    try {
      await _persistLearning(dish, direction, result, isCurrent: isCurrent);
      if (!isCurrent()) {
        return null;
      }
      if (_pendingSwipeCount == 1) await _cleanupSessionChoicesIfDone(isCurrent: isCurrent);
    } catch (e) {
      AppLogger.error('SwipeProvider: local swipe persistence failed', e);
    }
    return isCurrent() ? result : null;
  }

  String? _realMatchId(
    Map<String, dynamic>? response,
    Map<String, dynamic>? swipe,
  ) {
    final dynamic rawMatch = swipe?['match'] ?? response?['match'];
    final Map<String, dynamic>? match = rawMatch is Map
        ? Map<String, dynamic>.from(rawMatch)
        : null;
    final dynamic rawData = response?['data'];
    final Map<String, dynamic>? data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : null;
    final dynamic rawDataMatch = data?['match'];
    final Map<String, dynamic>? dataMatch = rawDataMatch is Map
        ? Map<String, dynamic>.from(rawDataMatch)
        : null;
    final List<dynamic> candidates = <dynamic>[
      swipe?['matchId'],
      match?['id'],
      match?['_id'],
      response?['matchId'],
      data?['matchId'],
      dataMatch?['id'],
      dataMatch?['_id'],
    ];
    for (final dynamic candidate in candidates) {
      final String value = candidate?.toString().trim() ?? '';
      if (value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  int? _intValue(dynamic value) {
    if (value is int) {
      return value;
    }
    return int.tryParse(value?.toString() ?? '');
  }

  Future<void> undo() async {
    if (!canUndo) {
      return;
    }
    debugPrint(
      '[Undo] requested mode=$currentSwipeMode hasSession=${activeSoloSessionId != null} currentIndex=$currentIndex',
    );
    if (isSoloMode && activeSoloSessionId != null) {
      final undoBadgeOperation = 'undo:${_badgeOperationId(_lastSwipedIndex!, _lastSwipedDish!.id)}';
      if (_lastSwipedDirection == 'like') _beginBadgeOperation(undoBadgeOperation, -1);
      final int undoEpoch = _swipeEpoch;
      final Future<void> acceptedSwipes = _swipeTail;
      final String undoSessionId = activeSoloSessionId!;
      final String? undoUserId = _activeUserId;
      final List<Dish> undoDeck = deck;
      final int previousIndex = currentIndex;
      bool isCurrentUndoScope() =>
          _swipeEpoch == undoEpoch &&
          activeSoloSessionId == undoSessionId &&
          _activeUserId == undoUserId &&
          identical(deck, undoDeck);
      // Show the previous card before the network request completes.
      currentIndex = _lastSwipedIndex!;
      _soloRemainingCount = deck.length - currentIndex;
      _undoInProgress = true;
      _isSendingSwipe = true;
      notifyListeners();
      try {
        // The server cancels its latest swipe. Never send Undo before the
        // accepted gesture queue is drained (including any offline replay).
        await acceptedSwipes;
        if (!isCurrentUndoScope()) {
          return;
        }
        await _syncPendingSwipesOrThrow();
        if (!isCurrentUndoScope()) {
          return;
        }
        final dynamic data = await _swipeRepository.undoSoloSwipe(
          undoSessionId,
        );
        if (!isCurrentUndoScope()) {
          return;
        }
        final Map<String, dynamic>? response = data is Map<String, dynamic>
            ? data
            : null;
        final dynamic rawUndo = response?['undo'];
        final Map<String, dynamic>? undo = rawUndo is Map
            ? Map<String, dynamic>.from(rawUndo)
            : null;
        final int? badgeCount = _intValue(undo?['badgeCount']);
        final int badgeDelta = _intValue(undo?['badgeDelta']) ?? 0;
        final String? removedMatchId = undo?['removedMatchId']?.toString();
        final String sessionId = activeSoloSessionId!;
        if (badgeCount != null && _activeUserId?.isNotEmpty == true) {
          _badgeController?.applyUndoBadgeResult(
            userId: _activeUserId!,
            mode: 'solo',
            sessionId: sessionId,
            badgeCount: badgeCount,
            badgeDelta: badgeDelta,
            removedMatchId: removedMatchId,
            reason: 'undo_response',
            optimisticOperationId: undoBadgeOperation,
          );
          _optimisticBadgeOperations.remove(undoBadgeOperation);
          if (kDebugMode) {
            debugPrint(
              '[UndoBadgeFast] apply count=$badgeCount delta=$badgeDelta '
              'removedMatchId=${removedMatchId ?? 'none'} '
              'action=${badgeDelta < 0 ? 'decrement' : 'no_change'}',
            );
          }
          unawaited(
            _badgeController?.requestAuthoritativeRefresh(
                  mode: 'solo',
                  sessionId: sessionId,
                  reason: 'undo_badge_reconcile',
                  removedMatchId: removedMatchId,
                ) ??
                Future<void>.value(),
          );
        }
        final dynamic session = data is Map<String, dynamic>
            ? data['session']
            : null;
        if (session is! Map<String, dynamic>) {
          throw const FormatException('Unexpected solo undo response.');
        }
        if (session['deckUnchanged'] == true) {
          if (session['sessionId'] != undoSessionId ||
              session['restoredDishId'] != currentDish?.id ||
              undo?['success'] != true) {
            throw const FormatException('Unexpected compact solo undo response.');
          }
          _soloLikedCount = _readInt(session['matchedCount']);
          _soloRemainingCount = deck.length - currentIndex;
          _soloSessionCompleted = session['status'] == 'completed';
          _sentSwipeDishIds.remove(currentDish!.id);
          _lastSwipedDish = null;
          _lastSwipedIndex = null;
          _lastSwipedDirection = null;
          _lastPairedSwipeId = null;
          _lastPairedSessionId = null;
        } else {
          _applySoloSession(session);
        }
        final String currentDishId = currentDish?.id ?? 'none';
        debugPrint(
          '[Undo] backend undo success currentIndex=$currentIndex currentDish=$currentDishId',
        );
      } on ApiException catch (e) {
        if (!isCurrentUndoScope()) {
          return;
        }
        currentIndex = previousIndex;
        _soloRemainingCount = deck.length - currentIndex;
        debugPrint('[Undo] backend undo failed code=${e.code ?? e.statusCode}');
        error = _mapSwipeError(e);
      } catch (e) {
        if (!isCurrentUndoScope()) {
          return;
        }
        currentIndex = previousIndex;
        _soloRemainingCount = deck.length - currentIndex;
        debugPrint('[Undo] backend undo failed code=unknown');
        error = _mapSwipeError(e);
      } finally {
        // A reset/new session owns its own busy state. A legacy Undo response
        // may replace the deck, so use epoch/user/session rather than identity.
        if (_swipeEpoch == undoEpoch && _activeUserId == undoUserId &&
            activeSoloSessionId == undoSessionId) {
          _cancelBadgeOperation(undoBadgeOperation);
          _undoInProgress = false;
          _isSendingSwipe = _pendingSwipeCount > 0;
          notifyListeners();
        }
      }
      return;
    }
    if (!isSoloMode) {
      await _undoPaired();
      return;
    }
    currentIndex = _lastSwipedIndex!;
    _sentSwipeDishIds.remove(_lastSwipedDish!.id);
    _lastSwipedDish = null;
    _lastSwipedIndex = null;
    _lastSwipedDirection = null;
    notifyListeners();
  }

  Future<void> _undoPaired() async {
    final sessionId = _lastPairedSessionId;
    final swipeId = _lastPairedSwipeId;
    final dish = _lastSwipedDish;
    final restoredIndex = _lastSwipedIndex;
    if (sessionId == null ||
        swipeId == null ||
        dish == null ||
        restoredIndex == null)
      return;
    final epoch = _swipeEpoch;
    final userId = _activeUserId;
    final currentDeck = deck;
    final previousIndex = currentIndex;
    bool isCurrent() =>
        epoch == _swipeEpoch &&
        userId == _activeUserId &&
        !isSoloMode &&
        identical(deck, currentDeck) &&
        _lastPairedSessionId == sessionId;
    currentIndex = restoredIndex;
    error = null;
    _undoInProgress = true;
    _isSendingSwipe = true;
    notifyListeners();
    try {
      final data = await _swipeRepository.undoPairedSwipe(
        sessionId: sessionId,
        swipeId: swipeId,
        dishId: dish.id,
      );
      if (!isCurrent()) return;
      final undo = data is Map ? data['undo'] : null;
      if (undo is! Map ||
          undo['success'] != true ||
          undo['sessionId'] != sessionId ||
          undo['swipeId'] != swipeId ||
          undo['restoredDishId'] != dish.id) {
        throw const FormatException('Unexpected paired undo response.');
      }
      final badgeCount = _intValue(undo['badgeCount']);
      if (badgeCount != null && userId != null) {
        _badgeController?.applyUndoBadgeResult(
          userId: userId,
          mode: 'paired',
          sessionId: sessionId,
          badgeCount: badgeCount,
          badgeDelta: _intValue(undo['badgeDelta']) ?? 0,
          removedMatchId: undo['removedMatchId']?.toString(),
          reason: 'paired_undo_response',
        );
        unawaited(
          _badgeController?.requestAuthoritativeRefresh(
                mode: 'paired',
                sessionId: sessionId,
                reason: 'undo_badge_reconcile',
                removedMatchId: undo['removedMatchId']?.toString(),
              ) ??
              Future<void>.value(),
        );
      }
      _sentSwipeDishIds.remove(dish.id);
      _lastSwipedDish = null;
      _lastSwipedIndex = null;
      _lastSwipedDirection = null;
      _lastPairedSwipeId = null;
      _lastPairedSessionId = null;
    } catch (e) {
      if (!isCurrent()) return;
      currentIndex = previousIndex;
      error = _mapSwipeError(e);
    } finally {
      if (epoch == _swipeEpoch &&
          userId == _activeUserId &&
          identical(deck, currentDeck)) {
        _undoInProgress = false;
        _isSendingSwipe = _pendingSwipeCount > 0;
        notifyListeners();
      }
    }
  }

  Future<void>? _pendingSync;

  Future<void> syncPendingSwipes() async {
    try { await _syncPendingSwipesOrThrow(); }
    catch (e) { AppLogger.error('SwipeProvider: background sync deferred', e); }
  }

  Future<void> _syncPendingSwipesOrThrow() {
    return _pendingSync ??= _syncPendingSwipes().whenComplete(() { _pendingSync = null; });
  }

  Future<void> _syncPendingSwipes() async {
    final userId = _activeUserId;
    final mode = isSoloMode ? 'solo' : 'paired';
    final sessionId = isSoloMode ? activeSoloSessionId : _badgeController?.sessionId;
    if (userId == null || sessionId == null) {
      return;
    }
    final pending = await _cacheService.getPendingSwipes();
    for (final entry in pending) {
      // Legacy entries cannot be safely attributed: retain them, never guess a scope.
      if (entry['id'] is! String || entry['userId'] != userId ||
          entry['mode'] != mode || entry['sessionId'] != sessionId) {
            continue;
          }
      if (_activeUserId != userId || (isSoloMode ? 'solo' : 'paired') != mode ||
          (isSoloMode ? activeSoloSessionId : _badgeController?.sessionId) != sessionId) {
            return;
          }
      try {
        await _swipeRepository.sendSwipe(
          dishId: entry['dishId'] as String,
          direction: entry['action'] as String,
          soloSessionId: mode == 'solo' ? sessionId : null,
          coupleSessionId: mode == 'paired' ? sessionId : null,
        );
        await _cacheService.acknowledgeSwipe(entry['id'] as String);
      } catch (e) {
        AppLogger.error('SwipeProvider: pending swipe retained after sync failure', e);
        rethrow;
      }
    }
  }

  Future<dynamic> like() => swipe('like');

  Future<dynamic> dislike() => swipe('dislike');

  String _mapSwipeError(Object error) {
    if (error is ApiException) {
      return ErrorMessages.fromApiException(
        error,
        fallback: ErrorMessages.swipeFailed,
      );
    }
    return ErrorMessages.swipeFailed;
  }

  bool _shouldQueueOffline(Object error) {
    if (error is! ApiException) {
      return false;
    }

    final int? statusCode = error.statusCode;
    return statusCode == null || statusCode >= 500;
  }

  Future<void> _persistLearning(
    Dish dish,
    String direction,
    dynamic result, {
    bool Function()? isCurrent,
  }) async {
    final String? userId = _activeUserId;
    if (userId == null || userId.isEmpty) {
      return;
    }

    await _userProfileService.recordSwipe(
      userId: userId,
      dishId: dish.id,
      direction: direction,
      cuisine: dish.cuisine,
    );

    final bool matched =
        result is Map<String, dynamic> &&
        result['swipe']?['matchCreated'] == true;
    if (matched) {
      await _userProfileService.recordMatch(userId: userId, dishId: dish.id);
      if (isCurrent?.call() != false) _seenDishIds.add(dish.id);
    }
  }

  Future<void> _cleanupSessionChoicesIfDone({bool Function()? isCurrent}) async {
    if (!isDeckEmpty || !_hasPreparedDeck) {
      return;
    }
    final String? userId = _activeUserId;
    if (userId != null && userId.isNotEmpty) {
      await _userProfileService.clearSessionChoices(userId);
    }
    if (isCurrent?.call() == false) {
      return;
    }
    _hasPreparedDeck = false;
    if (currentSwipeMode == 'solo') {
      _soloSessionCompleted = true;
      _soloRemainingCount = 0;
    }
  }
}


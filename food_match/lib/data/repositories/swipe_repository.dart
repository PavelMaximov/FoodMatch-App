import '../../core/constants/api_constants.dart';
import '../../core/utils/logger.dart';
import '../models/match_item.dart';
import '../models/swipe_stats.dart';
import '../services/api_service.dart';

class SwipeRepository {
  SwipeRepository(this._apiService);

  final ApiService _apiService;
  String? _snapshotToken;
  final Map<
    String,
    ({String revision, List<MatchItem> items, DateTime loadedAt})
  >
  _snapshots = {};

  Future<dynamic> sendSwipe({
    required String dishId,
    required String direction,
    String? soloSessionId,
    String? coupleSessionId,
  }) async {
    if (soloSessionId != null) {
      return _apiService.post(ApiConstants.soloSwipe(soloSessionId), {
        'dishId': dishId,
        'direction': direction,
      });
    }
    return _apiService.post(ApiConstants.swipes, {
      if (coupleSessionId != null) 'coupleSessionId': coupleSessionId,
      'dishId': dishId,
      'direction': direction,
    });
  }

  Future<dynamic> getSessionResumeState() =>
      _apiService.get('/api/swipes/resume-state');

  Future<dynamic> getActiveSoloSession() =>
      _apiService.get(ApiConstants.soloSwipesActive);

  Future<dynamic> getResumableSoloSession() =>
      _apiService.get(ApiConstants.soloSwipesResumable);

  Future<dynamic> undoPairedSwipe({
    required String sessionId,
    required String swipeId,
    required String dishId,
  }) => _apiService.post('/api/swipes/undo', {
    'coupleSessionId': sessionId,
    'swipeId': swipeId,
    'dishId': dishId,
  });

  Future<dynamic> undoSoloSwipe(String sessionId) => _apiService.post(
    ApiConstants.soloSwipeUndo(sessionId),
    <String, dynamic>{'compact': true},
  );

  Future<dynamic> createSoloSession({
    required Map<String, dynamic> filter,
    bool startOver = false,
  }) => _apiService.post(ApiConstants.soloSwipesSession, <String, dynamic>{
    'filter': filter,
    if (startOver) 'startOver': true,
  });

  Future<dynamic> updateActiveSoloFilter({
    required Map<String, dynamic> filter,
  }) => _apiService.patch(ApiConstants.soloSwipesActiveFilter, {
    'filter': filter,
  });

  Future<dynamic> abandonActiveSoloSession() =>
      _apiService.post(ApiConstants.soloSwipesAbandon, <String, dynamic>{});

  Future<dynamic> getLastFilterPreset(String mode) =>
      _apiService.get('${ApiConstants.filtersLast}?mode=$mode');

  Future<dynamic> saveLastFilterPreset({
    required List<String> dishRegisters,
    required bool includeCustomDishesFirst,
    required String mode,
    required List<String> cuisines,
    required List<String> moods,
    required List<String> diet,
    required List<String> exclusions,
    required int matchedLastTime,
  }) => _apiService.put(ApiConstants.filtersLast, <String, dynamic>{
    'mode': mode,
    'dishRegisters': dishRegisters,
    'selectedCategories': dishRegisters,
    'includeCustomDishesFirst': includeCustomDishesFirst,
    'cuisines': cuisines,
    'moods': moods,
    'diet': diet,
    'exclusions': exclusions,
    'matchedLastTime': matchedLastTime,
  });

  Future<SwipeStats> getMyStats() async {
    final data = await _apiService.get(ApiConstants.swipeStats);
    AppLogger.info('Response data: $data');
    return SwipeStats.fromJson(_extractMap(data, fallbackKey: 'stats'));
  }

  Future<List<MatchItem>> getMatches({
    String mode = 'all',
    String? scope,
    String? soloSessionId,
    String? coupleSessionId,
  }) async {
    final token = await _apiService.getAccessToken();
    if (token != _snapshotToken) {
      _snapshots.clear();
      _snapshotToken = token;
    }
    final key = '$mode:$scope:$soloSessionId:$coupleSessionId';
    final previous = _snapshots[key];
    final List<String> query = <String>['mode=$mode', 'snapshot=1'];
    if (previous != null &&
        DateTime.now().difference(previous.loadedAt) <
            const Duration(minutes: 1))
      query.add('knownRevision=${Uri.encodeQueryComponent(previous.revision)}');
    if (scope != null && scope.isNotEmpty) {
      query.add('scope=$scope');
    }
    final sessionId = mode == 'paired' ? coupleSessionId : soloSessionId;
    if (sessionId != null && sessionId.isNotEmpty) {
      query.add('sessionId=${Uri.encodeQueryComponent(sessionId)}');
    }
    final data = await _apiService.get(
      '${ApiConstants.swipeMatches}?${query.join('&')}',
    );
    if (data is Map<String, dynamic> &&
        data['unchanged'] == true &&
        previous != null) {
      return List<MatchItem>.of(previous.items);
    }
    final List<dynamic> list = data is Map<String, dynamic>
        ? (data['matches'] as List<dynamic>? ?? <dynamic>[])
        : <dynamic>[];

    final items = list.map((dynamic item) {
      final Map<String, dynamic> matchJson = Map<String, dynamic>.from(
        item as Map,
      );
      return MatchItem.fromJson(matchJson);
    }).toList();
    if (token == _snapshotToken &&
        data is Map<String, dynamic> &&
        data['revision'] is String) {
      if (_snapshots.length >= 8) _snapshots.remove(_snapshots.keys.first);
      _snapshots[key] = (
        revision: data['revision'] as String,
        items: List.unmodifiable(items),
        loadedAt: DateTime.now(),
      );
    }
    return items;
  }

  Map<String, dynamic> _extractMap(
    dynamic data, {
    required String fallbackKey,
  }) {
    if (data is Map<String, dynamic>) {
      final raw = data[fallbackKey];
      if (raw is Map<String, dynamic>) {
        return raw;
      }
      return data;
    }
    throw const FormatException('Unexpected map response format.');
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/features/ads/rewarded_ad_service.dart';

class _Api extends ApiService {
  final calls = <String>[];
  @override
  Future<dynamic> post(String endpoint, Map<String, dynamic> body) async {
    calls.add(endpoint);
    return endpoint.endsWith('challenge')
        ? {'challengeId': 'challenge'}
        : {'allowed': true};
  }
}

class _Ad implements RewardedAdService {
  _Ad(this.proof, {this.fail = false});
  final String? proof;
  final bool fail;
  @override
  bool get available => true;
  @override
  Future<String?> show(String id) async {
    if (fail) throw StateError('load failure');
    return proof;
  }
}

void main() {
  test('cancelled or failed ad never sends a reward verification', () async {
    final api = _Api();
    expect(
      await RewardedUnlockService(api, _Ad(null)).unlock('session'),
      isNull,
    );
    await expectLater(
      RewardedUnlockService(api, _Ad(null, fail: true)).unlock('session'),
      throwsStateError,
    );
    expect(api.calls.where((c) => c.endsWith('verify')), isEmpty);
  });
  test(
    'completed receipt is verified by backend before access is returned',
    () async {
      final api = _Api();
      final result = await RewardedUnlockService(
        api,
        _Ad('trusted receipt'),
      ).unlock('session');
      expect(result['allowed'], isTrue);
      expect(api.calls.last, endsWith('/verify'));
    },
  );
  test('unavailable provider does not request or grant a reward', () async {
    final api = _Api();
    expect(
      await RewardedUnlockService(
        api,
        UnavailableRewardedAdService(),
      ).unlock('session'),
      isNull,
    );
    expect(api.calls, isEmpty);
  });
}

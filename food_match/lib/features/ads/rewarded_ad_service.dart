import 'package:flutter/foundation.dart';
import '../../data/services/api_service.dart';

/// Implementations play an ad and return a provider-verifiable receipt only
/// after completion. SDK callbacks never grant access directly.
abstract class RewardedAdService {
  bool get available;
  Future<String?> show(String challengeId);
}

class UnavailableRewardedAdService implements RewardedAdService {
  @override
  bool get available => false;
  @override
  Future<String?> show(String challengeId) async => null;
}

class TestRewardedAdService implements RewardedAdService {
  TestRewardedAdService({required this.playback, required this.receipt});
  final Future<bool> Function() playback;
  final Future<String> Function(String) receipt;
  @override
  bool get available =>
      kDebugMode && const bool.fromEnvironment('FINAL_SWIPE_TEST_ADS');
  @override
  Future<String?> show(String challengeId) async {
    if (!available || !await playback()) return null;
    return receipt(challengeId);
  }
}

RewardedAdService createRewardedAdService(ApiService api) {
  if (kDebugMode && const bool.fromEnvironment('FINAL_SWIPE_TEST_ADS')) {
    return TestRewardedAdService(
      playback: () async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return true;
      },
      receipt: (id) async {
        final result = await api.post(
          '/api/couples/decision/reward/test-completion',
          {'challengeId': id},
        );
        return result['proof'] as String;
      },
    );
  }
  return UnavailableRewardedAdService();
}

/// Swap the playback/receipt adapter when a real ad provider and consent flow
/// are ready; screens and unlock/quota logic do not depend on AdMob.
class RewardedUnlockService {
  RewardedUnlockService(this.api, this.ads);
  final ApiService api;
  final RewardedAdService ads;
  Future<dynamic> unlock(String sessionId) async {
    if (!ads.available) return null;
    final challenge = await api.post('/api/couples/decision/reward/challenge', {
      'sessionId': sessionId,
    });
    final proof = await ads.show(challenge['challengeId'] as String);
    if (proof == null) return null;
    return api.post('/api/couples/decision/reward/verify', {
      'sessionId': sessionId,
      'challengeId': challenge['challengeId'],
      'proof': proof,
    });
  }
}

/// Server-owned pair capability; never confers personal Premium benefits.
class FinalSwipeAccess {
  const FinalSwipeAccess({
    this.allowed = false,
    this.activeRound = false,
    this.remaining = 0,
    this.adsAvailable = false,
  });
  final bool allowed, activeRound, adsAvailable;
  final int remaining;
  factory FinalSwipeAccess.fromJson(dynamic raw) {
    final value = raw is Map ? raw : const {};
    return FinalSwipeAccess(
      allowed: value['allowed'] == true,
      activeRound: value['activeRound'] == true,
      remaining: (value['rewardedRemaining'] as num?)?.toInt() ?? 0,
      adsAvailable: value['adsAvailable'] == true,
    );
  }
}

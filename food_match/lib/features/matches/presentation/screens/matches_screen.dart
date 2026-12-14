import '../widgets/pair_decision_actions.dart';
import 'package:food_match/l10n/app_localizations.dart';
import '../../../../shared/logic/favorite_actions.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../../core/assets/app_empty_state_assets.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../data/models/match_item.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/error_state.dart';
import '../../../../shared/widgets/shimmer_card.dart';
import '../../../../shared/widgets/media/safe_avatar_image.dart';
import '../../../../shared/widgets/dish_compact_card.dart';
import '../../../auth/logic/auth_provider.dart';
import '../../../couple/logic/couple_provider.dart';
import '../../../favorites/logic/favorites_provider.dart';
import '../../logic/match_provider.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../data/models/couple.dart';

class MatchesScreen extends StatefulWidget {
  const MatchesScreen({super.key});

  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

class _MatchesScreenState extends State<MatchesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await context.read<CoupleProvider>().loadCouple();
      if (!mounted) return;
      context.read<MatchProvider>().loadMatches();
      context.read<FavoritesProvider>().loadFavorites();
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<MatchItem> matches = context
        .select<MatchProvider, List<MatchItem>>((MatchProvider p) => p.matches);
    final bool isLoading = context.select<MatchProvider, bool>(
      (MatchProvider p) => p.isLoading,
    );
    final String? error = context.select<MatchProvider, String?>(
      (MatchProvider p) => p.error,
    );
    final Set<String> savedDishIds = context
        .select<FavoritesProvider, Set<String>>(
          (FavoritesProvider p) => p.savedDishIds,
        );
    final bool isSoloMode = context.select<MatchProvider, bool>(
      (MatchProvider p) => p.isSoloMode,
    );
    final Couple? currentCouple = context.select<CoupleProvider, Couple?>(
      (CoupleProvider p) => p.currentCouple,
    );
    final String? currentUserId = context.select<AuthProvider, String?>(
      (AuthProvider p) => p.currentUser?.id,
    );
    final CoupleMemberProfile? partner = resolvePartnerProfile(
      couple: currentCouple,
      currentUserId: currentUserId,
    );
    final String partnerName = resolvePartnerDisplayName(
      couple: currentCouple,
      currentUserId: currentUserId,
      fallback: context.tr(AppStrings.yourPartner),
    );
    final String? partnerAvatarUrl = partner?.avatarUrl;

    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.paddingM,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 20),
              _Header(
                isSoloMode: isSoloMode,
                partnerName: partnerName,
                partnerAvatarUrl: partnerAvatarUrl,
              ),
              const SizedBox(height: AppDimensions.paddingL),
              Expanded(
                child: _buildBody(
                  matches,
                  isLoading,
                  error,
                  savedDishIds,
                  isSoloMode,
                ),
              ),
              if (currentUserId != null)
                FinalSwipeResume(
                  key: ValueKey('resume:$currentUserId'),
                  excludeSession: isSoloMode ? null : currentCouple?.id,
                ),
              if (isSoloMode)
                PairDecisionActions(
                  initialDishes: matches.map((item) => item.dish).toList(),
                  key: ValueKey(
                    'solo:$currentUserId:${matches.isEmpty ? 'empty' : matches.first.sessionId}',
                  ),
                  sessionId: matches.isEmpty
                      ? ''
                      : matches.first.sessionId ?? '',
                  hasMatches: matches.isNotEmpty,
                  partnerName: '',
                  soloDishes: matches.map((match) => match.dish).toList(),
                ),
              if (!isSoloMode && currentCouple != null)
                PairDecisionActions(
                  initialDishes: matches.map((item) => item.dish).toList(),
                  key: ValueKey('$currentUserId:${currentCouple.id}'),
                  sessionId: currentCouple.id,
                  hasMatches: matches.isNotEmpty,
                  partnerName: partnerName,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    List<MatchItem> matches,
    bool isLoading,
    String? error,
    Set<String> savedDishIds,
    bool isSoloMode,
  ) {
    if (isLoading && matches.isEmpty) {
      return ListView.builder(
        itemCount: 4,
        itemBuilder: (_, __) => const Padding(
          padding: EdgeInsets.only(bottom: AppDimensions.paddingS),
          child: ShimmerListTile(),
        ),
      );
    }

    if (error != null && matches.isEmpty) {
      return ErrorState(
        message: error,
        onRetry: () => context.read<MatchProvider>().loadMatches(force: true),
      );
    }

    if (matches.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => context.read<MatchProvider>().loadMatches(force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            const SizedBox(height: 120),
            EmptyState(
              icon: Icons.favorite_border,
              imageAsset: AppEmptyStateAssets.emptyMatches,
              title: 'No matches yet',
              subtitle: isSoloMode
                  ? 'Your solo likes will appear here.'
                  : 'Start swiping with your partner to find dishes you both like.',
              buttonText: 'Start swiping',
              onButtonPressed: () => context.go('/swipes'),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => context.read<MatchProvider>().loadMatches(force: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: matches.length,
        itemBuilder: (BuildContext context, int index) {
          final dish = matches[index].dish;
          return Padding(
            padding: const EdgeInsets.only(bottom: AppDimensions.paddingS),
            child: Selector<FavoritesProvider, bool>(
              selector: (_, provider) => provider.isUpdating(dish.id),
              builder: (context, updating, _) => DishCompactCard(
                key: ValueKey<String>(dish.id),
                dish: dish,
                isSaved: savedDishIds.contains(dish.id),
                onTap: () =>
                    context.push('/recipe-detail/${dish.id}', extra: dish),
                onFavoriteTap: updating
                    ? null
                    : () => toggleDishFavorite(context, dish),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.isSoloMode,
    required this.partnerName,
    this.partnerAvatarUrl,
  });

  final bool isSoloMode;
  final String partnerName;
  final String? partnerAvatarUrl;

  @override
  Widget build(BuildContext context) {
    if (isSoloMode) {
      return Text(
        context.tr("Dishes you've liked"),
        style: GoogleFonts.fredoka(
          fontSize: 36,
          fontWeight: FontWeight.w700,
          color: context.fmColors.textPrimary,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          context.tr(AppStrings.matches),
          style: GoogleFonts.fredoka(
            fontSize: 36,
            fontWeight: FontWeight.w700,
            color: context.fmColors.textPrimary,
          ),
        ),
        const SizedBox(height: 1),
        Row(
          children: <Widget>[
            Text(
              '${context.tr(AppStrings.matchesWith)} ',
              style: GoogleFonts.nunito(
                fontSize: 22,
                fontWeight: FontWeight.w500,
                color: context.fmColors.textPrimary,
              ),
            ),
            Flexible(
              child: Text(
                partnerName,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.nunito(
                  fontSize: 56 * 0.5,
                  fontWeight: FontWeight.w600,
                  color: context.fmColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _PartnerAvatar(
              partnerName: partnerName,
              avatarUrl: partnerAvatarUrl,
            ),
          ],
        ),
      ],
    );
  }
}

class _PartnerAvatar extends StatelessWidget {
  const _PartnerAvatar({required this.partnerName, this.avatarUrl});

  final String partnerName;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final String initials = partnerName.trim().isEmpty
        ? '?'
        : partnerName.trim()[0].toUpperCase();
    if (avatarUrl != null && avatarUrl!.trim().isNotEmpty) {
      return SafeAvatarImage(imageUrl: avatarUrl, size: 30);
    }
    return _buildFallback(context, initials);
  }

  Widget _buildFallback(BuildContext context, String initials) {
    return CircleAvatar(
      radius: 15,
      backgroundColor: context.fmColors.primarySoft,
      child: Text(
        initials,
        style: GoogleFonts.nunito(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: context.fmColors.textSecondary,
        ),
      ),
    );
  }
}

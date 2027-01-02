import 'package:food_match/l10n/app_localizations.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/errors/error_messages.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/notification_theme.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/food_match_notifications.dart';
import '../../../../data/models/user.dart';
import '../../../../data/repositories/upload_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../auth/logic/auth_provider.dart';
import '../../../couple/logic/couple_provider.dart';
import '../../../premium/logic/premium_provider.dart';
import '../../../premium/presentation/store_access.dart';
import '../../../premium/domain/effective_entitlements.dart';
import '../../../../shared/widgets/media/safe_avatar_image.dart';
import '../widgets/profile_premium_banner.dart';

/// Account dashboard. Product preferences intentionally live on the Settings
/// screen while identity changes live behind the profile card's Edit action.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isUploadingAvatar = false;
  File? _localAvatarPreview;
  int? _previewVersion;
  String? _previewUrl;

  Future<void> _pickAndUploadAvatar() async {
    if (_isUploadingAvatar) return;
    final auth = context.read<AuthProvider>();
    final requestVersion = auth.authBoundaryVersion;
    setState(() => _isUploadingAvatar = true);
    try {
      final XFile? image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (image == null ||
          !mounted ||
          !auth.isCurrentAuthBoundary(requestVersion)) {
        return;
      }
      final File previewFile = File(image.path);
      setState(() {
        _localAvatarPreview = previewFile;
        _previewVersion = requestVersion;
        _previewUrl = null;
      });
      final AvatarUploadResult result = await context
          .read<UploadRepository>()
          .uploadAvatar(previewFile);
      if (!auth.isCurrentAuthBoundary(requestVersion)) return;
      await auth.updateCurrentUserAvatar(
        expectedAuthBoundaryVersion: requestVersion,
        avatarUrl: result.avatarUrl,
        avatarPublicId: result.avatarPublicId,
      );
      if (mounted && auth.isCurrentAuthBoundary(requestVersion)) {
        _previewUrl = result.avatarUrl;
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.success,
          title: 'Avatar updated',
        );
      }
    } on ApiException catch (error) {
      if (mounted && auth.isCurrentAuthBoundary(requestVersion)) {
        setState(() => _localAvatarPreview = null);
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.error,
          title: ErrorMessages.fromApiException(
            error,
            fallback: AppStrings.unableToUploadImage,
          ),
        );
      }
    } catch (_) {
      if (mounted && auth.isCurrentAuthBoundary(requestVersion)) {
        setState(() => _localAvatarPreview = null);
        FoodMatchNotifications.show(
          context,
          type: FoodMatchNotificationType.error,
          title: AppStrings.unableToUploadImage,
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  Future<void> _removeAvatar() async {
    if (_isUploadingAvatar) return;
    setState(() => _isUploadingAvatar = true);
    final auth = context.read<AuthProvider>();
    final requestVersion = auth.authBoundaryVersion;
    try {
      await context.read<UploadRepository>().deleteAvatar();
      if (!auth.isCurrentAuthBoundary(requestVersion)) return;
      await auth.clearCurrentUserAvatar(
        expectedAuthBoundaryVersion: requestVersion,
      );
      if (!mounted || !auth.isCurrentAuthBoundary(requestVersion)) return;
      setState(() => _localAvatarPreview = null);
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.destructive,
        title: 'Photo removed',
      );
    } on ApiException catch (error) {
      if (!mounted || !auth.isCurrentAuthBoundary(requestVersion)) return;
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title: ErrorMessages.fromApiException(
          error,
          fallback: 'Could not remove your photo. Please try again.',
        ),
      );
    } catch (_) {
      if (!mounted || !auth.isCurrentAuthBoundary(requestVersion)) return;
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title: 'Unable to remove photo',
      );
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  Future<void> _showAvatarActions({required bool hasAvatar}) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(context.tr('Change Photo')),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndUploadAvatar();
              },
            ),
            if (hasAvatar)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: Text(
                  context.tr('Remove Photo'),
                  style: const TextStyle(color: Colors.red),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _removeAvatar();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _logOut(BuildContext context) async {
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text(context.tr('Log Out')),
            content: Text(context.tr('Are you sure you want to log out?')),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(context.tr(AppStrings.cancel)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(context.tr('Log Out')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !context.mounted) return;
    await context.read<AuthProvider>().logout();
    if (context.mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final User? user = context.select<AuthProvider, User?>(
      (p) => p.currentUser,
    );
    final CoupleProvider couple = context.watch<CoupleProvider>();
    final premium = context.watch<PremiumProvider>();
    final shopping =
        premium.canUse(PremiumFeature.shoppingList) ||
        premium.canUse(PremiumFeature.sharedShoppingList);
    final history = premium.canUse(PremiumFeature.sessionHistory);
    final String name = user?.displayName.trim().isNotEmpty == true
        ? user!.displayName.trim()
        : 'Name';
    final String email = user?.email.trim().isNotEmpty == true
        ? user!.email
        : 'Email';

    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: <Widget>[
            Text(
              context.tr('Profile'),
              style: AppTextStyles.pageTitle.copyWith(
                color: context.fmColors.textPrimary,
              ),
            ),
            const SizedBox(height: 18),
            _ProfileCard(
              name: name,
              email: email,
              avatarUrl: user?.avatarUrl,
              localAvatarPreview:
                  _previewVersion ==
                          context.read<AuthProvider>().authBoundaryVersion &&
                      (_isUploadingAvatar || _previewUrl == user?.avatarUrl)
                  ? _localAvatarPreview
                  : null,
              isUploadingAvatar: _isUploadingAvatar,
              onAvatarTap: () => _showAvatarActions(
                hasAvatar: user?.avatarUrl?.trim().isNotEmpty == true,
              ),
              onEdit: () => context.push('/profile/edit'),
            ),
            if (context.storeOffersEnabled) ...[
              const SizedBox(height: 16),
              ProfilePremiumBanner(
                isPremium: premium.isPremium,
                onTap: () => context.push('/profile/premium'),
              ),
            ],
            const SizedBox(height: 24),
            const _SectionLabel('Your FoodMatch'),
            _NavigationGroup(
              children: <Widget>[
                _DashboardRow(
                  icon: Icons.bookmark_border_rounded,
                  label: 'Favorites',
                  onTap: () => context.push('/favorites'),
                ),
                if (shopping || context.storeOffersEnabled)
                  _DashboardRow(
                    icon: Icons.shopping_basket_outlined,
                    label: 'Shopping List',
                    locked: !shopping,
                    onTap: () => context.push('/shopping-list'),
                  ),
                if (history || context.storeOffersEnabled)
                  _DashboardRow(
                    icon: Icons.history_rounded,
                    label: 'Session History',
                    locked: !history,
                    onTap: () => context.push('/profile/match-history'),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            const _SectionLabel('App & Support'),
            _NavigationGroup(
              children: <Widget>[
                _DashboardRow(
                  icon: Icons.settings_outlined,
                  label: 'Settings',
                  onTap: () => context.push('/profile/settings'),
                ),
                _DashboardRow(
                  icon: Icons.info_outline_rounded,
                  label: 'About FoodMatch',
                  onTap: () => context.push('/profile/about'),
                ),
                _DashboardRow(
                  icon: Icons.help_outline_rounded,
                  label: 'Help',
                  onTap: () => context.push('/profile/help'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const _SectionLabel('Session'),
            _Surface(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: const Icon(Icons.link_rounded),
                title: Text(
                  context.tr(
                    couple.hasCouple
                        ? 'Paired session active'
                        : 'No active paired session',
                  ),
                ),
                subtitle: Text(
                  context.tr(
                    couple.hasCouple
                        ? 'Manage your session from the Swipe page.'
                        : 'Start or join a session from the Swipe page.',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _logOut(context),
              icon: const Icon(Icons.logout_rounded),
              label: Text(context.tr('Log Out')),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: context.fmColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.name,
    required this.email,
    required this.avatarUrl,
    required this.localAvatarPreview,
    required this.isUploadingAvatar,
    required this.onAvatarTap,
    required this.onEdit,
  });
  final String name;
  final String email;
  final String? avatarUrl;
  final File? localAvatarPreview;
  final bool isUploadingAvatar;
  final VoidCallback onAvatarTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => _Surface(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          GestureDetector(
            key: const Key('change-avatar-button'),
            onTap: isUploadingAvatar ? null : onAvatarTap,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                CircleAvatar(
                  radius: 32,
                  backgroundColor: context.fmColors.primary,
                  child:
                      localAvatarPreview != null ||
                          avatarUrl?.trim().isNotEmpty == true
                      ? SafeAvatarImage(
                          imageUrl: avatarUrl,
                          localPreview: localAvatarPreview,
                          size: 64,
                        )
                      : Text(
                          name.characters.first.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
                if (isUploadingAvatar)
                  const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                else
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: context.fmColors.card,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.camera_alt_rounded,
                        size: 14,
                        color: context.fmColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.nunito(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: context.fmColors.textPrimary,
                  ),
                ),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.nunito(color: context.fmColors.textMuted),
                ),
              ],
            ),
          ),
          TextButton.icon(
            key: const Key('edit-profile-button'),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: Text(context.tr('Edit')),
          ),
        ],
      ),
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      context.tr(text),
      style: GoogleFonts.nunito(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: context.fmColors.textMuted,
      ),
    ),
  );
}

class _NavigationGroup extends StatelessWidget {
  const _NavigationGroup({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => _Surface(
    child: Column(
      children: <Widget>[
        for (int i = 0; i < children.length; i++) ...<Widget>[
          children[i],
          if (i != children.length - 1)
            Divider(height: 1, color: context.fmColors.divider),
        ],
      ],
    ),
  );
}

class _DashboardRow extends StatelessWidget {
  const _DashboardRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.locked = false,
  });
  final bool locked;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: context.fmColors.textPrimary),
    title: Text(
      context.tr(label),
      style: GoogleFonts.nunito(
        fontWeight: FontWeight.w700,
        color: context.fmColors.textPrimary,
      ),
    ),
    trailing: Icon(
      locked ? Icons.lock_outline_rounded : Icons.chevron_right_rounded,
    ),
    onTap: onTap,
  );
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: context.fmColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: BorderSide(color: context.fmColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

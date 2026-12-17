import 'package:food_match/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../../../core/constants/app_strings.dart';
import '../../../../core/errors/error_messages.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/theme/notification_theme.dart';
import '../../../../core/utils/food_match_notifications.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_logo_header.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../logic/password_recovery.dart';
import '../widgets/auth_staggered_entrance.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending || !_formKey.currentState!.validate()) return;
    final recovery = context.read<PasswordRecovery>();
    setState(() => _sending = true);
    try {
      await recovery.request(_emailController.text);
      if (!mounted) return;
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.success,
        title: 'If an account exists, we sent a password reset link.',
      );
    } catch (error) {
      if (!mounted) return;
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title: error is AuthException && error.statusCode == '429'
            ? ErrorMessages.tooManyAttempts
            : 'Could not send the reset link. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Form(
            key: _formKey,
            child: AuthStaggeredEntrance(
              children: <Widget>[
                const SizedBox(height: 20),
                const AppLogoHeader(showSubtitle: false),
                Text(
                  context.tr(AppStrings.resetPasswordTitle),
                  style: GoogleFonts.fredoka(
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                    color: context.fmColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(AppStrings.resetPasswordDesc),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 14,
                    color: context.fmColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 24),
                AppTextField(
                  hint: AppStrings.email,
                  required: true,
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  validator: Validators.email,
                ),
                const SizedBox(height: 24),
                AppButton(
                  text: AppStrings.requestResetLink,
                  onPressed: _submit,
                  isLoading: _sending,
                ),
                const SizedBox(height: 20),
                GestureDetector(
                  onTap: () => context.pop(),
                  child: Text(
                    context.tr(AppStrings.backToLogin),
                    style: GoogleFonts.nunito(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.fmColors.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

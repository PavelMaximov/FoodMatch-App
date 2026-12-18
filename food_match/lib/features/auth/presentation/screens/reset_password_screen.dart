import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../../../core/errors/error_messages.dart';
import '../../../../core/theme/notification_theme.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/food_match_notifications.dart';
import '../../../../core/utils/validators.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_logo_header.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../logic/password_recovery.dart';

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    final recovery = context.read<PasswordRecovery>();
    setState(() => _saving = true);
    try {
      await recovery.updatePassword(_password.text);
      if (!mounted) return;
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.success,
        title: 'Password updated. You can now sign in.',
      );
      context.go('/login');
    } catch (error) {
      if (!mounted) return;
      final message = switch (error) {
        AuthException(code: 'weak_password') => 'Choose a stronger password.',
        AuthException(code: 'same_password') => 'Choose a different password.',
        AuthException(statusCode: '429') => ErrorMessages.tooManyAttempts,
        _ => 'Could not update your password. Please try again.',
      };
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.error,
        title: message,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _cancel() async {
    await context.read<PasswordRecovery>().cancel();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PasswordRecovery>().state;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: context.fmColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    const AppLogoHeader(showSubtitle: false),
                    Text(
                      context.tr('Set a new password'),
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    if (state == PasswordRecoveryState.opening)
                      const CircularProgressIndicator()
                    else if (state == PasswordRecoveryState.ready)
                      Form(
                        key: _form,
                        child: AutofillGroup(
                          child: Column(
                            children: [
                              AppTextField(
                                hint: 'New password',
                                controller: _password,
                                obscureText: true,
                                autofillHints: const [
                                  AutofillHints.newPassword,
                                ],
                                validator: Validators.password,
                              ),
                              const SizedBox(height: 12),
                              AppTextField(
                                hint: 'Confirm new password',
                                obscureText: true,
                                autofillHints: const [
                                  AutofillHints.newPassword,
                                ],
                                validator: (value) => value == _password.text
                                    ? null
                                    : 'Passwords do not match',
                              ),
                              const SizedBox(height: 24),
                              AppButton(
                                text: 'Save new password',
                                isLoading: _saving,
                                onPressed: _submit,
                              ),
                              TextButton(
                                onPressed: _saving ? null : _cancel,
                                child: Text(context.tr('Cancel')),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      Text(
                        context.tr(
                          'This reset link is invalid or has expired.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      AppButton(text: 'Back to Login', onPressed: _cancel),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

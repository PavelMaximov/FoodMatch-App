import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../../../core/links/password_recovery_link.dart';

enum PasswordRecoveryState { idle, opening, ready, invalidLink }

/// Uses a dedicated, in-memory auth client so the recovery session never
/// becomes the app's signed-in session. Only the PKCE verifier is persisted.
class PasswordRecovery extends ChangeNotifier {
  PasswordRecovery(this._client);

  final supabase.SupabaseClient _client;
  PasswordRecoveryState _state = PasswordRecoveryState.idle;
  PasswordRecoveryState get state => _state;
  bool _disposed = false;

  Future<void> request(String email) => _client.auth.resetPasswordForEmail(
    email.trim(),
    redirectTo: passwordRecoveryRedirect,
  );

  Future<void> open(Uri uri) async {
    if (_state == PasswordRecoveryState.opening ||
        _state == PasswordRecoveryState.ready) {
      return;
    }
    final code = passwordRecoveryCode(uri);
    if (code == null) {
      _setState(PasswordRecoveryState.invalidLink);
      return;
    }

    _setState(PasswordRecoveryState.opening);
    try {
      final result = await _client.auth.exchangeCodeForSession(code);
      if (result.redirectType ==
          supabase.AuthChangeEvent.passwordRecovery.name) {
        _setState(PasswordRecoveryState.ready);
      } else {
        await cancel();
        _setState(PasswordRecoveryState.invalidLink);
      }
    } catch (_) {
      _setState(PasswordRecoveryState.invalidLink);
    }
  }

  Future<void> updatePassword(String password) async {
    if (_state != PasswordRecoveryState.ready) {
      throw StateError('No verified recovery session');
    }
    await _client.auth.updateUser(supabase.UserAttributes(password: password));
    await _finish(supabase.SignOutScope.global);
  }

  Future<void> cancel() => _finish(supabase.SignOutScope.local);

  Future<void> _finish(supabase.SignOutScope scope) async {
    // SDK sign-out clears the local session before revoking it remotely.
    try {
      await _client.auth.signOut(scope: scope);
    } catch (_) {
      // A completed password update should not be retried if logout fails.
    } finally {
      _setState(PasswordRecoveryState.idle);
    }
  }

  void _setState(PasswordRecoveryState value) {
    if (_disposed || _state == value) return;
    _state = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_client.dispose());
    super.dispose();
  }
}

class PasswordRecoveryStorage extends supabase.GotrueAsyncStorage {
  const PasswordRecoveryStorage(this._storage);

  final FlutterSecureStorage _storage;

  String _key(String key) => 'foodmatch-password-recovery-$key';

  @override
  Future<String?> getItem({required String key}) =>
      _storage.read(key: _key(key));

  @override
  Future<void> removeItem({required String key}) =>
      _storage.delete(key: _key(key));

  @override
  Future<void> setItem({required String key, required String value}) =>
      _storage.write(key: _key(key), value: value);
}

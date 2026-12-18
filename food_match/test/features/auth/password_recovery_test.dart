import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/core/links/auth_link_policy.dart';
import 'package:food_match/core/links/password_recovery_link.dart';
import 'package:food_match/features/auth/logic/password_recovery.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

void main() {
  test('only the FoodMatch recovery route accepts a single PKCE code', () {
    final link = Uri.parse('$passwordRecoveryRedirect?code=test-code');
    expect(passwordRecoveryCode(link), 'test-code');
    expect(shouldHandleAuthLink(link), isFalse);

    for (final value in [
      '$passwordRecoveryRedirect?code=a&code=b',
      '$passwordRecoveryRedirect?error=access_denied',
      '$passwordRecoveryRedirect#access_token=example',
      'foodmatch://connect-couple?code=ABC123',
      'https://other.example/reset-password?code=a',
    ]) {
      expect(passwordRecoveryCode(Uri.parse(value)), isNull);
    }
    expect(
      shouldHandleAuthLink(
        Uri.parse('foodmatch://login-callback?code=ordinary'),
      ),
      isTrue,
    );
  });

  test(
    'recovery survives a restart and an update requires an exchanged code',
    () async {
      final storage = _MemoryVerifier();
      final requests = <http.Request>[];
      final user = {
        'id': 'recovery-user',
        'aud': 'authenticated',
        'email': 'tester@example.com',
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
      };

      supabase.SupabaseClient client() => supabase.SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        authOptions: supabase.AuthClientOptions(
          autoRefreshToken: false,
          pkceAsyncStorage: storage,
        ),
        httpClient: MockClient((request) async {
          requests.add(request);
          final data = switch (request.url.path) {
            '/auth/v1/token' => {
              'access_token': 'test-token',
              'refresh_token': 'test-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': user,
            },
            '/auth/v1/user' => user,
            _ => <String, dynamic>{},
          };
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final initial = PasswordRecovery(client());
      await expectLater(
        initial.updatePassword('new-test-password'),
        throwsStateError,
      );
      expect(requests, isEmpty);
      await initial.request(' tester@example.com ');
      expect(requests.single.url.path, '/auth/v1/recover');
      expect(
        requests.single.url.queryParameters['redirect_to'],
        passwordRecoveryRedirect,
      );
      expect(jsonDecode(requests.single.body)['code_challenge_method'], 's256');
      initial.dispose();

      final restored = PasswordRecovery(client());
      addTearDown(restored.dispose);
      final link = Uri.parse('$passwordRecoveryRedirect?code=test-code');
      await restored.open(link);
      await restored.open(link);
      expect(restored.state, PasswordRecoveryState.ready);
      expect(
        requests.where((request) => request.url.path.endsWith('/token')),
        hasLength(1),
      );

      await restored.updatePassword('new-test-password');
      expect(requests.map((request) => request.url.path), [
        '/auth/v1/recover',
        '/auth/v1/token',
        '/auth/v1/user',
        '/auth/v1/logout',
      ]);
      expect(jsonDecode(requests[2].body)['password'], 'new-test-password');
      expect(restored.state, PasswordRecoveryState.idle);
    },
  );

  for (final scenario in ['expired', 'already used']) {
    test('a rejected $scenario code cannot change the password', () async {
      final requests = <http.Request>[];
      final client = supabase.SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        authOptions: supabase.AuthClientOptions(
          autoRefreshToken: false,
          pkceAsyncStorage: _MemoryVerifier(),
        ),
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/recover')) {
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode({
              'code': 'flow_state_not_found',
              'msg': 'The recovery code is $scenario.',
            }),
            422,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final recovery = PasswordRecovery(client);
      addTearDown(recovery.dispose);

      await recovery.request('tester@example.com');
      await recovery.open(
        Uri.parse('$passwordRecoveryRedirect?code=test-code'),
      );
      expect(recovery.state, PasswordRecoveryState.invalidLink);
      await expectLater(
        recovery.updatePassword('new-test-password'),
        throwsStateError,
      );
      expect(requests.map((request) => request.url.path), [
        '/auth/v1/recover',
        '/auth/v1/token',
      ]);
    });
  }
}

class _MemoryVerifier extends supabase.GotrueAsyncStorage {
  final values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => values[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    values.remove(key);
  }
}

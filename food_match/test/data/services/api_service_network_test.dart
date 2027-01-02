import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/data/services/api_service.dart';
import 'package:food_match/core/errors/error_messages.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('a transient GET failure is retried once', () async {
    var calls = 0;
    final api = ApiService(
      client: MockClient((_) async {
        if (++calls == 1) throw http.ClientException('offline');
        return http.Response('{"ok":true}', 200);
      }),
    );
    expect(await api.get('/api/test'), {'ok': true});
    expect(calls, 2);
  });

  for (final method in ['POST', 'PUT', 'PATCH', 'DELETE']) {
    test('a lost $method response never repeats the write', () async {
      var calls = 0;
      final api = ApiService(
        client: MockClient((request) async {
          expect(request.method, method);
          calls++;
          throw TimeoutException('lost response');
        }),
      );
      final result = switch (method) {
        'POST' => api.post('/api/test', {}),
        'PUT' => api.put('/api/test', {}),
        'PATCH' => api.patch('/api/test', {}),
        _ => api.delete('/api/test'),
      };
      await expectLater(
        result,
        throwsA(
          isA<ApiException>().having(
            ErrorMessages.fromApiException,
            'safe message',
            ErrorMessages.timeout,
          ),
        ),
      );
      expect(calls, 1);
    });
  }

  test('an HTML response from a proxy stays out of UI errors', () async {
    final api = ApiService(
      client: MockClient(
        (_) async => http.Response('<html>private marker</html>', 200),
      ),
    );
    await expectLater(
      api.get('/api/test'),
      throwsA(
        isA<ApiException>().having(
          ErrorMessages.fromApiException,
          'safe message',
          ErrorMessages.serverUnavailable,
        ),
      ),
    );
  });
}

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/core/utils/logger.dart';

void main() {
  test('API debug logs omit URL parameters, response bodies and error text', () {
    final original = debugPrint;
    final lines = <String>[];
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) lines.add(message);
    };
    addTearDown(() => debugPrint = original);

    AppLogger.api(
      'POST',
      'https://example.invalid/api/couples/create?code=example-query#example-fragment',
      statusCode: 201,
      body: '{"inviteCode":"example-invite","access_token":"example-token"}',
    );
    AppLogger.error('Request failed', StateError('example-error-payload'));

    final output = lines.join('\n');
    expect(output, contains('/api/couples/create'));
    expect(output, contains('StateError'));
    expect(output, isNot(contains('example-')));
  });
}

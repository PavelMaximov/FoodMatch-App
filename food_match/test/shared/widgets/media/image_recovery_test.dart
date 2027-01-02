import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_match/shared/widgets/media/image_recovery.dart';
import 'package:food_match/shared/widgets/media/safe_network_image.dart';
import 'package:http/http.dart' as http;

class _Client extends http.BaseClient {
  _Client(this.sendRequest);
  final Future<http.StreamedResponse> Function(http.BaseRequest) sendRequest;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      sendRequest(request);
}

void main() {
  testWidgets(
    'a failed precache completes as false without a framework error',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final result = tryPrecacheImage(
        tester.element(find.byType(ScaffoldMessenger)),
        const NetworkImage('https://unavailable.invalid/picture.jpg'),
      );
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retries are bounded, resume after connectivity and stop on dispose',
    (tester) async {
      final keys = <Key>{};
      late void Function(Object) fail;
      await tester.pumpWidget(
        RecoveringImage(
          builder: (key, onError) {
            keys.add(key);
            fail = onError;
            return const SizedBox();
          },
        ),
      );
      final old = fail;
      fail(const SocketException('DNS'));
      fail(const SocketException('DNS'));
      await tester.pump(const Duration(seconds: 2));
      expect(keys, hasLength(2));
      old(const SocketException('stale'));
      fail(http.ClientException('offline'));
      await tester.pump(const Duration(seconds: 6));
      expect(keys, hasLength(3));
      fail(TimeoutException('timeout'));
      await tester.pump(const Duration(seconds: 30));
      expect(keys, hasLength(3));
      imageConnectionRestored.value++;
      await tester.pump();
      expect(keys, hasLength(4));
      imageConnectionRestored.value++;
      await tester.pump();
      expect(keys, hasLength(4));
      fail(const SocketException('lost'));
      await tester.pumpWidget(const SizedBox());
      imageConnectionRestored.value++;
      await tester.pump(const Duration(seconds: 10));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('permanent errors do not keep requesting the same image', (
    tester,
  ) async {
    expect(
      isTransientImageError(const HttpExceptionWithStatus(503, 'down')),
      isTrue,
    );
    expect(
      isTransientImageError(const HttpExceptionWithStatus(404, 'missing')),
      isFalse,
    );
    expect(
      isTransientImageError(const HttpExceptionWithStatus(403, 'denied')),
      isFalse,
    );
    expect(isTransientImageError(const FormatException()), isFalse);
    await tester.pumpWidget(
      const MaterialApp(
        home: SafeNetworkImage(
          imageUrl: '',
          fit: BoxFit.cover,
          errorFallback: Text('fallback'),
        ),
      ),
    );
    expect(find.text('fallback'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  test('stalled image request times out even if DNS never completes', () async {
    final service = ImageFileService(
      timeout: const Duration(milliseconds: 15),
      client: _Client((_) => Completer<http.StreamedResponse>().future),
    );
    await expectLater(
      service.get('https://example.org/a'),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('body deadline aborts a stalled transfer after headers', () async {
    final service = ImageFileService(
      timeout: const Duration(milliseconds: 15),
      client: _Client((request) async {
        final abort = (request as http.AbortableRequest).abortTrigger!;
        final stream = Stream<Uint8List>.fromFuture(
          abort.then((_) => throw http.RequestAbortedException()),
        );
        return http.StreamedResponse(stream, 200);
      }),
    );
    final response = await service.get('https://example.org/a');
    await expectLater(
      response.content.drain<void>(),
      throwsA(isA<http.RequestAbortedException>()),
    );
  });

  test(
    'normal responses preserve body, content length and cache headers',
    () async {
      final service = ImageFileService(
        client: _Client((request) async {
          expect(request.headers['if-none-match'], 'old');
          return http.StreamedResponse(
            Stream.value([1, 2]),
            200,
            contentLength: 2,
            headers: {'etag': 'current', 'content-type': 'image/png'},
          );
        }),
      );
      final result = await service.get(
        'https://example.org/a',
        headers: {'if-none-match': 'old'},
      );
      expect(await result.content.single, [1, 2]);
      expect(result.contentLength, 2);
      expect(result.eTag, 'current');
    },
  );
}

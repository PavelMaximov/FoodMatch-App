import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

/// Use the existing disk cache for both preloading and on-screen images.
class FoodImageCache extends CacheManager with ImageCacheManager {
  FoodImageCache._()
    : super(Config(DefaultCacheManager.key, fileService: ImageFileService()));

  static final instance = FoodImageCache._();
}

/// Limit the whole transfer, including a stalled response body.
class ImageFileService extends FileService {
  ImageFileService({
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      Uri.parse(url),
      abortTrigger: abort.future,
    );
    if (headers != null) request.headers.addAll(headers);
    final timer = Timer(timeout, abort.complete);
    try {
      final response = await _client.send(request).timeout(timeout);
      if (response.statusCode != 200 && response.statusCode != 202) {
        await response.stream.drain<void>();
        timer.cancel();
        return HttpGetResponse(response);
      }
      Stream<List<int>> body() async* {
        try {
          yield* response.stream;
        } finally {
          timer.cancel();
        }
      }

      return HttpGetResponse(
        http.StreamedResponse(
          body(),
          response.statusCode,
          contentLength: response.contentLength,
          headers: response.headers,
        ),
      );
    } catch (_) {
      timer.cancel();
      rethrow;
    }
  }
}

bool isTransientImageError(Object error) {
  if (error is HttpExceptionWithStatus) {
    return error.statusCode == 408 || error.statusCode >= 500;
  }
  return error is SocketException ||
      error is TimeoutException ||
      error is http.ClientException ||
      error is HttpException;
}

/// Only mounted failed images subscribe. Successful images stay untouched.
final imageConnectionRestored = ValueNotifier<int>(0);

class RecoveringImage extends StatefulWidget {
  const RecoveringImage({required this.builder, super.key});

  final Widget Function(Key key, void Function(Object) failed) builder;

  @override
  State<RecoveringImage> createState() => _RecoveringImageState();
}

class _RecoveringImageState extends State<RecoveringImage>
    with WidgetsBindingObserver {
  int _generation = 0;
  int _attempt = 0;
  bool _waiting = false;
  Timer? _timer;

  void _failed(int generation, Object error) {
    if (!mounted ||
        generation != _generation ||
        _waiting ||
        !isTransientImageError(error)) {
      return;
    }
    _waiting = true;
    imageConnectionRestored.addListener(_resume);
    WidgetsBinding.instance.addObserver(this);
    const delays = [Duration(seconds: 2), Duration(seconds: 6)];
    if (_attempt < delays.length) {
      _timer = Timer(delays[_attempt++], _retry);
    }
  }

  void _stopWaiting() {
    if (!_waiting) return;
    _timer?.cancel();
    _waiting = false;
    imageConnectionRestored.removeListener(_resume);
    WidgetsBinding.instance.removeObserver(this);
  }

  void _retry() {
    if (!mounted || !_waiting) return;
    _stopWaiting();
    setState(() => _generation++);
  }

  void _resume() {
    _attempt = 0;
    _retry();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _resume();
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final generation = _generation;
    return widget.builder(
      ValueKey(generation),
      (error) => _failed(generation, error),
    );
  }
}

/// Flutter reports precache failures via onError, not the returned Future.
Future<bool> tryPrecacheImage(
  BuildContext context,
  ImageProvider provider,
) async {
  var loaded = true;
  await precacheImage(
    provider,
    context,
    onError: (error, stack) {
      loaded = false;
    },
  );
  return loaded;
}

CachedNetworkImageProvider foodImageProvider(String url) =>
    CachedNetworkImageProvider(url, cacheManager: FoodImageCache.instance);

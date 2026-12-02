import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cache.dart';

class _FakeHttpClientAdapter implements HttpClientAdapter {
  int requestCount = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    return ResponseBody.fromString(
      'fresh-body-$requestCount',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }
}

void main() {
  setUp(() {
    NetworkCacheManager().clear();
  });

  test('NetworkCacheManager serves cached GET within 5 seconds', () async {
    final adapter = _FakeHttpClientAdapter();
    final dio = Dio()
      ..httpClientAdapter = adapter
      ..interceptors.add(NetworkCacheManager());

    final r1 = await dio.get<String>('https://example.invalid/page1');
    final r2 = await dio.get<String>('https://example.invalid/page1');

    expect(r1.data, 'fresh-body-1');
    expect(r2.data, 'fresh-body-1');
    expect(r2.headers.value('venera-cache'), 'true');
    expect(adapter.requestCount, 1);
  });

  test('NetworkCacheManager skips ResponseType.stream requests', () async {
    final adapter = _FakeHttpClientAdapter();
    final dio = Dio()
      ..httpClientAdapter = adapter
      ..interceptors.add(NetworkCacheManager());

    final uri = Uri.parse('https://example.invalid/img1.webp');
    NetworkCacheManager().setCache(
      NetworkCache(
        uri: uri,
        requestHeaders: const {},
        responseHeaders: const {
          'content-type': ['text/plain'],
        },
        data: 'stale-text',
        time: DateTime.now(),
        size: 40,
      ),
    );

    final res = await dio.get<ResponseBody>(
      uri.toString(),
      options: Options(responseType: ResponseType.stream),
    );
    final bytes = await res.data!.stream.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );

    expect(utf8.decode(bytes), 'fresh-body-1');
    expect(adapter.requestCount, 1);
  });

  test('NetworkCacheManager recovers cleanly when HEAD validation fails', () async {
    final adapter = _FakeHttpClientAdapter();
    final dio = Dio()
      ..httpClientAdapter = adapter
      ..interceptors.add(NetworkCacheManager());

    final uri = Uri.parse('https://example.invalid/stale-page');
    // Seed a 10-minute-old cache entry so NetworkCacheManager attempts HEAD revalidation
    NetworkCacheManager().setCache(
      NetworkCache(
        uri: uri,
        requestHeaders: const {},
        responseHeaders: const {
          'content-type': ['text/plain'],
        },
        data: 'old-body',
        time: DateTime.now().subtract(const Duration(minutes: 10)),
        size: 32,
      ),
    );

    // HEAD via AppDio() will fail (rhttp is uninitialized in unit test);
    // interceptor must catch the failure and fall through to GET instead of hanging.
    final res = await dio
        .get<String>(uri.toString())
        .timeout(const Duration(seconds: 5));

    expect(res.data, 'fresh-body-1');
    expect(adapter.requestCount, 1);
  });

  test('RHttpAdapter.resetClient is safe to call repeatedly', () {
    RHttpAdapter.resetClient();
    RHttpAdapter.resetClient();
  });
}

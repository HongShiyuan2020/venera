import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/utils/image.dart';

import 'app_dio.dart';

abstract class ImageDownloader {
  static AppDio? _sharedDioInstance;
  static bool _sharedDioInitialized = false;

  static AppDio get _sharedDio {
    if (_sharedDioInstance == null ||
        (!_sharedDioInitialized && App.isInitialized)) {
      _sharedDioInstance = AppDio();
      _sharedDioInitialized = App.isInitialized;
    }
    return _sharedDioInstance!;
  }

  static const int _maxConcurrentComicImages = 6;
  static int _activeComicImageRequests = 0;
  static final List<Completer<void>> _comicImageWaitQueue = [];

  static Future<void> _acquireComicImageSlot(CancelToken? cancelToken) async {
    if (cancelToken?.isCancelled == true) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(),
        reason: 'Cancelled before download started',
      );
    }
    if (_activeComicImageRequests < _maxConcurrentComicImages) {
      _activeComicImageRequests++;
      return;
    }
    final completer = Completer<void>();
    _comicImageWaitQueue.add(completer);
    cancelToken?.whenCancel.then((_) {
      if (!completer.isCompleted) {
        _comicImageWaitQueue.remove(completer);
        completer.completeError(
          DioException.requestCancelled(
            requestOptions: RequestOptions(),
            reason: 'Cancelled while waiting for download slot',
          ),
        );
      }
    }, onError: (_) {});
    await completer.future;
  }

  static void _releaseComicImageSlot() {
    while (_comicImageWaitQueue.isNotEmpty) {
      final next = _comicImageWaitQueue.removeAt(0);
      if (!next.isCompleted) {
        next.complete();
        return;
      }
    }
    if (_activeComicImageRequests > 0) {
      _activeComicImageRequests--;
    }
  }

  static String _normalizeImageUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.startsWith('////')) {
      return 'https://${trimmed.replaceFirst(RegExp(r'^/+'), '')}';
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return trimmed;
  }

  static Stream<ImageDownloadProgress> loadThumbnail(
      String url, String? sourceKey,
      [String? cid]) async* {
    final cacheKey = "$url@$sourceKey${cid != null ? '@$cid' : ''}";
    final cache = await CacheManager().findCache(cacheKey);

    if (cache != null) {
      var data = await cache.readAsBytes();
      yield ImageDownloadProgress(
        currentBytes: data.length,
        totalBytes: data.length,
        imageBytes: data,
      );
      return;
    }

    var configs = <String, dynamic>{};
    if (sourceKey != null) {
      var comicSource = ComicSource.find(sourceKey);
      configs = comicSource?.getThumbnailLoadingConfig?.call(url) ?? {};
    }
    configs['headers'] ??= {};
    final headers = Map<String, dynamic>.from(configs['headers'] as Map);
    if (headers['user-agent'] == null && headers['User-Agent'] == null) {
      headers['user-agent'] = webUA;
    }

    if (((configs['url'] as String?) ?? url).startsWith('cover.') &&
        sourceKey != null) {
      var comicSource = ComicSource.find(sourceKey);
      if(comicSource != null) {
        var comicInfo = await comicSource.loadComicInfo!(cid!);
        yield* loadThumbnail(comicInfo.data.cover, sourceKey);
        return;
      }
    }

    String requestUrl = _normalizeImageUrl(configs['url'] ?? url);
    var req = await _sharedDio.request<ResponseBody>(
      requestUrl,
      data: configs['data'],
      options: Options(
        headers: headers,
        method: configs['method'] ?? 'GET',
        responseType: ResponseType.stream,
      ),
    );
    var stream = req.data?.stream ?? (throw "Error: Empty response body.");
    int? expectedBytes = req.data!.contentLength;
    if (expectedBytes == -1) {
      expectedBytes = null;
    }
    var buffer = <int>[];
    await for (var data in stream) {
      buffer.addAll(data);
      if (expectedBytes != null) {
        yield ImageDownloadProgress(
          currentBytes: buffer.length,
          totalBytes: expectedBytes,
        );
      }
    }

    if (configs['onResponse'] is JSInvokable) {
      final uint8List = Uint8List.fromList(buffer);
      buffer = (configs['onResponse'] as JSInvokable)([uint8List]);
      (configs['onResponse'] as JSInvokable).free();
    }

    await CacheManager().writeCache(cacheKey, buffer);
    yield ImageDownloadProgress(
      currentBytes: buffer.length,
      totalBytes: buffer.length,
      imageBytes: Uint8List.fromList(buffer),
    );
  }

  static final _loadingImages = <String, _StreamWrapper<ImageDownloadProgress>>{};

  /// Cancel all loading images.
  static void cancelAllLoadingImages() {
    for (var wrapper in _loadingImages.values) {
      wrapper.cancel();
    }
    _loadingImages.clear();
  }

  /// Load a comic image from the network or cache.
  /// The function will prevent multiple requests for the same image.
  static Stream<ImageDownloadProgress> loadComicImage(
      String imageKey, String? sourceKey, String cid, String eid) {
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    if (_loadingImages.containsKey(cacheKey)) {
      return _loadingImages[cacheKey]!.stream;
    }
    final cancelToken = CancelToken();
    final stream = _StreamWrapper<ImageDownloadProgress>(
      _loadComicImage(imageKey, sourceKey, cid, eid, cancelToken: cancelToken),
      (wrapper) {
        _loadingImages.remove(cacheKey);
      },
      onCancel: () {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('Comic image download cancelled');
        }
      },
    );
    _loadingImages[cacheKey] = stream;
    return stream.stream;
  }

  static Stream<ImageDownloadProgress> loadComicImageUnwrapped(
      String imageKey, String? sourceKey, String cid, String eid) {
    return _loadComicImage(imageKey, sourceKey, cid, eid);
  }

  static Stream<ImageDownloadProgress> _loadComicImage(
      String imageKey, String? sourceKey, String cid, String eid,
      {CancelToken? cancelToken}) async* {
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    final cache = await CacheManager().findCache(cacheKey);

    if (cache != null) {
      var data = await cache.readAsBytes();
      yield ImageDownloadProgress(
        currentBytes: data.length,
        totalBytes: data.length,
        imageBytes: data,
      );
      return;
    }

    Future<Map<String, dynamic>?> Function()? onLoadFailed;

    var configs = <String, dynamic>{};
    if (sourceKey != null) {
      var comicSource = ComicSource.find(sourceKey);
      configs = (await comicSource!.getImageLoadingConfig
              ?.call(imageKey, cid, eid)) ??
          {};
    }
    var retryLimit = 5;
    while (true) {
      var acquiredSlot = false;
      try {
        configs['headers'] ??= {
          'user-agent': webUA,
        };
        final headers = Map<String, dynamic>.from(configs['headers'] as Map);
        if (headers['user-agent'] == null && headers['User-Agent'] == null) {
          headers['user-agent'] = webUA;
        }

        if (configs['onLoadFailed'] is JSInvokable) {
          onLoadFailed = () async {
            dynamic result = (configs['onLoadFailed'] as JSInvokable)([]);
            if (result is Future) {
              result = await result;
            }
            if (result is! Map<String, dynamic>) return null;
            return result;
          };
        }

        await _acquireComicImageSlot(cancelToken);
        acquiredSlot = true;

        final requestUrl = _normalizeImageUrl(configs['url'] ?? imageKey);
        var req = await _sharedDio.request<ResponseBody>(
          requestUrl,
          data: configs['data'],
          cancelToken: cancelToken,
          options: Options(
            headers: headers,
            method: configs['method'] ?? 'GET',
            responseType: ResponseType.stream,
          ),
        );
        var stream = req.data?.stream ?? (throw "Error: Empty response body.");
        int? expectedBytes = req.data!.contentLength;
        if (expectedBytes == -1) {
          expectedBytes = null;
        }
        var buffer = <int>[];
        await for (var data in stream) {
          if (cancelToken?.isCancelled == true) {
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: requestUrl),
              reason: 'Cancelled while reading response stream',
            );
          }
          buffer.addAll(data);
          yield ImageDownloadProgress(
            currentBytes: buffer.length,
            totalBytes: expectedBytes,
          );
        }

        _releaseComicImageSlot();
        acquiredSlot = false;

        if (configs['onResponse'] is JSInvokable) {
          dynamic result = (configs['onResponse'] as JSInvokable)([Uint8List.fromList(buffer)]);
          if (result is Future) {
            result = await result;
          }
          if (result is List<int>) {
            buffer = result;
          } else {
            throw "Error: Invalid onResponse result.";
          }
          (configs['onResponse'] as JSInvokable).free();
        }

        Uint8List data;
        if (buffer is Uint8List) {
          data = buffer;
        } else {
          data = Uint8List.fromList(buffer);
          buffer.clear();
        }

        if (configs['modifyImage'] != null) {
          var newData = await modifyImageWithScript(
            data,
            configs['modifyImage'],
          );
          data = newData;
        }

        await CacheManager().writeCache(cacheKey, data);
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
        );
        return;
      } catch (e) {
        if (acquiredSlot) {
          _releaseComicImageSlot();
          acquiredSlot = false;
        }
        if (cancelToken?.isCancelled == true) {
          rethrow;
        }
        if (retryLimit < 0 || onLoadFailed == null) {
          rethrow;
        }
        var newConfig = await onLoadFailed();
        (configs['onLoadFailed'] as JSInvokable).free();
        onLoadFailed = null;
        if (newConfig == null) {
          rethrow;
        }
        configs = newConfig;
        retryLimit--;
      } finally {
        if (acquiredSlot) {
          _releaseComicImageSlot();
        }
        if (onLoadFailed != null) {
          (configs['onLoadFailed'] as JSInvokable).free();
        }
      }
    }
  }
}

/// A wrapper class for a stream that
/// allows multiple listeners to listen to the same stream.
class _StreamWrapper<T> {
  final Stream<T> _stream;

  final List<StreamController> controllers = [];

  final void Function(_StreamWrapper<T> wrapper) onClosed;

  final void Function()? onCancel;

  bool isClosed = false;

  _StreamWrapper(this._stream, this.onClosed, {this.onCancel}) {
    _listen();
  }

  void _listen() async {
    try {
      await for (var data in _stream) {
        if (isClosed) {
          break;
        }
        for (var controller in controllers) {
          if (!controller.isClosed) {
            controller.add(data);
          }
        }
      }
    }
    catch (e) {
      for (var controller in controllers) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      }
    }
    finally {
      for (var controller in controllers) {
        if (!controller.isClosed) {
          controller.close();
        }
      }
    }
    controllers.clear();
    isClosed = true;
    onClosed(this);
  }

  Stream<T> get stream {
    if (isClosed) {
      throw Exception('Stream is closed');
    }
    var controller = StreamController<T>();
    controllers.add(controller);
    controller.onCancel = () {
      controllers.remove(controller);
    };
    return controller.stream;
  }

  void cancel() {
    for (var controller in controllers) {
      controller.close();
    }
    controllers.clear();
    isClosed = true;
    onCancel?.call();
  }
}

class ImageDownloadProgress {
  final int currentBytes;

  final int? totalBytes;

  final Uint8List? imageBytes;

  const ImageDownloadProgress({
    required this.currentBytes,
    required this.totalBytes,
    this.imageBytes,
  });
}

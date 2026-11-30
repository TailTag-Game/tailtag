import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter/painting.dart";
import "package:flutter_cache_manager/flutter_cache_manager.dart";
import "package:tailtag_mobile/core/ui/image_cache.dart";

/// A valid 1 by 1 transparent PNG.
const List<int> testPng = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, //
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, //
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82, //
];

/// The image cache of the running test.
///
/// `test/flutter_test_config.dart` installs a fresh one before each test, so
/// no test opens the app cache's database or reaches a network.
late TestImageCache testImageCache;

/// Installs a fresh [TestImageCache] as the app's image cache.
///
/// It also empties Flutter's memory image cache, which outlives a test. A
/// decoded or still-loading image from an earlier test must not answer this
/// test, because that image belongs to the earlier test's cache.
void installTestImageCache() {
  testImageCache = TestImageCache();
  TailTagImageCache.debugManager = testImageCache;
  if (BindingBase.debugBindingType() != null) {
    imageCache
      ..clear()
      ..clearLiveImages();
  }
}

/// Stores one image in [testImageCache], as a screen that showed it does.
Future<void> seedTestImage() async {
  final statusFor = testImageCache.files.statusFor;
  testImageCache.files.statusFor = (_) => 200;
  await testImageCache.downloadFile(
    "https://media.example/images/seed.png?X-Amz-Signature=1",
    key: "https://media.example/images/seed.png",
  );
  testImageCache.files.statusFor = statusFor;
}

/// An in-memory cache manager that downloads through [files].
///
/// It keys each file by the cache key that it gets, as the app's cache
/// manager does. It needs no `sqflite`, no device storage, and no network.
///
/// The app's `CacheManager` is not used here. Its store starts a cleanup
/// timer after each read, and a timer that outlives a widget test fails it.
final class TestImageCache implements BaseCacheManager {
  /// The fake network that the cache downloads from.
  final FakeImageFileService files = FakeImageFileService();

  final Map<String, FileInfo> _stored = {};

  /// The file system starts on first use, inside the test's zone. A future
  /// that it made before a widget test's fake-time zone never completes
  /// inside that zone.
  late final MemoryCacheSystem _fileSystem = MemoryCacheSystem();

  /// The cache keys of the stored files.
  Iterable<String> get keys => _stored.keys;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final cacheKey = key ?? url;
    final stored = _stored[cacheKey];
    if (stored != null) {
      yield FileInfo(stored.file, FileSource.Cache, stored.validTill, url);
      return;
    }
    yield await downloadFile(url, key: cacheKey);
  }

  @override
  Future<FileInfo> downloadFile(
    String url, {
    String? key,
    Map<String, String>? authHeaders,
    bool force = false,
  }) async {
    final response = await files.get(url);
    if (response.statusCode != 200) {
      throw HttpExceptionWithStatus(
        response.statusCode,
        "Invalid statusCode: ${response.statusCode}",
        uri: Uri.parse(url),
      );
    }
    final file = await _fileSystem.createFile("${_stored.length}.png");
    await file.writeAsBytes(testPng);
    final info = FileInfo(file, FileSource.Online, response.validTill, url);
    _stored[key ?? url] = info;
    return info;
  }

  @override
  Future<FileInfo?> getFileFromCache(
    String key, {
    bool ignoreMemCache = false,
  }) async => _stored[key];

  @override
  Future<FileInfo?> getFileFromMemory(String key) async => _stored[key];

  @override
  Future<void> removeFile(String key) async => _stored.remove(key);

  @override
  Future<void> emptyCache() async => _stored.clear();

  @override
  Future<void> dispose() async {}

  /// The image widgets use none of the other members.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// A file service that records each image request and answers it with
/// [testPng] or an error status.
final class FakeImageFileService extends FileService {
  /// The status code for each request. The default 400 is what `flutter test`
  /// answers to any HTTP request, so an image with no cached copy fails.
  int Function(Uri url) statusFor = (_) => 400;

  /// Holds a request until the returned future completes, or answers it at
  /// once when it returns null.
  Future<void>? Function(Uri url) holdFor = (_) => null;

  /// Every request, by URL.
  final List<Uri> requests = [];

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(url);
    requests.add(uri);
    await holdFor(uri);
    return _Response(statusFor(uri));
  }
}

final class _Response implements FileServiceResponse {
  new(this.statusCode);

  @override
  final int statusCode;

  @override
  Stream<List<int>> get content => Stream.value(testPng);

  @override
  int get contentLength => testPng.length;

  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 7));

  @override
  String? get eTag => null;

  @override
  String get fileExtension => ".png";
}

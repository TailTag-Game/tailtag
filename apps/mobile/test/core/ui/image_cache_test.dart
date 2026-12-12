import "dart:async";

import "package:flutter_cache_manager/flutter_cache_manager.dart";
import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/core/ui/image_cache.dart";

import "../../support/image_cache_test_support.dart";

void main() {
  // A plain test with real time, because the package's store and download
  // code runs here. Widget tests use the in-memory TestImageCache instead.
  test("a download that started before the cache emptied stores no file "
      "and no record, and the next session caches as before", () async {
    const key = "https://media.example/images/a.png";
    final files = _HeldFileService();
    final repo = _MemoryRepository();
    final fileSystem = MemoryCacheSystem();
    final manager = SessionImageCacheManager(
      Config("test", repo: repo, fileSystem: fileSystem, fileService: files),
    );
    final directory = await fileSystem.directory;

    // The last player's download is still running at sign-out.
    final held = Completer<void>();
    files.hold = held.future;
    final lastPlayer = manager
        .getFileStream("$key?X-Amz-Signature=last", key: key)
        .toList();
    while (files.requests.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    await manager.emptyCache();
    held.complete();

    await expectLater(lastPlayer, throwsStateError);
    expect(await repo.getAllObjects(), isEmpty);
    expect(directory.listSync(), isEmpty);

    // The next player's download caches as before.
    files.hold = null;
    final next = await manager.downloadFile(
      "$key?X-Amz-Signature=next",
      key: key,
    );
    expect(next.file.existsSync(), isTrue);
    expect((await repo.getAllObjects()).map((o) => o.key), [key]);
    // The session header never reaches the server.
    expect(files.headers, [isEmpty, isEmpty]);

    await manager.dispose();
  });
}

/// A file service that answers [testPng] with status 200, after [hold].
final class _HeldFileService extends FileService {
  Future<void>? hold;

  final List<String> requests = [];
  final List<Map<String, String>> headers = [];

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    requests.add(url);
    this.headers.add({...?headers});
    await hold;
    return _Response();
  }
}

final class _Response implements FileServiceResponse {
  @override
  int get statusCode => 200;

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

/// An in-memory cache record store, in place of the app's `sqflite` one.
final class _MemoryRepository implements CacheInfoRepository {
  final Map<String, CacheObject> _objects = {};
  var _nextId = 1;

  @override
  Future<bool> exists() async => true;

  @override
  Future<bool> open() async => true;

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) async =>
      cacheObject.id == null
      ? await insert(cacheObject)
      : await update(cacheObject);

  @override
  Future<CacheObject> insert(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    final stored = cacheObject.copyWith(id: _nextId++);
    _objects[stored.key] = stored;
    return stored;
  }

  @override
  Future<int> update(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    _objects[cacheObject.key] = cacheObject;
    return 1;
  }

  @override
  Future<CacheObject?> get(String key) async => _objects[key];

  @override
  Future<int> delete(int id) => deleteAll([id]);

  @override
  Future<int> deleteAll(Iterable<int> ids) async {
    final before = _objects.length;
    _objects.removeWhere((_, o) => ids.contains(o.id));
    return before - _objects.length;
  }

  @override
  Future<List<CacheObject>> getAllObjects() async => [..._objects.values];

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) async => [];

  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) async => [];

  @override
  Future<bool> close() async => true;

  @override
  Future<void> deleteDataFile() async {}
}

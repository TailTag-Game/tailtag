import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_cache_manager/flutter_cache_manager.dart";

/// The disk cache for player and fursuit images (#554).
///
/// Each API read gives a new presigned image URL, but the object key in its
/// path never changes, and a replaced photo gets a new key. So the cache
/// keys an image by its URL without the query string, and a known image
/// shows at once, also after an app restart.
abstract final class TailTagImageCache {
  /// The app's one image cache manager. It keeps at most 200 files and
  /// removes a file that the app has not used for 30 days. A file older than
  /// 7 days still shows at once, and the manager downloads it again in the
  /// background.
  static final BaseCacheManager _appManager = SessionImageCacheManager(
    Config(
      "tailtagImages",
      stalePeriod: const Duration(days: 30),
      maxNrOfCacheObjects: 200,
    ),
  );

  /// Replaces the cache manager in tests, or keeps the app's manager when
  /// null. `flutter test` cannot open the app manager's database.
  @visibleForTesting
  static BaseCacheManager? debugManager;

  /// The cache manager that every `TailTagAvatar` image loads through.
  static BaseCacheManager get manager => debugManager ?? _appManager;

  /// The cache key of [url]: its scheme, host, port, and path.
  ///
  /// The key has no query string, so a new presigned URL for the same object
  /// key finds the cached file. It has no fragment either. A port shows only
  /// when the URL gives one. A URL that does not parse is its own key.
  static String keyFor(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) {
      return url;
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    ).toString();
  }

  /// Empties the cache, so the next player on the phone does not load the
  /// last player's images from disk.
  ///
  /// The empty is best effort. A failure leaves the files for the cache
  /// limits to remove, and it never stops the caller.
  static Future<void> empty() async {
    try {
      await manager.emptyCache();
    } on Object {
      // The 200-file and 30-day limits remove the files later.
    }
  }
}

/// A cache manager that keeps no download from an earlier session (#554).
///
/// [emptyCache] starts a new session. A download that the app asked for
/// before then cannot store its file or its record afterwards. Its image
/// fails instead, and the package deletes the downloaded file.
final class SessionImageCacheManager extends CacheManager {
  /// Creates a cache manager with the limits, store, file system, and file
  /// service of [config].
  factory(Config config) {
    final session = _Session();
    return SessionImageCacheManager._(
      session,
      Config(
        config.cacheKey,
        stalePeriod: config.stalePeriod,
        maxNrOfCacheObjects: config.maxNrOfCacheObjects,
        repo: _SessionRepository(config.repo, session),
        fileSystem: config.fileSystem,
        fileService: _SessionFileService(config.fileService, session),
      ),
    );
  }

  new _(this._session, super.config);

  final _Session _session;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => super.getFileStream(
    url,
    key: key,
    headers: _session.tag(headers),
    withProgress: withProgress,
  );

  @override
  Future<FileInfo> downloadFile(
    String url, {
    String? key,
    Map<String, String>? authHeaders,
    bool force = false,
  }) => super.downloadFile(
    url,
    key: key,
    authHeaders: _session.tag(authHeaders),
    force: force,
  );

  @override
  Future<void> emptyCache() {
    _session.next();
    return super.emptyCache();
  }
}

/// Which session asked for each download.
///
/// The package can hold a download in a queue before it starts. So the
/// session goes with the request as a header, and the file service reads it
/// when the download starts.
final class _Session {
  static const _header = "x-tailtag-image-session";

  int _current = 0;

  /// The session that asked for each running download, by URL.
  final Map<String, int> _downloads = {};

  /// [headers] with the current session added.
  Map<String, String> tag(Map<String, String>? headers) => {
    ...?headers,
    _header: "$_current",
  };

  /// Starts a new session.
  void next() => _current++;

  /// Records which session asked for [url], and returns [headers] without
  /// the session header. The header never reaches the server.
  Map<String, String>? started(String url, Map<String, String>? headers) {
    if (headers == null) {
      return null;
    }
    final forwarded = Map.of(headers);
    final asked = int.tryParse(forwarded.remove(_header) ?? "");
    if (asked != null) {
      _downloads[url] = asked;
    }
    return forwarded;
  }

  /// Forgets [url], because its download stores nothing.
  void ended(String url) => _downloads.remove(url);

  /// Whether an earlier session asked for the download of [url]. It also
  /// forgets [url], because the store decides each download once.
  bool isStale(String url) {
    final asked = _downloads.remove(url);
    return asked != null && asked != _current;
  }
}

/// Reads the session header of each download, and forgets a download that
/// stores nothing.
final class _SessionFileService extends FileService {
  new(this._inner, this._session);

  final FileService _inner;
  final _Session _session;

  /// Only these statuses store a file or a record, as the package's
  /// `WebHelper` decides.
  static const _storingStatuses = {200, 202, 304};

  @override
  int get concurrentFetches => _inner.concurrentFetches;

  @override
  set concurrentFetches(int value) => _inner.concurrentFetches = value;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final forwarded = _session.started(url, headers);
    try {
      final response = await _inner.get(url, headers: forwarded);
      if (!_storingStatuses.contains(response.statusCode)) {
        _session.ended(url);
      }
      return response;
    } on Object {
      _session.ended(url);
      rethrow;
    }
  }
}

/// Refuses the record of a download that an earlier session asked for.
///
/// The package then deletes the downloaded file and fails the image, so the
/// file does not stay on disk with no record.
final class _SessionRepository implements CacheInfoRepository {
  new(this._inner, this._session);

  final CacheInfoRepository _inner;
  final _Session _session;

  void _refuseStale(CacheObject cacheObject) {
    if (_session.isStale(cacheObject.url)) {
      throw StateError("The image download is from a session that ended.");
    }
  }

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) async {
    _refuseStale(cacheObject);
    return await _inner.updateOrInsert(cacheObject);
  }

  @override
  Future<CacheObject> insert(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    _refuseStale(cacheObject);
    return await _inner.insert(cacheObject, setTouchedToNow: setTouchedToNow);
  }

  @override
  Future<int> update(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    _refuseStale(cacheObject);
    return await _inner.update(cacheObject, setTouchedToNow: setTouchedToNow);
  }

  @override
  Future<bool> exists() => _inner.exists();

  @override
  Future<bool> open() => _inner.open();

  @override
  Future<CacheObject?> get(String key) => _inner.get(key);

  @override
  Future<int> delete(int id) => _inner.delete(id);

  @override
  Future<int> deleteAll(Iterable<int> ids) => _inner.deleteAll(ids);

  @override
  Future<List<CacheObject>> getAllObjects() => _inner.getAllObjects();

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) =>
      _inner.getObjectsOverCapacity(capacity);

  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) =>
      _inner.getOldObjects(maxAge);

  @override
  Future<bool> close() => _inner.close();

  @override
  Future<void> deleteDataFile() => _inner.deleteDataFile();
}

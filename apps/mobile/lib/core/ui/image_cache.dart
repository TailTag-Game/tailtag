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
  static final BaseCacheManager _appManager = CacheManager(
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
  /// A failure leaves the files for the cache limits to remove. It never
  /// stops the caller.
  static Future<void> empty() async {
    try {
      await manager.emptyCache();
    } on Object {
      // The 200-file and 30-day limits remove the files later.
    }
  }
}

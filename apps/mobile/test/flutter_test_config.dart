import "dart:async";

import "package:flutter_test/flutter_test.dart";

import "support/image_cache_test_support.dart";

/// Runs before every test file under `test/`.
///
/// Each test gets a fresh in-memory image cache, so no test opens the app
/// cache's database or reaches a network (#554).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(installTestImageCache);
  await testMain();
}

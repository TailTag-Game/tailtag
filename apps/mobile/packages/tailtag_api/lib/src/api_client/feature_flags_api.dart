// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:http/http.dart' as _i6;
import 'package:tailtag_api/src/model/api_feature_flags_get200_body_model.dart'
    as _i5;
import 'package:tailtag_api/src/operation/feature_flags_retrieve.dart' as _i2;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i4;

class FeatureFlagsApi {
  FeatureFlagsApi(_i1.Server server)
    : _featureFlagsRetrieve = _i2.FeatureFlagsRetrieve(
        server.baseUrl,
        () => server.client,
      );

  final _i2.FeatureFlagsRetrieve _featureFlagsRetrieve;

  /// Return the public feature flags. Any caller can read them. The endpoint ignores credentials.
  _i3.Future<_i4.TonikResult<_i5.ApiFeatureFlagsGet200BodyModel, _i6.Response>>
  featureFlagsRetrieve({_i4.TonikCancellation? cancellation}) async =>
      this._featureFlagsRetrieve(cancellation: cancellation);
}

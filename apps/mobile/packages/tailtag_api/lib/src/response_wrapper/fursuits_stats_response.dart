// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i2;

import 'package:collection/collection.dart' as _i4;
import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/fursuit_stats.dart' as _i3;

sealed class FursuitsStatsResponse {
  const FursuitsStatsResponse();
}

@_i1.immutable
class FursuitsStatsResponse200 extends FursuitsStatsResponse {
  const FursuitsStatsResponse200({required this.body});

  final _i2.List<_i3.FursuitStats> body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    const _$deepEquals = _i4.DeepCollectionEquality();
    return other is FursuitsStatsResponse200 &&
        _$deepEquals.equals(other.body, this.body);
  }

  @_i2.override
  _i2.int get hashCode {
    const deepEquals = _i4.DeepCollectionEquality();
    return deepEquals.hash(this.body);
  }
}

@_i1.immutable
class FursuitsStatsResponse401 extends FursuitsStatsResponse {
  const FursuitsStatsResponse401();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is FursuitsStatsResponse401;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class FursuitsStatsResponse405 extends FursuitsStatsResponse {
  const FursuitsStatsResponse405();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is FursuitsStatsResponse405;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class FursuitsStatsResponse500 extends FursuitsStatsResponse {
  const FursuitsStatsResponse500();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is FursuitsStatsResponse500;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

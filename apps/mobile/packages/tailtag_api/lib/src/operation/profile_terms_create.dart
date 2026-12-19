// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:async' as _i7;
import 'dart:convert' as _i8;
import 'dart:core' as _i3;

import 'package:http/http.dart' as _i5;
import 'package:tailtag_api/src/model/api_profile_terms_post200_body_model.dart'
    as _i9;
import 'package:tailtag_api/src/operation/http_operation.dart' as _i1;
import 'package:tailtag_api/src/request_body/api_profile_terms_post_body_request_body.dart'
    as _i6;
import 'package:tailtag_api/src/response_wrapper/profile_terms_create_response.dart'
    as _i2;
import 'package:tonik_util/tonik_util.dart' as _i4;

final class ProfileTermsCreate
    extends _i1.HttpOperation<_i2.ProfileTermsCreateResponse> {
  ProfileTermsCreate(super.baseUrl, super.clientAccessor);

  _i3.Future<_i4.TonikResult<_i2.ProfileTermsCreateResponse, _i5.Response>>
  call({
    required _i6.ApiProfileTermsPostBodyRequestBody body,
    _i4.TonikCancellation? cancellation,
  }) {
    return this.executeAsync(
      cancellation: cancellation,
      prepare: () async => _i1.HttpOperationRequest(
        method: 'POST',
        path: _path(),
        query: null,
        data: await _data(body: body),
        options: _options(body: body),
      ),
      decode: _parseResponse,
    );
  }

  _i3.List<_i3.String> _path() {
    return [r'api', r'profile', r'terms', r''];
  }

  _i7.Future<_i3.Object?> _data({
    required _i6.ApiProfileTermsPostBodyRequestBody body,
  }) async {
    return switch (body) {
      final _i6.ApiProfileTermsPostBodyRequestBodyJson value => _i8.utf8.encode(
        _i8.jsonEncode(value.value.toJson()),
      ),
      final _i6.ApiProfileTermsPostBodyRequestBodyXWwwFormUrlencoded value =>
        _i8.utf8.encode(
          value.value
              .toForm(
                '',
                explode: true,
                allowEmpty: true,
                useQueryComponent: true,
                textEncoding: _i8.utf8,
              )
              .map((e) => e.name.isEmpty ? e.value : '${e.name}=${e.value}')
              .join('&'),
        ),
      final _i6.ApiProfileTermsPostBodyRequestBodyFormData value =>
        await () async {
          final _$multipartFiles = <_i5.MultipartFile>[];
          _$multipartFiles.add(
            _i5.MultipartFile.fromBytes(
              (r'terms_version').replaceAll(r'\', r'\\'),
              _i8.utf8.encode(value.value.termsVersion.toString()),
              contentType: _i5.MediaType.parse(r'text/plain'),
            ),
          );
          if (_$multipartFiles.isEmpty) {
            throw _i4.EncodingException(
              r'Multipart request body must contain at least one part.',
            );
          }
          return _$multipartFiles;
        }(),
    };
  }

  _i3.Map<_i3.String, _i3.String> _options({
    required _i6.ApiProfileTermsPostBodyRequestBody body,
  }) {
    final _$contentType = switch (body) {
      _i6.ApiProfileTermsPostBodyRequestBodyJson _ => r'application/json',

      _i6.ApiProfileTermsPostBodyRequestBodyXWwwFormUrlencoded _ =>
        r'application/x-www-form-urlencoded',

      _i6.ApiProfileTermsPostBodyRequestBodyFormData _ => null,
    };
    final _$headers = <_i3.String, _i3.String>{};
    _$headers['Accept'] = r'application/json';
    if (_$contentType != null) {
      _$headers[r'Content-Type'] = _$contentType;
    }
    return _$headers;
  }

  _i2.ProfileTermsCreateResponse _parseResponse(_i5.Response response) {
    final _$mediaType = _i4.extractMediaType(response.headers['content-type']);
    switch ((response.statusCode, _$mediaType)) {
      case (200, r'application/json'):
        final _$json = _i4.decodeResponseJson<_i3.Object?>(response.bodyBytes);
        final _$body = _i9.ApiProfileTermsPost200BodyModel.fromJson(_$json);
        return _i2.ProfileTermsCreateResponse200(body: _$body);
      case (200, _):
        final _$content = response.headers['content-type'] ?? 'not specified';
        final _$matched = _$mediaType ?? 'none';
        final _$status = response.statusCode;
        throw _i4.ResponseDecodingException(
          'Unexpected content type: ${_$content} (matched as: ${_$matched}) for status code: ${_$status}',
        );
      case (400, _):
        return _i2.ProfileTermsCreateResponse400();
      case (401, _):
        return _i2.ProfileTermsCreateResponse401();
      case (403, _):
        return _i2.ProfileTermsCreateResponse403();
      default:
        final _$content = response.headers['content-type'] ?? 'not specified';
        final _$matched = _$mediaType ?? 'none';
        final _$status = response.statusCode;
        throw _i4.ResponseDecodingException(
          'Unexpected content type: ${_$content} (matched as: ${_$matched}) for status code: ${_$status}',
        );
    }
  }
}

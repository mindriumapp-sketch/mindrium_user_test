import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../common/session_end.dart';
import '../storage/token_storage.dart';
import 'api_error_messages.dart';

/// Release HTTP 허용 호스트 (SI-01). [API_BASE_URL] define 과 맞출 것.
const String _allowedCleartextApiHost = '115.145.134.180';
const int _allowedCleartextApiPort = 8070;

const String _envBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: '',
);

class ApiClient {
  static final _refreshes = <(String, int), Future<bool>>{};
  static const _publicAuth = {
    '/auth/login', '/auth/signup', '/auth/refresh',
    '/auth/password/reset/start', '/auth/password/reset/verify', '/auth/password/reset/finish',
  };
  final Dio dio;
  final TokenStorage tokens;
  final String baseUrl;

  static String _resolveBaseUrl(String? override) {
    if (override != null && override.isNotEmpty) {
      return _enforceTransportPolicy(override);
    }
    if (_envBaseUrl.isNotEmpty) {
      return _enforceTransportPolicy(_envBaseUrl);
    }
    if (kIsWeb) {
      return 'https://mindrium-backend.onrender.com';
    }
    if (kDebugMode) {
      if (Platform.isAndroid) {
        // return 'http://10.0.2.2:8080';
        return 'http://115.145.134.180:8070';
      }
      return 'http://115.145.134.180:8070';
    }
    throw StateError(
      'API_BASE_URL must be set via --dart-define=API_BASE_URL=... '
      '(or --dart-define-from-file=dart_defines/api.local.json).',
    );
  }

  static String _enforceTransportPolicy(String url) {
    final trimmed = url.trim();
    if (kReleaseMode &&
        trimmed.toLowerCase().startsWith('http://') &&
        !_isAllowedCleartextApiUrl(trimmed)) {
      throw StateError(
        'Release builds require HTTPS API_BASE_URL (SI-01 / DC-01).',
      );
    }
    return trimmed;
  }

  static bool _isAllowedCleartextApiUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme.toLowerCase() == 'http' &&
        uri.host == _allowedCleartextApiHost &&
        uri.port == _allowedCleartextApiPort;
  }

  static bool _shouldSkipRefreshForAuthError(DioException e) {
    if (e.requestOptions.extra['_retriedAfterRefresh'] == true) return true;

    final path = e.requestOptions.path;
    final detail = _detailMessage(e);
    if (path.endsWith('/auth/login')) return true;
    if (detail == 'Invalid credentials') return true;
    if (detail == 'Current password is incorrect') return true;
    return false;
  }

  static String? _detailMessage(DioException e) {
    final data = e.response?.data;
    if (data is! Map) return null;
    final detail = data['detail'];
    if (detail is String && detail.trim().isNotEmpty) return detail.trim();
    return null;
  }

  ApiClient({required this.tokens, String? baseUrl})
    : baseUrl = _resolveBaseUrl(baseUrl),
      dio = Dio(
        BaseOptions(
          baseUrl: _resolveBaseUrl(baseUrl),
          // Render 무료 등은 cold start로 1분 이상 걸릴 수 있어 여유 있게 둔다.
          connectTimeout: const Duration(seconds: 90),
          receiveTimeout: const Duration(seconds: 120),
          sendTimeout: const Duration(seconds: 30),
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.extra['skipAuth'] == true || _publicAuth.contains(options.path)) {
            return handler.next(options);
          }
          final generation = TokenStorage.generation;
          final String? access;
          try {
            access = await tokens.access;
          } catch (_) {
            return handler.reject(DioException(
              requestOptions: options, message: 'Session storage unavailable',
            ));
          }
          if (generation != TokenStorage.generation ||
              (options.extra['retried'] == true &&
                  options.extra['generation'] != generation)) {
            return handler.reject(DioException(
              requestOptions: options, type: DioExceptionType.cancel,
            ));
          }
          options.extra['generation'] = generation;
          if (access != null) {
            options.headers['Authorization'] = 'Bearer $access';
          }
          handler.next(options);
        },
        onError: (e, handler) async {
          if (ApiErrorMessages.isNetworkFailure(e)) {
            return handler.next(e.copyWith(message: ApiErrorMessages.fromDioException(e)));
          }
          final req = e.requestOptions;
          final generation = req.extra['generation'];
          if (req.extra['skipAuth'] == true || req.extra['retried'] == true ||
              _shouldSkipRefreshForAuthError(e) ||
              generation is! int || generation != TokenStorage.generation ||
              e.response?.statusCode != 401) {
            return handler.next(e);
          }
          try {
            final current = await tokens.access;
            final sent = req.headers['Authorization'];
            if (generation != TokenStorage.generation || sent == null) {
              return handler.next(e);
            }
            final ok = (current != null && sent != 'Bearer $current') ||
                await _refreshOnce(generation);
            if (ok && generation == TokenStorage.generation) {
              req.extra['retried'] = true;
              return handler.resolve(await dio.fetch<dynamic>(req));
            }
          } on DioException catch (retryError) {
            return handler.next(retryError);
          } catch (_) {
            // Local storage errors are not evidence of an expired session.
          }
          handler.next(e);
        },
      ),
    );
  }

  Future<bool> _refreshOnce(int generation) {
    final key = (baseUrl, generation);
    return _refreshes.putIfAbsent(key, () async {
      try {
        return await _tryRefresh(generation);
      } finally {
        _refreshes.remove(key);
      }
    });
  }

  Future<bool> _tryRefresh(int generation) async {
    final refresh = await tokens.refresh;
    if (generation != TokenStorage.generation) return false;
    if (refresh == null || refresh.isEmpty) {
      await SessionEnd.expire(tokens, generation);
      return false;
    }
    try {
      final res = await dio.post(
        '/auth/refresh',
        data: {'refresh_token': refresh},
        options: Options(extra: {'skipAuth': true}),
      );
      final data = res.data;
      if (data is Map<String, dynamic>) {
        final access = data['access_token'];
        final newRefresh = data['refresh_token'] ?? refresh;
        if (access is! String || access.isEmpty ||
            newRefresh is! String || newRefresh.isEmpty) {
          return false;
        }
        return await tokens.rotate(access, newRefresh, generation);
      }
      return false;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await SessionEnd.expire(tokens, generation);
      }
      return false;
    }
  }
}

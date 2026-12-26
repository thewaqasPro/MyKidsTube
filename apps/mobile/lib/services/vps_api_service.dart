import 'package:dio/dio.dart';
import '../models/child_profile.dart';

class VpsApiService {
  final Dio _dio;

  VpsApiService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
            ));

  String? _authToken;

  void setAuthToken(String? token) {
    _authToken = token;
  }

  String? get authToken => _authToken;

  Options _authOptions([Options? base]) {
    final headers = Map<String, dynamic>.from(base?.headers ?? {});
    if (_authToken != null && _authToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_authToken';
    }
    return (base ?? Options()).copyWith(headers: headers);
  }

  String? _extractTokenFromResponse(Response res) {
    final headerToken = res.headers.value('set-auth-token');
    if (headerToken != null && headerToken.trim().isNotEmpty) {
      return headerToken.trim();
    }
    if (res.data is Map<String, dynamic>) {
      final data = res.data as Map<String, dynamic>;
      final token = data['token'] ?? (data['session'] is Map ? data['session']['token'] : null);
      if (token != null && token.toString().trim().isNotEmpty) {
        return token.toString().trim();
      }
    }
    return null;
  }

  Future<bool> checkHealth(String baseUrl) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.get('$cleanUrl/api/v1/health');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // --- Parent Master Account Authentication (Better-Auth Bearer) ---
  Future<Map<String, dynamic>> signUpParent(
    String baseUrl, {
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/auth/sign-up/email',
        data: {
          'name': name.trim(),
          'email': email.trim(),
          'password': password,
        },
        options: Options(headers: {'Content-Type': 'application/json', 'Origin': cleanUrl}),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        final token = _extractTokenFromResponse(res);
        final data = res.data is Map<String, dynamic> ? Map<String, dynamic>.from(res.data) : <String, dynamic>{};
        return {
          'success': true,
          'token': token,
          'user': data['user'],
        };
      }
      return {'success': false, 'error': 'Registration failed (${res.statusCode})'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['message'] ?? e.response?.data['error']) : null;
      return {'success': false, 'error': msg?.toString() ?? 'Could not create parent account'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> signInParent(
    String baseUrl, {
    required String email,
    required String password,
  }) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/auth/sign-in/email',
        data: {
          'email': email.trim(),
          'password': password,
        },
        options: Options(headers: {'Content-Type': 'application/json', 'Origin': cleanUrl}),
      );
      if (res.statusCode == 200) {
        final token = _extractTokenFromResponse(res);
        final data = res.data is Map<String, dynamic> ? Map<String, dynamic>.from(res.data) : <String, dynamic>{};
        return {
          'success': true,
          'token': token,
          'user': data['user'],
        };
      }
      return {'success': false, 'error': 'Sign-in failed (${res.statusCode})'};
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['message'] ?? e.response?.data['error']) : null;
      return {'success': false, 'error': msg?.toString() ?? 'Invalid email or password'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<void> signOutParent(String baseUrl) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      await _dio.post(
        '$cleanUrl/api/auth/sign-out',
        data: {},
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _accountRequest(String baseUrl, String path, Map<String, dynamic> body, String failure) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/auth/$path',
        data: body,
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      return {'success': true, 'token': _extractTokenFromResponse(res)};
    } on DioException catch (e) {
      final data = e.response?.data;
      final msg = data is Map ? (data['message'] ?? data['error']) : null;
      return {'success': false, 'error': msg?.toString() ?? failure};
    }
  }

  Future<Map<String, dynamic>> changePassword(String baseUrl, {required String current, required String next}) =>
      _accountRequest(
        baseUrl,
        'change-password',
        {'currentPassword': current, 'newPassword': next, 'revokeOtherSessions': true},
        'Could not change the password. Check your connection.',
      );

  Future<Map<String, dynamic>> deleteAccount(String baseUrl, String password) =>
      _accountRequest(baseUrl, 'delete-user', {'password': password}, 'Could not delete the account. Check your connection.');

  Future<Map<String, dynamic>> requestPasswordReset(String baseUrl, String email) => _accountRequest(
        baseUrl,
        'request-password-reset',
        {'email': email.trim(), 'redirectTo': '/reset-password'},
        'Could not send the reset email. Check your connection.',
      );

  /// The server only offers password resets when it can send email.
  Future<bool> isPasswordResetAvailable(String baseUrl) async {
    try {
      final res = await _dio.get('${_normalizeUrl(baseUrl)}/api/v1/health');
      return res.data is Map && res.data['password_reset'] == true;
    } catch (_) {
      return false;
    }
  }

  // --- Parent Remote Control APIs ---
  /// Sends one change and returns the HTTP status, or null when the server can't be reached.
  Future<int?> sendChange(String baseUrl, String method, String path, Map<String, dynamic> body) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.request(
        '$cleanUrl$path',
        data: body,
        options: _authOptions(Options(method: method, headers: {'Origin': cleanUrl})),
      );
      return res.statusCode;
    } on DioException catch (e) {
      return e.response?.statusCode;
    }
  }

  Future<Map<String, dynamic>?> fetchParentAnalytics(String baseUrl, {String? profileId, String? deviceId}) async {
    try {
      final res = await _dio.get(
        '${_normalizeUrl(baseUrl)}/api/v1/parent/analytics',
        queryParameters: {
          if (profileId != null && profileId != 'all') 'profile_id': profileId,
          if (deviceId != null && deviceId != 'all') 'device_id': deviceId,
          'tz_offset': DateTime.now().timeZoneOffset.inMinutes,
        },
        options: _authOptions(),
      );
      return res.data is Map<String, dynamic> ? res.data as Map<String, dynamic> : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> sendCrashReport(String baseUrl, Map<String, dynamic> report) async {
    try {
      await _dio.post('${_normalizeUrl(baseUrl)}/api/v1/crash-reports', data: report);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> fetchParentOverview(String baseUrl) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.get(
        '$cleanUrl/api/v1/parent/overview',
        options: _authOptions(),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } on DioException catch (e) {
      return e.response?.statusCode == 401 ? {'unauthorized': true} : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> pairKidDevice(
    String baseUrl, {
    required String pairingCode,
    String? profileId,
    String? deviceName,
  }) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/v1/devices/pair',
        data: {
          'pairing_code': pairingCode.trim(),
          if (profileId != null && profileId.isNotEmpty) 'profile_id': profileId,
          if (deviceName != null && deviceName.trim().isNotEmpty) 'device_name': deviceName.trim(),
        },
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return Map<String, dynamic>.from(res.data as Map<String, dynamic>);
      }
      return {'success': false, 'error': 'Pairing failed'};
    } on DioException catch (e) {
      final err = e.response?.data is Map ? e.response?.data['error'] : null;
      return {'success': false, 'error': err?.toString() ?? 'Could not pair device'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> unpairKidDevice(String baseUrl, String deviceId) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.delete(
        '$cleanUrl/api/studio/devices',
        data: {'id': deviceId},
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> updateRemoteSettings(
    String baseUrl,
    Map<String, dynamic> settingsPatch,
  ) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.put(
        '$cleanUrl/api/v1/parent/settings',
        data: settingsPatch,
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> createRemoteProfile(
    String baseUrl, {
    required String name,
    String avatarIcon = 'bear',
    String ageBracket = 'all',
  }) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/v1/parent/profiles',
        data: {
          'name': name,
          'avatar_icon': avatarIcon,
          'age_bracket': ageBracket,
        },
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteRemoteProfile(String baseUrl, String profileId) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.delete(
        '$cleanUrl/api/v1/parent/profiles?id=${Uri.encodeComponent(profileId)}',
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // --- Kid Device Cloud Sync ---
  Future<Map<String, dynamic>?> fetchCloudSync(
    String baseUrl, {
    int? sinceVersion,
    String? profileId,
    String? appVersion,
  }) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final params = <String>[];
      if (sinceVersion != null) params.add('since_version=$sinceVersion');
      if (profileId != null && profileId.isNotEmpty) params.add('profile_id=${Uri.encodeComponent(profileId)}');
      if (appVersion != null) params.add('app_version=${Uri.encodeComponent(appVersion)}');
      final query = params.isNotEmpty ? '?${params.join('&')}' : '';

      final res = await _dio.get(
        '$cleanUrl/api/v1/sync$query',
        options: _authOptions(),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        return {'unauthorized': true};
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // --- Device Registration & Pairing (6-Digit Code) ---
  Future<Map<String, dynamic>?> registerDevice(String baseUrl, String deviceName) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/v1/devices/register',
        data: {'device_name': deviceName},
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> checkDeviceStatus(String baseUrl, String pairingCode) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.get(
        '$cleanUrl/api/v1/devices/status/$pairingCode',
        options: _authOptions(),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return {'status': 'expired', 'message': 'Pairing code expired or invalid'};
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // --- Profiles & Curated Catalog ---
  Future<List<ChildProfile>> fetchProfiles(String baseUrl) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.get(
        '$cleanUrl/api/v1/profiles',
        options: _authOptions(),
      );
      if (res.statusCode == 200 && res.data is List) {
        return (res.data as List)
            .map((p) => ChildProfile.fromMap(p as Map<String, dynamic>))
            .whereType<ChildProfile>()
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, dynamic>?> fetchCatalog(String baseUrl, {String? profileId}) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      var endpoint = '$cleanUrl/api/v1/catalog';
      if (profileId != null && profileId.isNotEmpty) {
        endpoint += '?profile_id=$profileId';
      }
      final res = await _dio.get(
        endpoint,
        options: _authOptions(),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      // ignore: avoid_print
      print('fetchCatalog error: $e');
      return null;
    }
  }

  Future<bool> ingestUrl(
    String baseUrl,
    String url, {
    String categoryId = 'cartoons',
    String quality = '720p',
    List<String>? allowedProfileIds,
  }) async {
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/v1/ingest',
        data: {
          'url': url,
          'category_id': categoryId,
          'quality': quality,
          'allowed_profile_ids': allowedProfileIds,
        },
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteVideos(String baseUrl, List<String> videoIds) async {
    if (videoIds.isEmpty) return true;
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final idsParam = videoIds.join(',');
      final res = await _dio.delete(
        '$cleanUrl/api/studio/videos?ids=${Uri.encodeComponent(idsParam)}',
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> syncWatchEvents(String baseUrl, List<Map<String, dynamic>> events) async {
    if (events.isEmpty) return {'success': true, 'synced_count': 0};
    try {
      final cleanUrl = _normalizeUrl(baseUrl);
      final res = await _dio.post(
        '$cleanUrl/api/metrics/watch',
        data: {'events': events},
        options: _authOptions(Options(headers: {'Origin': cleanUrl})),
      );
      if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
        return res.data as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      // ignore: avoid_print
      print('syncWatchEvents error: $e');
      return null;
    }
  }

  Future<int?> pingHealth(String baseUrl) async {
    final cleanUrl = _normalizeUrl(baseUrl);
    final stopwatch = Stopwatch()..start();
    try {
      final res = await _dio.get('$cleanUrl/api/v1/health');
      stopwatch.stop();
      if (res.statusCode == 200) {
        return stopwatch.elapsedMilliseconds;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String _normalizeUrl(String url) {
    var trimmed = url.trim();
    if (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.startsWith('http://')) {
      // ignore: avoid_print
      print('⚠️ Warning: Using explicit cleartext HTTP connection for $trimmed');
      return trimmed;
    }
    if (!trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    return trimmed;
  }
}
